import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../../../core/errors/app_exceptions.dart';
import '../../knowledge_base/domain/document_models.dart';
import 'text_normalizer.dart';

/// Pure-Dart OOXML `.xlsx` extractor built on `archive` + `xml`.
///
/// Extracts all worksheet names in workbook order, resolves shared strings,
/// inline strings, numbers, booleans, and formulas (`<f>`):
/// - Preserves cached `<v>` values alongside formula metadata when available.
/// - Preserves formula expressions and logs `WARN_FORMULA_NO_CACHED_VALUE`
///   when a formula cell lacks a cached value.
class XlsxExtractor {
  const XlsxExtractor();

  UnifiedExtractionResult extract(String filePath) {
    final bytes = File(filePath).readAsBytesSync();
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      throw ExtractionException('Corrupted or invalid XLSX archive.', e);
    }

    final files = <String, ArchiveFile>{
      for (final f in archive.files) f.name: f,
    };

    final workbookFile = files['xl/workbook.xml'];
    if (workbookFile == null) {
      throw const ExtractionException('Missing xl/workbook.xml in XLSX file.');
    }

    final sharedStrings = _parseSharedStrings(files['xl/sharedStrings.xml']);
    final relTargets = _parseRelationships(files['xl/_rels/workbook.xml.rels']);

    final workbookDoc =
        XmlDocument.parse(utf8.decode(workbookFile.content as List<int>));
    final sheetElements = workbookDoc.findAllElements('sheet').toList();

    final sections = <ExtractedSectionRecord>[];
    final chunks = <ExtractedChunkRecord>[];
    final reports = <UnitReportRecord>[];
    final warnings = <String>[];

    for (var sIdx = 0; sIdx < sheetElements.length; sIdx++) {
      final sheetEl = sheetElements[sIdx];
      final sheetName = sheetEl.getAttribute('name') ?? 'Sheet${sIdx + 1}';
      final relId = sheetEl.getAttribute('r:id') ?? sheetEl.getAttribute('id');
      final rawTarget = relId != null ? relTargets[relId] : null;
      final sheetPath = _normalizeSheetPath(rawTarget, sIdx + 1);
      final sheetFile = files[sheetPath];
      final unitNumber = sIdx + 1;
      final sectionKey = 'sheet_$unitNumber';

      sections.add(
        ExtractedSectionRecord(
          localKey: sectionKey,
          heading: sheetName,
          level: 1,
          orderIndex: sIdx,
          startUnit: unitNumber,
          endUnit: unitNumber,
        ),
      );

      if (sheetFile == null) {
        const code = 'WARN_XLSX_MISSING_SHEET';
        warnings.add('$code: Missing worksheet XML for "$sheetName" ($sheetPath)');
        reports.add(
          UnitReportRecord(
            unitIndex: unitNumber,
            unitType: 'xlsx_sheet',
            sourceLocator: {'sheet': sheetName, 'sheet_index': unitNumber},
            status: ExtractionUnitStatus.unsupportedOrFailed,
            warningCode: code,
            errorDetail: 'Worksheet XML "$sheetPath" not found in archive.',
            isRecoverable: false,
          ),
        );
        continue;
      }

      final sheetDoc =
          XmlDocument.parse(utf8.decode(sheetFile.content as List<int>));
      final rowEls = sheetDoc.findAllElements('row').toList();

      final parsedRows = <(int, List<String>)>[];
      var uncachedFormulaCount = 0;

      for (final rowEl in rowEls) {
        final rowNum = int.tryParse(rowEl.getAttribute('r') ?? '') ??
            (parsedRows.length + 1);
        final cellsByCol = <int, String>{};
        var maxCol = -1;

        for (final cellEl in rowEl.findElements('c')) {
          final ref = cellEl.getAttribute('r') ?? '';
          final colIdx = _columnIndexFromRef(ref, maxCol + 1);
          if (colIdx > maxCol) maxCol = colIdx;

          final type = cellEl.getAttribute('t');
          final fEl = cellEl.getElement('f');
          final vEl = cellEl.getElement('v');
          final isEl = cellEl.getElement('is');

          String cellValue = '';
          if (type == 's' && vEl != null) {
            final idx = int.tryParse(vEl.innerText.trim());
            if (idx != null && idx >= 0 && idx < sharedStrings.length) {
              cellValue = sharedStrings[idx];
            }
          } else if (type == 'inlineStr' && isEl != null) {
            cellValue = _extractRichTextWithoutPhonetics(isEl);
          } else if (type == 'b' && vEl != null) {
            cellValue = vEl.innerText.trim() == '1' ? 'TRUE' : 'FALSE';
          } else if (fEl != null) {
            final formulaExpr = fEl.innerText.trim();
            final cachedVal = vEl?.innerText.trim() ?? '';
            if (cachedVal.isNotEmpty) {
              cellValue = cachedVal;
            } else {
              uncachedFormulaCount++;
              cellValue = '=$formulaExpr';
            }
          } else if (vEl != null) {
            cellValue = vEl.innerText;
          }

          cellsByCol[colIdx] = cellValue;
        }

        if (maxCol >= 0) {
          final rowValues = List<String>.generate(
            maxCol + 1,
            (c) => cellsByCol[c] ?? '',
          );
          if (rowValues.any((v) => v.trim().isNotEmpty)) {
            parsedRows.add((rowNum, rowValues));
          }
        }
      }

      if (parsedRows.isEmpty) {
        reports.add(
          UnitReportRecord(
            unitIndex: unitNumber,
            unitType: 'xlsx_sheet',
            sourceLocator: {'sheet': sheetName, 'sheet_index': unitNumber},
            status: ExtractionUnitStatus.intentionallyEmpty,
          ),
        );
        continue;
      }

      final headerRowIdx = _detectHeaderRowIndex(parsedRows);
      final headers = parsedRows[headerRowIdx].$2;
      for (var rIdx = 0; rIdx < parsedRows.length; rIdx++) {
        final (rowNum, rowValues) = parsedRows[rIdx];
        final rawRow = rIdx <= headerRowIdx
            ? rowValues.where((v) => v.trim().isNotEmpty).join(' | ')
            : _formatMappedRow(headers, rowValues);
        final normalized = ExtractionTextHelper.normalizeWhitespace(rawRow);
        chunks.add(
          ExtractedChunkRecord(
            chunkIndex: chunks.length,
            sectionLocalKey: sectionKey,
            contentType: 'table',
            rawText: rawRow,
            normalizedText: normalized,
            tokenCountEst: ExtractionTextHelper.estimateTokenCount(normalized),
            sourceLocator: {
              'sheet': sheetName,
              'sheet_index': unitNumber,
              'row': rowNum,
              'cells': rowValues,
            },
          ),
        );
      }

      String? warningCode;
      String? errorDetail;
      if (uncachedFormulaCount > 0) {
        warningCode = 'WARN_FORMULA_NO_CACHED_VALUE';
        errorDetail =
            '$uncachedFormulaCount formula cell(s) in "$sheetName" had no cached value; formula expression preserved.';
        warnings.add('$warningCode: $errorDetail');
      }

      reports.add(
        UnitReportRecord(
          unitIndex: unitNumber,
          unitType: 'xlsx_sheet',
          sourceLocator: {
            'sheet': sheetName,
            'sheet_index': unitNumber,
            'row_count': parsedRows.length,
          },
          status: ExtractionUnitStatus.extractedText,
          warningCode: warningCode,
          errorDetail: errorDetail,
          isRecoverable: uncachedFormulaCount > 0,
        ),
      );
    }

