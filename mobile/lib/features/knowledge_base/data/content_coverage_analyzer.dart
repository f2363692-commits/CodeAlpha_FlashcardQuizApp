import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../core/database/app_database.dart';
import '../../extraction/data/extraction_quality_evaluator.dart';
import '../../nlp/domain/text_preprocessor.dart';

class ContentCoverageReport {
  const ContentCoverageReport({
    required this.documentId,
    required this.totalSourceUnits,
    required this.extractedSourceUnits,
    required this.nonExtractableUnits,
    required this.totalSections,
    required this.coveredSections,
    required this.uncoveredSectionIds,
    required this.totalChunks,
    required this.tableChunksCount,
    required this.languageBreakdown,
    required this.missingUnitIndices,
    required this.duplicateChunkIndices,
    required this.incompleteChunkIds,
    required this.inconsistentLocatorChunkIds,
    required this.hasNonExtractableContent,
    this.garbledChunkIds = const <String>[],
  });

  final String documentId;
  final int totalSourceUnits;
  final int extractedSourceUnits;
  final int nonExtractableUnits;
  final int totalSections;
  final int coveredSections;
  final List<String> uncoveredSectionIds;
  final int totalChunks;
  final int tableChunksCount;

  /// Breakdown by `'ar' | 'en' | 'mixed' | 'unknown'`.
  final Map<String, int> languageBreakdown;

  /// Expected 1..totalSourceUnits indices missing from `document_unit_reports`.
  final List<int> missingUnitIndices;

  /// Duplicate chunk indices with identical normalized text & locator.
  final List<int> duplicateChunkIndices;

  /// Chunk IDs with empty rawText or zero estimated tokens.
  final List<String> incompleteChunkIds;

  /// Chunk IDs with invalid/unparseable or empty `source_locator_json`.
  final List<String> inconsistentLocatorChunkIds;

  /// True when any unit is `needs_ocr`, `needs_vision_ai`, `needs_stt`, or
  /// `unsupported_or_failed`. A coverage ratio NEVER implies missing content
  /// was preserved when this flag is true.
  final bool hasNonExtractableContent;

  /// Chunk IDs quarantined due to garbled fonts, mojibake, symbol soup,
  /// detached Arabic, or low extraction confidence (`< 0.45`).
  final List<String> garbledChunkIds;

  double get extractableCoverageRatio {
    if (totalSourceUnits == 0) return 0.0;
    return extractedSourceUnits / totalSourceUnits;
  }

  bool get isStructurallyConsistent =>
      missingUnitIndices.isEmpty &&
      duplicateChunkIndices.isEmpty &&
      incompleteChunkIds.isEmpty &&
      inconsistentLocatorChunkIds.isEmpty;
}

/// Tracks document coverage and integrity across extracted units, sections,
/// chunks, tables, and Arabic/English/Mixed language slices.
///
/// Explicitly detects missing units, duplicate processing, incomplete chunks,
/// and source-locator inconsistencies without ever pruning source content.
class ContentCoverageAnalyzer {
  ContentCoverageAnalyzer(
    this._db, {
    TextPreprocessor? preprocessor,
    ExtractionQualityEvaluator qualityEvaluator =
        const ExtractionQualityEvaluator(),
  })  : _preprocessor = preprocessor ?? const TextPreprocessor(),
        _qualityEvaluator = qualityEvaluator;

  final AppDatabase _db;
  final TextPreprocessor _preprocessor;
  final ExtractionQualityEvaluator _qualityEvaluator;

  Future<ContentCoverageReport> analyzeDocument(String documentId) async {
    final doc = await (_db.select(_db.documents)
          ..where((d) => d.id.equals(documentId)))
        .getSingle();
    final sections = await (_db.select(_db.documentSections)
          ..where((s) => s.documentId.equals(documentId)))
        .get();
    final chunks = await (_db.select(_db.documentChunks)
          ..where((c) => c.documentId.equals(documentId)))
        .get();
    final reports = await (_db.select(_db.documentUnitReports)
          ..where((u) => u.documentId.equals(documentId)))
        .get();

    // 1. Check for missing unit indices (Zero Silent Drop verification)
    final reportedIndices = reports.map((r) => r.unitIndex).toSet();
    final missingUnits = <int>[];
    for (var i = 1; i <= doc.totalUnits; i++) {
      if (!reportedIndices.contains(i)) {
        missingUnits.add(i);
      }
    }

    var extractedUnits = 0;
    var nonExtractable = 0;
    for (final r in reports) {
      if (r.status == 'extracted_text') {
        extractedUnits++;
      } else if (r.status != 'intentionally_empty') {
        nonExtractable++;
      }
    }

    // 2. Inspect chunks for completeness, duplicates, language slices, & locators
    final seenFingerprints = <String>{};
    final duplicateIndices = <int>[];
    final incompleteIds = <String>[];
    final inconsistentLocators = <String>[];
    final garbledChunkIds = <String>[];
    final sectionIdsWithChunks = <String>{};
    final langCounts = <String, int>{
      'ar': 0,
      'en': 0,
      'mixed': 0,
      'unknown': 0,
    };
    var tableCount = 0;

    for (final c in chunks) {
      if (c.sectionId != null) {
        sectionIdsWithChunks.add(c.sectionId!);
      }
      if (c.contentType == 'table') {
        tableCount++;
      }

      if (c.rawText.trim().isEmpty || c.tokenCountEst <= 0) {
        incompleteIds.add(c.id);
      }

      if (c.extractionConfidence < _qualityEvaluator.quarantineThreshold ||
          _qualityEvaluator
              .evaluate(c.rawText, contentType: c.contentType)
              .isQuarantined) {
        garbledChunkIds.add(c.id);
      }

      final lang = _preprocessor.identifyLanguage(c.rawText).code;
      langCounts[lang] = (langCounts[lang] ?? 0) + 1;

      // Validate source_locator_json structure
      try {
        final decoded = jsonDecode(c.sourceLocatorJson);
        if (decoded is! Map || decoded.isEmpty) {
          inconsistentLocators.add(c.id);
        }
      } catch (_) {
        inconsistentLocators.add(c.id);
      }

      // Detect accidental duplicate processing (identical rawText + locator)
      final fp = sha256
          .convert(utf8.encode('${c.rawText}||${c.sourceLocatorJson}'))
          .toString();
      if (!seenFingerprints.add(fp)) {
        duplicateIndices.add(c.chunkIndex);
      }
    }

    final uncoveredSectionIds = <String>[];
    var coveredSections = 0;
    for (final s in sections) {
      if (sectionIdsWithChunks.contains(s.id) ||
          s.coverageStatus == 'covered') {
        coveredSections++;
      } else {
        uncoveredSectionIds.add(s.id);
      }
    }

    return ContentCoverageReport(
      documentId: documentId,
      totalSourceUnits: doc.totalUnits,
      extractedSourceUnits: extractedUnits,
      nonExtractableUnits: nonExtractable,
      totalSections: sections.length,
      coveredSections: coveredSections,
      uncoveredSectionIds: uncoveredSectionIds,
      totalChunks: chunks.length,
      tableChunksCount: tableCount,
      languageBreakdown: langCounts,
      missingUnitIndices: missingUnits,
      duplicateChunkIndices: duplicateIndices,
      incompleteChunkIds: incompleteIds,
      inconsistentLocatorChunkIds: inconsistentLocators,
      hasNonExtractableContent: nonExtractable > 0,
      garbledChunkIds: garbledChunkIds,
    );
  }
}
