import 'dart:convert';
import 'dart:io';

import 'package:flashcard_quiz_app/features/extraction/data/unified_extraction_pipeline.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/domain/document_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

DocumentIngestionCategory _categoryForExt(String ext) {
  switch (ext.toLowerCase()) {
    case '.pdf':
      return DocumentIngestionCategory.pdf;
    case '.docx':
      return DocumentIngestionCategory.docx;
    case '.pptx':
      return DocumentIngestionCategory.pptx;
    case '.xlsx':
      return DocumentIngestionCategory.xlsx;
    case '.csv':
      return DocumentIngestionCategory.csv;
    case '.txt':
    case '.md':
      return DocumentIngestionCategory.textMarkdown;
    default:
      throw ArgumentError('Unsupported benchmark ext: $ext');
  }
}

double _charValidityRatio(String text) {
  var nonSpace = 0;
  var bad = 0;
  for (final r in text.runes) {
    if (r == 0x20 || r == 0x0A || r == 0x0D || r == 0x09) continue;
    nonSpace++;
    if (r == 0xFFFD || (r >= 0xE000 && r <= 0xF8FF) || r < 0x20) {
      bad++;
    }
  }
  if (nonSpace == 0) return 0.0;
  return (nonSpace - bad) / nonSpace;
}

int _countPresentationForms(String text) {
  var count = 0;
  for (final r in text.runes) {
    if ((r >= 0xFB50 && r <= 0xFDFF) || (r >= 0xFE70 && r <= 0xFEFF)) {
      count++;
    }
  }
  return count;
}

int _countCanonicalArabic(String text) {
  var count = 0;
  for (final r in text.runes) {
    if (r >= 0x0621 && r <= 0x064A) count++;
  }
  return count;
}

int _countOccurrences(String haystack, String needle) {
  if (needle.isEmpty) return 0;
  var count = 0;
  var idx = 0;
  while (true) {
    idx = haystack.indexOf(needle, idx);
    if (idx == -1) break;
    count++;
    idx += needle.length;
  }
  return count;
}

void main() {
  test('Phase 1 Extraction Benchmark Corpus Measurement', () async {
    final fixturesDir = Directory(
      p.join(
        Directory.current.path,
        'test',
        'fixtures',
        'extraction_benchmark',
      ),
    );
    expect(fixturesDir.existsSync(), isTrue);

    final truthJson = jsonDecode(
      File(p.join(fixturesDir.path, 'expected_ground_truth.json'))
          .readAsStringSync(),
    ) as Map<String, dynamic>;

    const pipeline = UnifiedExtractionPipeline();
    final rows = <Map<String, Object?>>[];

    for (final entry in truthJson.entries) {
      final fileName = entry.key;
      final spec = entry.value as Map<String, dynamic>;
      final filePath = p.join(fixturesDir.path, fileName);
      final ext = p.extension(fileName);
      final category = _categoryForExt(ext);

      try {
        final res = await pipeline.extractInBackground(
          localPath: filePath,
          fileExt: ext,
          category: category,
        );
        final fullText = res.chunks.map((c) => c.rawText).join('\n');
        final keyPhrases =
            (spec['key_phrases'] as List?)?.cast<String>() ?? const <String>[];
        var matchedPhrases = 0;
        for (final kp in keyPhrases) {
          if (fullText.contains(kp)) matchedPhrases++;
        }
        final recall =
            keyPhrases.isEmpty ? null : matchedPhrases / keyPhrases.length;

        final uniquePhrase = spec['expected_unique_phrase'] as String?;
        final uniqueOccurrences =
            uniquePhrase == null ? null : _countOccurrences(fullText, uniquePhrase);

        final needsOcrCount = res.unitReports
            .where((u) => u.status == ExtractionUnitStatus.needsOcr)
            .length;

        rows.add(<String, Object?>{
          'file': fileName,
          'status': res.extractionStatus,
          'total_units': res.totalUnits,
          'extracted_units': res.extractedUnits,
          'needs_ocr': needsOcrCount,
          'sections': res.sections.length,
          'chunks': res.chunks.length,
          'chars': fullText.length,
          'ar_canonical': _countCanonicalArabic(fullText),
          'ar_pres_forms': _countPresentationForms(fullText),
          'char_validity': double.parse(_charValidityRatio(fullText).toStringAsFixed(3)),
          'phrase_recall': recall == null ? null : double.parse(recall.toStringAsFixed(3)),
          'unique_phrase_hits': uniqueOccurrences,
          'warnings': res.warnings,
          'sample_80': fullText.replaceAll(RegExp(r'\s+'), ' ').trim().substring(
                0,
                fullText.replaceAll(RegExp(r'\s+'), ' ').trim().length > 80
                    ? 80
                    : fullText.replaceAll(RegExp(r'\s+'), ' ').trim().length,
              ),
        });
      } catch (e) {
        rows.add(<String, Object?>{
          'file': fileName,
          'status': 'EXCEPTION',
          'error': e.toString(),
        });
      }
    }

    // Print deterministic JSON benchmark telemetry for report capture
    // ignore: avoid_print
    print('BENCHMARK_RESULTS_JSON:${jsonEncode(rows)}');
    expect(rows.length, equals(truthJson.length));
  });
}
