import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../ai_gateway/data/secure_ai_gateway_client.dart';
import '../../privacy/data/privacy_consent_service.dart';
import '../domain/ocr_stt_models.dart';

/// 100% offline on-device STT engine abstraction (e.g., Android SpeechRecognizer / Whisper.cpp).
abstract class LocalSttEngine {
  String get engineId;
  bool get supportsArabic;
  bool get supportsEnglish;
  Future<SttEngineOutput> transcribe(AudioSegmentInput segment);
}

/// Deterministic chunker for long audio files (`.aac`, `.mp3`, `.wav`, `.m4a`, `.ogg`)
/// producing bounded byte segments with exact `[startMs, endMs]` timestamps.
class AudioSegmentSplitter {
  const AudioSegmentSplitter({
    this.chunkDurationMs = 60000,
    this.overlapMs = 2000,
  });

  final int chunkDurationMs;
  final int overlapMs;

  static const Set<String> supportedAudioFormats = <String>{
    'aac',
    'mp3',
    'wav',
    'm4a',
    'ogg',
  };

  List<AudioSegmentInput> splitBytes({
    required Uint8List audioBytes,
    required int totalDurationMs,
    required String audioFormat,
    required String mimeType,
    double? estimatedSnrDb,
  }) {
    final ext = audioFormat.toLowerCase().replaceFirst('.', '');
    if (!supportedAudioFormats.contains(ext)) {
      throw ArgumentError('Unsupported audio format: .$ext');
    }
    if (audioBytes.isEmpty || totalDurationMs <= 0) {
      return const <AudioSegmentInput>[];
    }

    if (totalDurationMs <= chunkDurationMs) {
      return <AudioSegmentInput>[
        AudioSegmentInput(
          segmentIndex: 0,
          audioBytes: audioBytes,
          mimeType: mimeType,
          audioFormat: ext,
          startMs: 0,
          endMs: totalDurationMs,
          estimatedSnrDb: estimatedSnrDb,
        ),
      ];
    }

    final segments = <AudioSegmentInput>[];
    final stepMs = math.max(1000, chunkDurationMs - overlapMs);
    var startMs = 0;
    var index = 0;

    while (startMs < totalDurationMs) {
      final endMs = math.min(totalDurationMs, startMs + chunkDurationMs);
      final startByte = ((startMs / totalDurationMs) * audioBytes.length).floor();
      final endByte = math.max(
        startByte + 1,
        math.min(
          audioBytes.length,
          ((endMs / totalDurationMs) * audioBytes.length).ceil(),
        ),
      );
      segments.add(
        AudioSegmentInput(
          segmentIndex: index++,
          audioBytes: Uint8List.sublistView(audioBytes, startByte, endByte),
          mimeType: mimeType,
          audioFormat: ext,
          startMs: startMs,
          endMs: endMs,
          estimatedSnrDb: estimatedSnrDb,
        ),
      );
      if (endMs >= totalDurationMs) break;
      startMs += stepMs;
    }

    return segments;
  }
}

/// Chunked Hybrid Offline-First + Consent-Gated FREE_ONLY_MODE Cloud STT Service.
///
/// Guarantees:
/// - Processes long audio files chunk-by-chunk with exact `[start_ms, end_ms]` traceability.
/// - Runs offline local STT first; escalates to verified `$0` cloud multimodal STT ONLY
///   with explicit `PrivacyConsentService` consent.
/// - Strictly rejects paid/unverified STT models (including `groq:whisper-large-v3` & `whisper-large-v3-turbo`).
/// - Detects noisy recordings (`estimatedSnrDb < 10.0`) and never silently drops failed segments.
class HybridSttService {
  HybridSttService({
    required LocalSttEngine localEngine,
    SecureAiGatewayClient? gatewayClient,
    this.minAcceptableConfidence = 0.70,
    this.noiseSnrThresholdDb = 10.0,
  })  : _local = localEngine,
        _gateway = gatewayClient;

  final LocalSttEngine _local;
  final SecureAiGatewayClient? _gateway;
  final double minAcceptableConfidence;
  final double noiseSnrThresholdDb;

