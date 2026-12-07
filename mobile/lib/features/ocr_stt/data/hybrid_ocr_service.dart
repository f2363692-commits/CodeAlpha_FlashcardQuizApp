import 'dart:convert';

import '../../ai_gateway/data/secure_ai_gateway_client.dart';
import '../../privacy/data/privacy_consent_service.dart';
import '../domain/ocr_stt_models.dart';

/// 100% offline on-device OCR engine abstraction (e.g., Tesseract AR+EN or ML Kit Latin-only).
abstract class LocalOcrEngine {
  String get engineId;
  bool get supportsArabic;
  bool get supportsEnglish;
  Future<OcrEngineOutput> recognize(OcrPageInput page);
}

/// Hybrid Offline-First + Consent-Gated FREE_ONLY_MODE Cloud Vision OCR Service.
///
/// Guarantees:
/// - Runs local offline OCR first (0 network calls when offline or high confidence).
/// - Escalates to verified `$0` cloud Vision (`google_ai_studio:gemini-3.5-flash-lite`)
///   ONLY when local OCR fails, has low confidence, or lacks Arabic support AND
///   explicit user consent (`PrivacyConsentService`) is granted.
/// - Rejects any paid/unverified cloud OCR service (`MultimodalPolicyViolationException`).
/// - Preserves full Source Traceability (`page`, `image_index`, `bbox`, `engine`, `confidence`)
///   and NEVER silently drops failed or low-quality pages.
class HybridOcrService {
  HybridOcrService({
    required LocalOcrEngine localEngine,
    SecureAiGatewayClient? gatewayClient,
    this.minAcceptableConfidence = 0.72,
  })  : _local = localEngine,
        _gateway = gatewayClient;

  final LocalOcrEngine _local;
  final SecureAiGatewayClient? _gateway;
  final double minAcceptableConfidence;

  Future<OcrBatchResult> processPages({
    required List<OcrPageInput> pages,
    bool allowCloudEscalation = false,
    String cloudProviderId = 'google_ai_studio',
    String cloudModelId = 'gemini-3.5-flash-lite',
  }) async {
    if (allowCloudEscalation &&
        !ApprovedMultimodalFreeCatalog.isApprovedForOcr(
          cloudProviderId,
          cloudModelId,
        )) {
      throw MultimodalPolicyViolationException(
        providerId: cloudProviderId,
        modelId: cloudModelId,
        modality: 'image',
        message:
            'OCR model ($cloudProviderId, $cloudModelId) is not approved in FREE_ONLY_MODE.',
      );
    }

    final outcomes = <OcrUnitOutcome>[];
    final batchWarnings = <String>{};

    for (final page in pages) {
      final warnings = <String>[];
      if (page.isLowQuality) {
        warnings.add('WARN_OCR_LOW_QUALITY_IMAGE');
      }
      if (page.skewDegrees.abs() >= 5.0) {
        warnings.add('WARN_OCR_SKEWED_IMAGE');
      }

      OcrEngineOutput? localOut;
      String? localError;
      final localCanHandle = !page.expectedArabic || _local.supportsArabic;

      if (localCanHandle) {
        try {
          localOut = await _local.recognize(page);
        } catch (e) {
          localError = e.toString();
          warnings.add('WARN_LOCAL_OCR_FAILED');
        }
      } else {
        warnings.add('WARN_LOCAL_OCR_ARABIC_UNSUPPORTED');
      }

      final needsEscalation = localOut == null ||
          localOut.text.trim().isEmpty ||
          localOut.confidence < minAcceptableConfidence;

      if (needsEscalation && allowCloudEscalation && _gateway != null) {
        try {
          final cloudRes = await _gateway.processMultimodal(
            modality: 'image',
            providerId: cloudProviderId,
            modelId: cloudModelId,
            mimeType: page.mimeType,
            dataBase64: base64Encode(page.imageBytes),
            prompt:
                'Extract all Arabic and English text verbatim from this educational image/page. Preserve reading order.',
          );

          final extractedText = cloudRes.content.trim();
          if (extractedText.isNotEmpty) {
            final locator = _buildLocator(
              page: page,
              engineId: '$cloudProviderId:$cloudModelId',
              confidence: 0.92,
              escalated: true,
              bbox: localOut?.boundingBox,
            );
            outcomes.add(
              OcrUnitOutcome(
                unitIndex: page.unitIndex,
                succeeded: true,
                text: extractedText,
                engineId: '$cloudProviderId:$cloudModelId',
                confidence: 0.92,
                escalatedToCloud: true,
                sourceLocatorJson: locator,
                warnings: warnings,
              ),
            );
            batchWarnings.addAll(warnings);
            continue;
          }
          warnings.add('WARN_CLOUD_OCR_EMPTY_OUTPUT');
        } on ConsentRequiredException catch (e) {
          warnings.add('WARN_OCR_CONSENT_REQUIRED');
          localError = e.message;
        } catch (e) {
          warnings.add('WARN_CLOUD_OCR_FAILED');
          localError = e.toString();
        }
      } else if (needsEscalation && !allowCloudEscalation) {
        warnings.add('WARN_OCR_OFFLINE_LOW_CONFIDENCE');
      }

      // Fall back to best local output if non-empty, otherwise record explicit failure (Zero Silent Drop!)
      if (localOut != null && localOut.text.trim().isNotEmpty) {
        final locator = _buildLocator(
          page: page,
          engineId: localOut.engineId,
          confidence: localOut.confidence,
          escalated: false,
          bbox: localOut.boundingBox,
        );
        outcomes.add(
          OcrUnitOutcome(
            unitIndex: page.unitIndex,
            succeeded: true,
            text: localOut.text.trim(),
            engineId: localOut.engineId,
            confidence: localOut.confidence,
            escalatedToCloud: false,
            sourceLocatorJson: locator,
            warnings: warnings,
          ),
        );
      } else {
        warnings.add('WARN_OCR_UNIT_UNRECOVERED');
        final locator = _buildLocator(
          page: page,
          engineId: _local.engineId,
          confidence: 0.0,
          escalated: false,
          bbox: null,
        );
        outcomes.add(
          OcrUnitOutcome(
            unitIndex: page.unitIndex,
            succeeded: false,
            text: '',
            engineId: _local.engineId,
            confidence: 0.0,
            escalatedToCloud: false,
            sourceLocatorJson: locator,
            warnings: warnings,
            errorDetail: localError ?? 'OCR produced empty text.',
            isRecoverable: true,
          ),
        );
      }
      batchWarnings.addAll(warnings);
    }

    return OcrBatchResult(
      units: outcomes,
      warnings: batchWarnings.toList(),
    );
  }

  String _buildLocator({
    required OcrPageInput page,
    required String engineId,
    required double confidence,
    required bool escalated,
    required OcrBoundingBox? bbox,
  }) {
    return jsonEncode(<String, Object?>{
      if (page.pageNumber != null) 'page': page.pageNumber,
      if (page.imageIndex != null) 'image_index': page.imageIndex,
      'unit_index': page.unitIndex,
      'engine': engineId,
      'confidence': double.parse(confidence.toStringAsFixed(3)),
      'escalated_to_cloud': escalated,
      if (page.skewDegrees != 0.0) 'skew_degrees': page.skewDegrees,
      if (bbox != null) 'bbox': bbox.toJson(),
    });
  }
}
