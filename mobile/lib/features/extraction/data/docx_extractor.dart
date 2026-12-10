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

    final styleHeadingLevels = _parseStylesHeadingLevels(
      archive.files.where((f) => f.name == 'word/styles.xml').firstOrNull,
    );

    final sections = <ExtractedSectionRecord>[];
    final chunks = <ExtractedChunkRecord>[];
    final reports = <UnitReportRecord>[];
    final warnings = <String>[];

    final headingStack = <(int, String)>[];
    String? currentSectionKey;
    var sectionOrder = 0;
    var unitIdx = 0;

    for (final child in _collectBodyBlocks(body)) {
      final localName = child.name.local;
      if (localName == 'p') {
        final hasVisual = child
                .findAllElements('drawing', namespaceUri: '*')
                .isNotEmpty ||
            child.findAllElements('pict', namespaceUri: '*').isNotEmpty;
        final text = _extractParagraphText(child);
        final headingLevel = _detectHeadingLevel(child, styleHeadingLevels);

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

  /// Unfolds OOXML block containers (`w:sdt` -> `w:sdtContent`) in reading order
  /// so content controls never hide paragraphs, headings, or tables, while
  /// skipping `<mc:Fallback>` branches.
  Iterable<XmlElement> _collectBodyBlocks(XmlElement root) sync* {
    for (final child in root.childElements) {
      final local = child.name.local;
      if (local == 'Fallback') continue;
      if (local == 'p' || local == 'tbl') {
        yield child;
      } else if (local == 'sdt' || local == 'sdtContent' || local == 'AlternateContent' || local == 'Choice') {
        yield* _collectBodyBlocks(child);
      }
    }
  }

  /// Parses `word/styles.xml` so localized Word heading styles (e.g. Arabic
  /// "العنوان 1", French "Titre 1", or custom styles with `outlineLvl`/`basedOn`)
  /// are recognized reliably alongside `Heading1..6`.
  Map<String, int> _parseStylesHeadingLevels(ArchiveFile? stylesFile) {
    if (stylesFile == null) return const <String, int>{};
    try {
      final doc =
          XmlDocument.parse(utf8.decode(stylesFile.content as List<int>));
      final direct = <String, int>{};
      final basedOn = <String, String>{};
      for (final style in doc.findAllElements('style', namespaceUri: '*')) {
        final styleId = style.getAttribute('styleId', namespaceUri: '*') ??
            style.getAttribute('w:styleId');
        if (styleId == null || styleId.isEmpty) continue;

        final pPr = style.getElement('pPr', namespaceUri: '*');
        final outline = pPr?.getElement('outlineLvl', namespaceUri: '*');
        if (outline != null) {
          final val = int.tryParse(
            outline.getAttribute('val', namespaceUri: '*') ??
                outline.getAttribute('w:val') ??
                '',
          );
          if (val != null && val >= 0 && val <= 5) {
            direct[styleId] = val + 1;
          }
        }

        final nameEl = style.getElement('name', namespaceUri: '*');
        final nameVal = nameEl?.getAttribute('val', namespaceUri: '*') ??
            nameEl?.getAttribute('w:val') ??
            '';
        final headingMatch = RegExp(
          r'^(?:heading|titre|überschrift|encabezado|عنوان|العنوان)\s*([1-6])$',
          caseSensitive: false,
        ).firstMatch(nameVal.trim());
        if (headingMatch != null) {
          direct.putIfAbsent(styleId, () => int.parse(headingMatch.group(1)!));
        }

        final baseEl = style.getElement('basedOn', namespaceUri: '*');
        final baseVal = baseEl?.getAttribute('val', namespaceUri: '*') ??
            baseEl?.getAttribute('w:val');
        if (baseVal != null && baseVal.isNotEmpty) {
          basedOn[styleId] = baseVal;
        }
      }

      // Resolve one level of inheritance through `basedOn`
      final resolved = Map<String, int>.from(direct);
      for (final entry in basedOn.entries) {
        if (!resolved.containsKey(entry.key) &&
            resolved.containsKey(entry.value)) {
          resolved[entry.key] = resolved[entry.value]!;
        }
      }
      return resolved;
    } catch (_) {
      return const <String, int>{};
    }
  }

  String _extractParagraphText(XmlElement pEl) {
    final sb = StringBuffer();
    void walk(XmlNode node) {
      if (node is XmlElement) {
        final local = node.name.local;
        // Skip <mc:Fallback> so <mc:AlternateContent> never duplicates <mc:Choice>
        if (local == 'Fallback') return;
        if (local == 't') {
          sb.write(node.innerText);
          return;
        } else if (local == 'tab') {
          sb.write('\t');
          return;
        } else if (local == 'br' || local == 'cr') {
          sb.write('\n');
          return;
        }
      }
      for (final child in node.children) {
        walk(child);
      }
    }

    walk(pEl);
    return sb.toString();
  }

  int? _detectHeadingLevel(
    XmlElement pEl,
    Map<String, int> styleHeadingLevels,
  ) {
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
      final val = (pStyle.getAttribute('val', namespaceUri: '*') ??
              pStyle.getAttribute('w:val') ??
              '')
          .trim();
      final mapped = styleHeadingLevels[val];
      if (mapped != null) return mapped;
      final match = RegExp(
        r'^(?:heading|titre|عنوان|العنوان)\s*([1-6])$',
        caseSensitive: false,
      ).firstMatch(val);
      if (match != null) {
        return int.parse(match.group(1)!);
      }
    }
    return null;
  }
}
