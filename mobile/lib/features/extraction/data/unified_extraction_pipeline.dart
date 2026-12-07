import 'dart:isolate';

import '../../knowledge_base/domain/document_models.dart';
import 'csv_extractor.dart';
import 'digital_pdf_extractor.dart';
import 'docx_extractor.dart';
import 'pptx_extractor.dart';
import 'txt_markdown_extractor.dart';
import 'xlsx_extractor.dart';

/// Unified Phase 1 local structural extraction pipeline.
///
/// Runs all format parsers inside a background [Isolate.run] so the main
/// Flutter UI thread stays unblocked.
///
/// Phase 1 boundaries:
/// - Executes structural extraction for TXT, Markdown, CSV, XLSX, DOCX,
///   PPTX (+ speaker notes), and Digital PDF native text.
/// - Records ingested images and audio files (including `.aac`) with explicit
///   `needs_ocr` / `needs_stt` unit reports and warnings without running OCR
///   or STT in Phase 1.
class UnifiedExtractionPipeline {
  const UnifiedExtractionPipeline();

  Future<UnifiedExtractionResult> extractInBackground({
    required String localPath,
    required String fileExt,
    required DocumentIngestionCategory category,
  }) async {
    return Isolate.run(
      () => _extractSync(
        localPath: localPath,
        fileExt: fileExt.toLowerCase(),
        category: category,
      ),
    );
  }

  static UnifiedExtractionResult _extractSync({
    required String localPath,
    required String fileExt,
    required DocumentIngestionCategory category,
  }) {
    switch (category) {
      case DocumentIngestionCategory.textMarkdown:
        return const TxtMarkdownExtractor().extract(
          localPath,
          isMarkdown: fileExt == '.md' || fileExt == '.markdown',
        );
      case DocumentIngestionCategory.csv:
        return const CsvExtractor().extract(localPath);
      case DocumentIngestionCategory.xlsx:
        return const XlsxExtractor().extract(localPath);
      case DocumentIngestionCategory.docx:
        return const DocxExtractor().extract(localPath);
      case DocumentIngestionCategory.pptx:
        return const PptxExtractor().extract(localPath);
      case DocumentIngestionCategory.pdf:
        return const DigitalPdfExtractor().extract(localPath);
      case DocumentIngestionCategory.image:
        return const UnifiedExtractionResult(
          extractionStatus: 'pending_ocr',
          totalUnits: 1,
          extractedUnits: 0,
          sections: [],
          chunks: [],
          unitReports: [
            UnitReportRecord(
              unitIndex: 1,
              unitType: 'image_file',
              sourceLocator: {'unit': 1, 'modality': 'image'},
              status: ExtractionUnitStatus.needsOcr,
              warningCode: 'WARN_IMAGE_PENDING_OCR',
              errorDetail:
                  'Image stored locally; OCR extraction is deferred to Phase 5.',
              isRecoverable: true,
            ),
          ],
          warnings: [
            'WARN_IMAGE_PENDING_OCR: Image ingested; OCR deferred to Phase 5.',
          ],
        );
      case DocumentIngestionCategory.audio:
        return const UnifiedExtractionResult(
          extractionStatus: 'pending_stt',
          totalUnits: 1,
          extractedUnits: 0,
          sections: [],
          chunks: [],
          unitReports: [
            UnitReportRecord(
              unitIndex: 1,
              unitType: 'audio_file',
              sourceLocator: {'unit': 1, 'modality': 'audio'},
              status: ExtractionUnitStatus.needsStt,
              warningCode: 'WARN_AUDIO_PENDING_STT',
              errorDetail:
                  'Audio stored locally; Speech-to-Text is deferred to Phase 5.',
              isRecoverable: true,
            ),
          ],
          warnings: [
            'WARN_AUDIO_PENDING_STT: Audio ingested; STT deferred to Phase 5.',
          ],
        );
    }
  }
}