    return UnifiedExtractionResult(
      extractionStatus: warnings.isEmpty ? 'extracted' : 'partial',
      totalUnits: reports.length,
      extractedUnits: reports
          .where((r) => r.status == ExtractionUnitStatus.extractedText)
          .length,
      sections: sections,
      chunks: chunks,
      unitReports: reports,
      warnings: warnings,
    );
  }

  List<String> _parseSharedStrings(ArchiveFile? file) {
    if (file == null) return const [];
    final doc = XmlDocument.parse(utf8.decode(file.content as List<int>));
    return doc
        .findAllElements('si')
        .map(_extractRichTextWithoutPhonetics)
        .toList();
  }

  /// Collects `<t>` text runs inside `<si>`/`<is>`/`<r>` while ignoring
  /// `<rPh>` phonetic guide runs (ruby annotations).
  String _extractRichTextWithoutPhonetics(XmlElement root) {
    final sb = StringBuffer();
    void walk(XmlNode node) {
      if (node is XmlElement) {
        if (node.name.local == 'rPh') return;
        if (node.name.local == 't') {
          sb.write(node.innerText);
          return;
        }
      }
      for (final child in node.children) {
        walk(child);
      }
    }

    walk(root);
    return sb.toString();
  }

  /// Detects a real multi-column table header row when row 0 is a single-cell
  /// title banner above the actual table headers.
  int _detectHeaderRowIndex(List<(int, List<String>)> parsedRows) {
    if (parsedRows.length <= 1) return 0;
    final firstNonEmpty =
        parsedRows.first.$2.where((c) => c.trim().isNotEmpty).length;
    if (firstNonEmpty >= 2) return 0;
    for (var i = 1; i < parsedRows.length && i < 6; i++) {
      final nonEmpty =
          parsedRows[i].$2.where((c) => c.trim().isNotEmpty).length;
      if (nonEmpty >= 2) return i;
    }
    return 0;
  }

  Map<String, String> _parseRelationships(ArchiveFile? file) {
    if (file == null) return const {};
    final doc = XmlDocument.parse(utf8.decode(file.content as List<int>));
    final map = <String, String>{};
    for (final rel in doc.findAllElements('Relationship')) {
      final id = rel.getAttribute('Id');
      final target = rel.getAttribute('Target');
      if (id != null && target != null) {
        map[id] = target;
      }
    }
    return map;
  }

  String _normalizeSheetPath(String? target, int fallbackIndex) {
    if (target == null || target.isEmpty) {
      return 'xl/worksheets/sheet$fallbackIndex.xml';
    }
    var cleaned = target.replaceAll('\\', '/');
    if (cleaned.startsWith('/')) cleaned = cleaned.substring(1);
    if (!cleaned.startsWith('xl/')) cleaned = 'xl/$cleaned';
    return cleaned;
  }

  int _columnIndexFromRef(String ref, int fallback) {
    final letters = RegExp(r'^[A-Za-z]+').stringMatch(ref);
    if (letters == null || letters.isEmpty) return fallback;
    var index = 0;
    for (final code in letters.toUpperCase().codeUnits) {
      index = index * 26 + (code - 64);
    }
    return index - 1;
  }

  String _formatMappedRow(List<String> headers, List<String> row) {
    final parts = <String>[];
    for (var i = 0; i < row.length; i++) {
      final header = i < headers.length && headers[i].trim().isNotEmpty
          ? headers[i].trim()
          : 'Col${i + 1}';
      parts.add('$header: ${row[i]}');
    }
    return parts.join(' | ');
  }
}
