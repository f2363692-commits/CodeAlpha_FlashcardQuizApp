import 'dart:typed_data';

/// Strict FREE_ONLY_MODE allowlist for multimodal OCR (image) and STT (audio) cloud escalation.
/// Paid or unverified services (including Groq Whisper $0.111/hr & $0.04/hr) are strictly forbidden.
class ApprovedMultimodalModel {
  const ApprovedMultimodalModel({
    required this.providerId,
    required this.modelId,
    required this.supportsImageOcr,
    required this.supportsAudioStt,
  });

  final String providerId;
  final String modelId;
  final bool supportsImageOcr;
  final bool supportsAudioStt;
}

class ApprovedMultimodalFreeCatalog {
  const ApprovedMultimodalFreeCatalog._();

  static const List<ApprovedMultimodalModel> models = <ApprovedMultimodalModel>[
    ApprovedMultimodalModel(
      providerId: 'google_ai_studio',
      modelId: 'gemini-3.5-flash-lite',
      supportsImageOcr: true,
      supportsAudioStt: true,
    ),
    ApprovedMultimodalModel(
      providerId: 'google_ai_studio',
      modelId: 'gemini-flash-lite-latest',
      supportsImageOcr: true,
      supportsAudioStt: true,
    ),
  ];

  static bool isApprovedForOcr(String providerId, String modelId) {
    return models.any(
      (m) =>
          m.providerId == providerId &&
          m.modelId == modelId &&
          m.supportsImageOcr,
    );
  }

  static bool isApprovedForStt(String providerId, String modelId) {
    return models.any(
      (m) =>
          m.providerId == providerId &&
          m.modelId == modelId &&
          m.supportsAudioStt,
    );
  }

  static ApprovedMultimodalModel get defaultModel => models.first;
}

class MultimodalPolicyViolationException implements Exception {
  const MultimodalPolicyViolationException({
    required this.providerId,
    required this.modelId,
    required this.modality,
    required this.message,
  });

  final String providerId;
  final String modelId;
  final String modality;
  final String message;

  @override
  String toString() =>
      'MultimodalPolicyViolationException($modality $providerId:$modelId): $message';
}

class OcrBoundingBox {
  const OcrBoundingBox({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final double x;
  final double y;
  final double width;
  final double height;

  Map<String, double> toJson() => <String, double>{
        'x': x,
        'y': y,
        'w': width,
        'h': height,
      };
}

class OcrPageInput {
  const OcrPageInput({
    required this.unitIndex,
    required this.imageBytes,
    required this.mimeType,
    this.pageNumber,
    this.imageIndex,
    this.isLowQuality = false,
    this.skewDegrees = 0.0,
    this.expectedArabic = false,
  });

  final int unitIndex;
  final Uint8List imageBytes;
  final String mimeType;
  final int? pageNumber;
  final int? imageIndex;
  final bool isLowQuality;
  final double skewDegrees;
  final bool expectedArabic;
}

class OcrEngineOutput {
  const OcrEngineOutput({
    required this.text,
    required this.confidence,
    required this.engineId,
    this.boundingBox,
    this.detectedLanguage = 'mixed',
  });

  final String text;
  final double confidence;
  final String engineId;
  final OcrBoundingBox? boundingBox;
  final String detectedLanguage;
}

class OcrUnitOutcome {
  const OcrUnitOutcome({
    required this.unitIndex,
    required this.succeeded,
    required this.text,
    required this.engineId,
    required this.confidence,
    required this.escalatedToCloud,
    required this.sourceLocatorJson,
    required this.warnings,
    this.errorDetail,
    this.isRecoverable = true,
  });

  final int unitIndex;
  final bool succeeded;
  final String text;
  final String engineId;
  final double confidence;
  final bool escalatedToCloud;
  final String sourceLocatorJson;
  final List<String> warnings;
  final String? errorDetail;
  final bool isRecoverable;
}

class OcrBatchResult {
  const OcrBatchResult({
    required this.units,
    required this.warnings,
  });

  final List<OcrUnitOutcome> units;
  final List<String> warnings;

  int get totalUnits => units.length;
  int get extractedUnits => units.where((u) => u.succeeded).length;
  int get failedUnits => units.where((u) => !u.succeeded).length;
}

class AudioSegmentInput {
  const AudioSegmentInput({
    required this.segmentIndex,
    required this.audioBytes,
    required this.mimeType,
    required this.audioFormat,
    required this.startMs,
    required this.endMs,
    this.estimatedSnrDb,
  });

  final int segmentIndex;
  final Uint8List audioBytes;
  final String mimeType;
  final String audioFormat;
  final int startMs;
  final int endMs;
  final double? estimatedSnrDb;
}

class SttEngineOutput {
  const SttEngineOutput({
    required this.transcript,
    required this.confidence,
    required this.engineId,
    this.detectedLanguage = 'mixed',
  });

  final String transcript;
  final double confidence;
  final String engineId;
  final String detectedLanguage;
}

class SttSegmentOutcome {
  const SttSegmentOutcome({
    required this.segmentIndex,
    required this.succeeded,
    required this.transcript,
    required this.startMs,
    required this.endMs,
    required this.engineId,
    required this.confidence,
    required this.escalatedToCloud,
    required this.sourceLocatorJson,
    required this.warnings,
    this.errorDetail,
    this.isRecoverable = true,
  });

  final int segmentIndex;
  final bool succeeded;
  final String transcript;
  final int startMs;
  final int endMs;
  final String engineId;
  final double confidence;
  final bool escalatedToCloud;
  final String sourceLocatorJson;
  final List<String> warnings;
  final String? errorDetail;
  final bool isRecoverable;
}

class SttBatchResult {
  const SttBatchResult({
    required this.segments,
    required this.totalDurationMs,
    required this.warnings,
  });

  final List<SttSegmentOutcome> segments;
  final int totalDurationMs;
  final List<String> warnings;

  int get totalSegments => segments.length;
  int get extractedSegments => segments.where((s) => s.succeeded).length;
  int get failedSegments => segments.where((s) => !s.succeeded).length;
}