  Future<SttBatchResult> transcribeSegments({
    required List<AudioSegmentInput> segments,
    bool allowCloudEscalation = false,
    String cloudProviderId = 'google_ai_studio',
    String cloudModelId = 'gemini-3.5-flash-lite',
  }) async {
    if (allowCloudEscalation &&
        !ApprovedMultimodalFreeCatalog.isApprovedForStt(
          cloudProviderId,
          cloudModelId,
        )) {
      throw MultimodalPolicyViolationException(
        providerId: cloudProviderId,
        modelId: cloudModelId,
        modality: 'audio',
        message:
            'STT model ($cloudProviderId, $cloudModelId) is not approved in FREE_ONLY_MODE.',
      );
    }

    final outcomes = <SttSegmentOutcome>[];
    final batchWarnings = <String>{};
    var maxEndMs = 0;

    for (final seg in segments) {
      if (seg.endMs > maxEndMs) maxEndMs = seg.endMs;
      final warnings = <String>[];
      if (seg.estimatedSnrDb != null && seg.estimatedSnrDb! < noiseSnrThresholdDb) {
        warnings.add('WARN_AUDIO_HIGH_NOISE');
      }

      SttEngineOutput? localOut;
      String? localErr;
      try {
        localOut = await _local.transcribe(seg);
      } catch (e) {
        localErr = e.toString();
        warnings.add('WARN_LOCAL_STT_FAILED');
      }

      final needsEscalation = localOut == null ||
          localOut.transcript.trim().isEmpty ||
          localOut.confidence < minAcceptableConfidence;

      if (needsEscalation && allowCloudEscalation && _gateway != null) {
        try {
          final cloudRes = await _gateway.processMultimodal(
            modality: 'audio',
            providerId: cloudProviderId,
            modelId: cloudModelId,
            mimeType: seg.mimeType,
            dataBase64: base64Encode(seg.audioBytes),
            prompt:
                'Transcribe all Arabic and English speech accurately. Preserve exact terminology.',
          );

          final text = cloudRes.content.trim();
          if (text.isNotEmpty) {
            outcomes.add(
              SttSegmentOutcome(
                segmentIndex: seg.segmentIndex,
                succeeded: true,
                transcript: text,
                startMs: seg.startMs,
                endMs: seg.endMs,
                engineId: '$cloudProviderId:$cloudModelId',
                confidence: 0.90,
                escalatedToCloud: true,
                sourceLocatorJson: _buildLocator(
                  seg: seg,
                  engineId: '$cloudProviderId:$cloudModelId',
                  confidence: 0.90,
                  escalated: true,
                ),
                warnings: warnings,
              ),
            );
            batchWarnings.addAll(warnings);
            continue;
          }
          warnings.add('WARN_CLOUD_STT_EMPTY_OUTPUT');
        } on ConsentRequiredException catch (e) {
          warnings.add('WARN_STT_CONSENT_REQUIRED');
          localErr = e.message;
        } catch (e) {
          warnings.add('WARN_CLOUD_STT_FAILED');
          localErr = e.toString();
        }
      } else if (needsEscalation && !allowCloudEscalation) {
        warnings.add('WARN_STT_OFFLINE_LOW_CONFIDENCE');
      }

      if (localOut != null && localOut.transcript.trim().isNotEmpty) {
        outcomes.add(
          SttSegmentOutcome(
            segmentIndex: seg.segmentIndex,
            succeeded: true,
            transcript: localOut.transcript.trim(),
            startMs: seg.startMs,
            endMs: seg.endMs,
            engineId: localOut.engineId,
            confidence: localOut.confidence,
            escalatedToCloud: false,
            sourceLocatorJson: _buildLocator(
              seg: seg,
              engineId: localOut.engineId,
              confidence: localOut.confidence,
              escalated: false,
            ),
            warnings: warnings,
          ),
        );
      } else {
        warnings.add('WARN_STT_CHUNK_FAILED_RECOVERABLE');
        outcomes.add(
          SttSegmentOutcome(
            segmentIndex: seg.segmentIndex,
            succeeded: false,
            transcript: '',
            startMs: seg.startMs,
            endMs: seg.endMs,
            engineId: _local.engineId,
            confidence: 0.0,
            escalatedToCloud: false,
            sourceLocatorJson: _buildLocator(
              seg: seg,
              engineId: _local.engineId,
              confidence: 0.0,
              escalated: false,
            ),
            warnings: warnings,
            errorDetail: localErr ?? 'STT produced empty transcript.',
            isRecoverable: true,
          ),
        );
      }
      batchWarnings.addAll(warnings);
    }

    return SttBatchResult(
      segments: outcomes,
      totalDurationMs: maxEndMs,
      warnings: batchWarnings.toList(),
    );
  }

  String _buildLocator({
    required AudioSegmentInput seg,
    required String engineId,
    required double confidence,
    required bool escalated,
  }) {
    return jsonEncode(<String, Object?>{
      'segment_index': seg.segmentIndex,
      'start_ms': seg.startMs,
      'end_ms': seg.endMs,
      'audio_format': seg.audioFormat,
      'engine': engineId,
      'confidence': double.parse(confidence.toStringAsFixed(3)),
      'escalated_to_cloud': escalated,
      if (seg.estimatedSnrDb != null) 'snr_db': seg.estimatedSnrDb,
    });
  }
}
