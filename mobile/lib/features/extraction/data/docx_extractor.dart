import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../../../core/errors/app_exceptions.dart';
import '../../knowledge_base/domain/document_models.dart';
import 'text_normalizer.dart';

/// Pure-Dart OOXML `.docx` extractor built on `archive` + `xml`.
///
/// Walks `word/document.xml` body elements in exact reading order:
/// - Extracts nested headings (`Heading1..6` / `w:outlineLvl`) into `sections`.
/// - Extracts paragraphs, list items, and multi-row tables (`w:tbl`).
/// - Detects embedded drawings/pictures/charts (`w:drawing`, `w:pict`) and
///   logs `WARN_EMBEDDED_VISUAL_NEEDS_VISION` without silent dropping.
class DocxExtractor {
  const DocxExtractor();

  UnifiedExtractionResult extract(String filePath) {
    final bytes = File(filePath).readAsBytesSync();
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      throw ExtractionException('Corrupted or invalid DOCX archive.', e);
    }

    final docFile = archive.files
        .where((f) => f.name == 'word/document.xml')
        .firstOrNull;
    if (docFile == null) {
      throw const ExtractionException('Missing word/document.xml in DOCX file.');
    }

    final doc = XmlDocument.parse(utf8.decode(docFile.content as List<int>));
    final body = doc.findAllElements('body', namespaceUri: '*').firstOrNull;
    if (body == null) {
      throw const ExtractionException('Missing document body in DOCX file.');
    }

    final sections = <ExtractedSectionRecord>[];
    final chunks = <ExtractedChunkRecord>[];
    final reports = <UnitReportRecord>[];
    final warnings = <String>[];

    final headingStack = <(int, String)>[];
    String? currentSectionKey;
    var sectionOrder = 0;
    var unitIdx = 0;

