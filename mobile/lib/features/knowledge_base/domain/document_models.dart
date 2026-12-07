import 'dart:convert';

enum DocumentIngestionCategory {
  textMarkdown('text_markdown'),
  csv('csv'),
  xlsx('xlsx'),
  docx('docx'),
  pptx('pptx'),
  pdf('pdf'),
  image('image'),
  audio('audio');

  const DocumentIngestionCategory(this.value);
  final String value;
}

enum ExtractionUnitStatus {
  extractedText('extracted_text'),
  needsOcr('needs_ocr'),
  needsVisionAi('needs_vision_ai'),
  needsStt('needs_stt'),
  intentionallyEmpty('intentionally_empty'),
  unsupportedOrFailed('unsupported_or_failed');

  const ExtractionUnitStatus(this.value);
  final String value;
}

class StagedDocumentFile {
  const StagedDocumentFile({
    required this.localPath,
    required this.originalName,
    required this.fileExt,
    required this.mimeType,
    required this.sizeBytes,
    required this.checksumSha256,
    required this.category,
  });

  final String localPath;
  final String originalName;
  final String fileExt;
  final String mimeType;
  final int sizeBytes;
  final String checksumSha256;
  final DocumentIngestionCategory category;
}

class ExtractedSectionRecord {
  const ExtractedSectionRecord({
    required this.localKey,
    this.parentLocalKey,
    required this.heading,
    required this.level,
    required this.orderIndex,
    this.startUnit,
    this.endUnit,
  });

  final String localKey;
  final String? parentLocalKey;
  final String heading;
  final int level;
  final int orderIndex;
  final int? startUnit;
  final int? endUnit;
}

class ExtractedChunkRecord {
  const ExtractedChunkRecord({
    required this.chunkIndex,
    this.sectionLocalKey,
    required this.contentType,
    required this.rawText,
    required this.normalizedText,
    required this.tokenCountEst,
    required this.sourceLocator,
    this.confidence = 1.0,
    this.needsVisualAi = false,
  });

  final int chunkIndex;
  final String? sectionLocalKey;
  final String contentType;
  final String rawText;
  final String normalizedText;
  final int tokenCountEst;
  final Map<String, Object?> sourceLocator;
  final double confidence;
  final bool needsVisualAi;

  String get sourceLocatorJson => jsonEncode(sourceLocator);
}

class UnitReportRecord {
  const UnitReportRecord({
    required this.unitIndex,
    required this.unitType,
    required this.sourceLocator,
    required this.status,
    this.warningCode,
    this.errorDetail,
    this.isRecoverable = false,
  });

  final int unitIndex;
  final String unitType;
  final Map<String, Object?> sourceLocator;
  final ExtractionUnitStatus status;
  final String? warningCode;
  final String? errorDetail;
  final bool isRecoverable;

  String get sourceLocatorJson => jsonEncode(sourceLocator);
}

class UnifiedExtractionResult {
  const UnifiedExtractionResult({
    required this.extractionStatus,
    required this.totalUnits,
    required this.extractedUnits,
    required this.sections,
    required this.chunks,
    required this.unitReports,
    this.warnings = const [],
  });

  final String extractionStatus;
  final int totalUnits;
  final int extractedUnits;
  final List<ExtractedSectionRecord> sections;
  final List<ExtractedChunkRecord> chunks;
  final List<UnitReportRecord> unitReports;
  final List<String> warnings;

  /// Verifies the Zero Silent Drop accounting invariant:
  /// every source unit has an explicit status report, and every non-extracted
  /// non-empty unit carries a warning code.
  bool get satisfiesZeroSilentDrop {
    if (totalUnits != unitReports.length) return false;
    final extractedCount = unitReports
        .where((u) => u.status == ExtractionUnitStatus.extractedText)
        .length;
    if (extractedCount != extractedUnits) return false;
    for (final report in unitReports) {
      if (report.status != ExtractionUnitStatus.extractedText &&
          report.status != ExtractionUnitStatus.intentionallyEmpty) {
        if (report.warningCode == null || report.warningCode!.trim().isEmpty) {
          return false;
        }
      }
    }
    return true;
  }
}

class DocumentImportOutcome {
  const DocumentImportOutcome({
    required this.documentId,
    required this.deduplicated,
    required this.checksumSha256,
    this.extractionResult,
  });

  final String documentId;
  final bool deduplicated;
  final String checksumSha256;
  final UnifiedExtractionResult? extractionResult;
}
