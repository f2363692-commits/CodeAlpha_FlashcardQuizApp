import 'dart:io';
import 'dart:typed_data';

import '../../knowledge_base/domain/document_models.dart';
import 'text_normalizer.dart';

/// RFC-4180 compliant CSV extractor with UTF-8, UTF-16LE/BE, and CP1256 support.
///
/// Handles UTF-8 BOM, UTF-16LE/BE, Windows-1256 Arabic legacy CSVs, quoted
/// multiline fields (`"line1\nline2"`), embedded commas, escaped double quotes
/// (`""`), Arabic & English cells, and reports unclosed-quote malformed rows.
class CsvExtractor {
  const CsvExtractor();

  UnifiedExtractionResult extract(String filePath) {
    final bytes = File(filePath).readAsBytesSync();
    final decoded =
        ExtractionTextHelper.decodeTextBytes(Uint8List.fromList(bytes));
    final input = ExtractionTextHelper.normalizeLineEndings(
      ExtractionTextHelper.stripUtf8Bom(decoded.text),
    );

    if (input.trim().isEmpty) {
      return const UnifiedExtractionResult(
        extractionStatus: 'extracted',
        totalUnits: 1,
        extractedUnits: 0,
        sections: [],
        chunks: [],
        unitReports: [
          UnitReportRecord(
            unitIndex: 1,
            unitType: 'csv_row',
            sourceLocator: {'row': 1},
            status: ExtractionUnitStatus.intentionallyEmpty,
          ),
        ],
      );
    }

    final rows = <List<String>>[];
    final malformedRowIndices = <int>{};
    final currentRow = <String>[];
    final cell = StringBuffer();
    var inQuotes = false;
    var rowStartIndex = 1;

    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          cell.write(ch);
        }
      } else {
        if (ch == '"' && cell.isEmpty) {
          inQuotes = true;
        } else if (ch == ',') {
          currentRow.add(cell.toString());
          cell.clear();
        } else if (ch == '\n') {
          currentRow.add(cell.toString());
          cell.clear();
          rows.add(List<String>.from(currentRow));
          currentRow.clear();
          rowStartIndex++;
        } else {
          cell.write(ch);
        }
      }
    }

    if (inQuotes) {
      malformedRowIndices.add(rowStartIndex);
    }
    if (cell.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(cell.toString());
      rows.add(List<String>.from(currentRow));
    }

    final headers = rows.isNotEmpty ? rows.first : const <String>[];
    final chunks = <ExtractedChunkRecord>[];
    final reports = <UnitReportRecord>[];
    final warnings = <String>[
      if (decoded.warningCode != null)
        '${decoded.warningCode}: Decoded CSV using ${decoded.encoding} fallback.',
    ];

    for (var r = 0; r < rows.length; r++) {
      final rowNum = r + 1;
      final row = rows[r];
      final locator = <String, Object?>{
        'row': rowNum,
        'column_count': row.length,
        'is_header': r == 0,
      };

      if (malformedRowIndices.contains(rowNum)) {
        const code = 'WARN_CSV_MALFORMED_ROW';
        warnings.add('$code at row $rowNum: unclosed quote');
        reports.add(
          UnitReportRecord(
            unitIndex: rowNum,
            unitType: 'csv_row',
            sourceLocator: locator,
            status: ExtractionUnitStatus.unsupportedOrFailed,
            warningCode: code,
            errorDetail: 'Unclosed quotation mark at CSV row $rowNum.',
            isRecoverable: true,
          ),
        );
        continue;
      }

      final allBlank = row.every((c) => c.trim().isEmpty);
      if (allBlank) {
        reports.add(
          UnitReportRecord(
            unitIndex: rowNum,
            unitType: 'csv_row',
            sourceLocator: locator,
            status: ExtractionUnitStatus.intentionallyEmpty,
          ),
        );
        continue;
      }

      final rawLine = r == 0
          ? row.join(' | ')
          : _formatMappedRow(headers, row);
      final normalized = ExtractionTextHelper.normalizeWhitespace(rawLine);

      chunks.add(
        ExtractedChunkRecord(
          chunkIndex: chunks.length,
          contentType: 'table',
          rawText: rawLine,
          normalizedText: normalized,
          tokenCountEst: ExtractionTextHelper.estimateTokenCount(normalized),
          sourceLocator: {
            ...locator,
            'cells': row,
          },
        ),
      );
      reports.add(
        UnitReportRecord(
          unitIndex: rowNum,
          unitType: 'csv_row',
          sourceLocator: locator,
          status: ExtractionUnitStatus.extractedText,
        ),
      );
    }

    final extractedCount = reports
        .where((r) => r.status == ExtractionUnitStatus.extractedText)
        .length;

    return UnifiedExtractionResult(
      extractionStatus: warnings.isEmpty ? 'extracted' : 'partial',
      totalUnits: reports.length,
      extractedUnits: extractedCount,
      sections: const [],
      chunks: chunks,
      unitReports: reports,
      warnings: warnings,
    );
  }

  String _formatMappedRow(List<String> headers, List<String> row) {
    final parts = <String>[];
    for (var c = 0; c < row.length; c++) {
      final header = c < headers.length && headers[c].trim().isNotEmpty
          ? headers[c].trim()
          : 'Col${c + 1}';
      parts.add('$header: ${row[c]}');
    }
    return parts.join(' | ');
  }
}