    for (final child in body.childElements) {
      final localName = child.name.local;
      if (localName == 'p') {
        final hasVisual = child
                .findAllElements('drawing', namespaceUri: '*')
                .isNotEmpty ||
            child.findAllElements('pict', namespaceUri: '*').isNotEmpty;
        final text = _extractParagraphText(child);
        final headingLevel = _detectHeadingLevel(child);

        if (text.trim().isEmpty && !hasVisual) {
          continue;
        }

        if (text.trim().isEmpty && hasVisual) {
          unitIdx++;
          const code = 'WARN_EMBEDDED_VISUAL_NEEDS_VISION';
          warnings.add('$code at DOCX unit $unitIdx');
          reports.add(
            UnitReportRecord(
              unitIndex: unitIdx,
              unitType: 'docx_visual',
              sourceLocator: {'block_index': unitIdx},
              status: ExtractionUnitStatus.needsVisionAi,
              warningCode: code,
              errorDetail: 'Embedded image or chart requires Vision AI / OCR.',
              isRecoverable: true,
            ),
          );
          continue;
        }

        unitIdx++;
        if (headingLevel != null) {
          while (
              headingStack.isNotEmpty && headingStack.last.$1 >= headingLevel) {
            headingStack.removeLast();
          }
          final parentKey = headingStack.isEmpty ? null : headingStack.last.$2;
          final localKey = 'docx_sec_${sectionOrder++}';
          headingStack.add((headingLevel, localKey));
          currentSectionKey = localKey;
          sections.add(
            ExtractedSectionRecord(
              localKey: localKey,
              parentLocalKey: parentKey,
              heading: text.trim(),
              level: headingLevel,
              orderIndex: sectionOrder - 1,
              startUnit: unitIdx,
            ),
          );
        }

        final normalized = ExtractionTextHelper.normalizeWhitespace(text);
        final locator = <String, Object?>{
          'block_index': unitIdx,
          'heading_level': ?headingLevel,
        };
        chunks.add(
          ExtractedChunkRecord(
            chunkIndex: chunks.length,
            sectionLocalKey: currentSectionKey,
            contentType: headingLevel != null ? 'heading' : 'text',
            rawText: text,
            normalizedText: normalized,
            tokenCountEst: ExtractionTextHelper.estimateTokenCount(normalized),
            sourceLocator: locator,
            needsVisualAi: hasVisual,
          ),
        );
        reports.add(
          UnitReportRecord(
            unitIndex: unitIdx,
            unitType: 'docx_section',
            sourceLocator: locator,
            status: ExtractionUnitStatus.extractedText,
            warningCode: hasVisual ? 'WARN_EMBEDDED_VISUAL_NEEDS_VISION' : null,
            errorDetail: hasVisual
                ? 'Paragraph text extracted; inline visual requires Vision AI.'
                : null,
            isRecoverable: hasVisual,
          ),
        );
        if (hasVisual) {
          warnings.add('WARN_EMBEDDED_VISUAL_NEEDS_VISION at DOCX unit $unitIdx');
        }
      } else if (localName == 'tbl') {
        unitIdx++;
        final tableRows = <List<String>>[];
        for (final tr in child.findElements('tr', namespaceUri: '*')) {
          final cells = <String>[];
          for (final tc in tr.findElements('tc', namespaceUri: '*')) {
            final cellText = tc
                .findElements('p', namespaceUri: '*')
                .map(_extractParagraphText)
                .where((s) => s.trim().isNotEmpty)
                .join('\n');
            cells.add(cellText);
          }
          if (cells.isNotEmpty) {
            tableRows.add(cells);
          }
        }

        if (tableRows.isEmpty) {
          reports.add(
            UnitReportRecord(
              unitIndex: unitIdx,
              unitType: 'docx_table',
              sourceLocator: {'block_index': unitIdx},
              status: ExtractionUnitStatus.intentionallyEmpty,
            ),
          );
          continue;
        }

        final rawTable = tableRows.map((r) => r.join(' | ')).join('\n');
        final normalized = ExtractionTextHelper.normalizeWhitespace(rawTable);
        final locator = <String, Object?>{
          'block_index': unitIdx,
          'row_count': tableRows.length,
          'rows': tableRows,
        };
        chunks.add(
          ExtractedChunkRecord(
            chunkIndex: chunks.length,
            sectionLocalKey: currentSectionKey,
            contentType: 'table',
            rawText: rawTable,
            normalizedText: normalized,
            tokenCountEst: ExtractionTextHelper.estimateTokenCount(normalized),
            sourceLocator: locator,
          ),
        );
        reports.add(
          UnitReportRecord(
            unitIndex: unitIdx,
            unitType: 'docx_table',
            sourceLocator: locator,
            status: ExtractionUnitStatus.extractedText,
          ),
        );
      }
    }

    if (reports.isEmpty) {
      reports.add(
        const UnitReportRecord(
          unitIndex: 1,
          unitType: 'docx_section',
          sourceLocator: {'block_index': 1},
          status: ExtractionUnitStatus.intentionallyEmpty,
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

  String _extractParagraphText(XmlElement pEl) {
    final sb = StringBuffer();
    for (final node in pEl.descendants) {
      if (node is XmlElement) {
        final local = node.name.local;
        if (local == 't') {
          sb.write(node.innerText);
        } else if (local == 'tab') {
          sb.write('\t');
        } else if (local == 'br' || local == 'cr') {
          sb.write('\n');
        }
      }
    }
    return sb.toString();
  }

  int? _detectHeadingLevel(XmlElement pEl) {
    final pPr = pEl.getElement('pPr', namespaceUri: '*');
    if (pPr == null) return null;

    final outline = pPr.getElement('outlineLvl', namespaceUri: '*');
    if (outline != null) {
      final val = int.tryParse(
        outline.getAttribute('val', namespaceUri: '*') ??
            outline.getAttribute('w:val') ??
            '',
      );
      if (val != null && val >= 0 && val <= 5) {
        return val + 1;
      }
    }

    final pStyle = pPr.getElement('pStyle', namespaceUri: '*');
    if (pStyle != null) {
      final val = pStyle.getAttribute('val', namespaceUri: '*') ??
          pStyle.getAttribute('w:val') ??
          '';
      final match = RegExp(r'^[Hh]eading\s*([1-6])$').firstMatch(val);
      if (match != null) {
        return int.parse(match.group(1)!);
      }
    }
    return null;
  }
}
