import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../../../core/errors/app_exceptions.dart';
import '../../knowledge_base/domain/document_models.dart';
import 'text_normalizer.dart';

/// Pure-Dart OOXML `.pptx` extractor built on `archive` + `xml`.
///
/// Extracts slides in exact presentation order (`ppt/presentation.xml`),
/// slide body text & tables, and 100% of Speaker Notes (`ppt/notesSlides/*.xml`)
/// linked to their exact 1-based `slide_index`. Flags image-only slides
/// explicitly without silent dropping.
class PptxExtractor {
  const PptxExtractor();

  UnifiedExtractionResult extract(String filePath) {
    final bytes = File(filePath).readAsBytesSync();
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      throw ExtractionException('Corrupted or invalid PPTX archive.', e);
    }

    final files = <String, ArchiveFile>{
      for (final f in archive.files) f.name: f,
    };

    final slidePaths = _resolveOrderedSlidePaths(files);
    if (slidePaths.isEmpty) {
      throw const ExtractionException('No slides found in PPTX file.');
    }

    final sections = <ExtractedSectionRecord>[];
    final chunks = <ExtractedChunkRecord>[];
    final reports = <UnitReportRecord>[];
    final warnings = <String>[];

    for (var idx = 0; idx < slidePaths.length; idx++) {
      final slideNum = idx + 1;
      final slidePath = slidePaths[idx];
      final slideFile = files[slidePath];
      final sectionKey = 'slide_$slideNum';

      if (slideFile == null) {
        const code = 'WARN_PPTX_MISSING_SLIDE';
        warnings.add('$code: Slide $slideNum ($slidePath) missing from archive');
        reports.add(
          UnitReportRecord(
            unitIndex: slideNum,
            unitType: 'pptx_slide',
            sourceLocator: {'slide': slideNum},
            status: ExtractionUnitStatus.unsupportedOrFailed,
            warningCode: code,
            errorDetail: 'Slide XML "$slidePath" not found in PPTX archive.',
            isRecoverable: false,
          ),
        );
        continue;
      }

      final slideDoc =
          XmlDocument.parse(utf8.decode(slideFile.content as List<int>));
      final hasPicture =
          slideDoc.findAllElements('pic', namespaceUri: '*').isNotEmpty;

      final slideLines = <String>[];
      // Extract non-table text paragraphs while skipping <mc:Fallback>
      for (final sp in _findNonFallbackElements(slideDoc.rootElement, 'sp')) {
        final txBody = sp.getElement('txBody', namespaceUri: '*');
        if (txBody == null) continue;
        for (final pEl in txBody.findElements('p', namespaceUri: '*')) {
          final pText =
              _findNonFallbackElements(pEl, 't').map((t) => t.innerText).join();
          if (pText.trim().isNotEmpty) {
            slideLines.add(pText);
          }
        }
      }

      // Extract SmartArt diagram text linked from this slide (`ppt/diagrams/data*.xml`)
      for (final diagramLine in _extractSlideSmartArt(files, slidePath)) {
        if (!slideLines.contains(diagramLine)) {
          slideLines.add(diagramLine);
        }
      }

      // Extract slide tables
      final tableTexts = <String>[];
      for (final tbl in _findNonFallbackElements(slideDoc.rootElement, 'tbl')) {
        final rows = <String>[];
        for (final tr in tbl.findElements('tr', namespaceUri: '*')) {
          final cells = <String>[];
          for (final tc in tr.findElements('tc', namespaceUri: '*')) {
            final cellText = _findNonFallbackElements(tc, 't')
                .map((t) => t.innerText)
                .join()
                .trim();
            cells.add(cellText);
          }
          if (cells.any((c) => c.isNotEmpty)) {
            rows.add(cells.join(' | '));
          }
        }
        if (rows.isNotEmpty) {
          tableTexts.add(rows.join('\n'));
        }
      }

      final slideTitle = slideLines.isNotEmpty
          ? slideLines.first.trim()
          : 'Slide $slideNum';
      sections.add(
        ExtractedSectionRecord(
          localKey: sectionKey,
          heading: slideTitle,
          level: 1,
          orderIndex: idx,
          startUnit: slideNum,
          endUnit: slideNum,
        ),
      );

      final combinedSlideText = [
        ...slideLines,
        ...tableTexts,
      ].join('\n');

      // Extract Speaker Notes linked to this slide via slide rels
      final notesText = _extractSlideNotes(files, slidePath);

      if (combinedSlideText.trim().isEmpty && notesText.trim().isEmpty) {
        if (hasPicture) {
          const code = 'WARN_SCANNED_PAGE_NEEDS_OCR';
          warnings.add('$code at slide $slideNum (image-only slide)');
          reports.add(
            UnitReportRecord(
              unitIndex: slideNum,
              unitType: 'pptx_slide',
              sourceLocator: {'slide': slideNum},
              status: ExtractionUnitStatus.needsOcr,
              warningCode: code,
              errorDetail:
                  'Slide $slideNum contains image(s) with no extractable text.',
              isRecoverable: true,
            ),
          );
        } else {
          reports.add(
            UnitReportRecord(
              unitIndex: slideNum,
              unitType: 'pptx_slide',
              sourceLocator: {'slide': slideNum},
              status: ExtractionUnitStatus.intentionallyEmpty,
            ),
          );
        }
        continue;
      }

      if (combinedSlideText.trim().isNotEmpty) {
        final normalized =
            ExtractionTextHelper.normalizeWhitespace(combinedSlideText);
        chunks.add(
          ExtractedChunkRecord(
            chunkIndex: chunks.length,
            sectionLocalKey: sectionKey,
            contentType: tableTexts.isNotEmpty && slideLines.isEmpty
                ? 'table'
                : 'text',
            rawText: combinedSlideText,
            normalizedText: normalized,
            tokenCountEst: ExtractionTextHelper.estimateTokenCount(normalized),
            sourceLocator: {'slide': slideNum, 'is_speaker_note': false},
            needsVisualAi: hasPicture,
          ),
        );
      }

      if (notesText.trim().isNotEmpty) {
        final normalizedNotes =
            ExtractionTextHelper.normalizeWhitespace(notesText);
        chunks.add(
          ExtractedChunkRecord(
            chunkIndex: chunks.length,
            sectionLocalKey: sectionKey,
            contentType: 'slide_note',
            rawText: notesText,
            normalizedText: normalizedNotes,
            tokenCountEst:
                ExtractionTextHelper.estimateTokenCount(normalizedNotes),
            sourceLocator: {'slide': slideNum, 'is_speaker_note': true},
          ),
        );
      }

      reports.add(
        UnitReportRecord(
          unitIndex: slideNum,
          unitType: 'pptx_slide',
          sourceLocator: {
            'slide': slideNum,
            'has_speaker_notes': notesText.trim().isNotEmpty,
          },
          status: ExtractionUnitStatus.extractedText,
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

  List<String> _resolveOrderedSlidePaths(Map<String, ArchiveFile> files) {
    final presFile = files['ppt/presentation.xml'];
    final relsFile = files['ppt/_rels/presentation.xml.rels'];
    if (presFile != null && relsFile != null) {
      final relsDoc =
          XmlDocument.parse(utf8.decode(relsFile.content as List<int>));
      final relMap = <String, String>{};
      for (final rel in relsDoc.findAllElements('Relationship')) {
        final id = rel.getAttribute('Id');
        final target = rel.getAttribute('Target');
        if (id != null && target != null) {
          relMap[id] = target;
        }
      }

      final presDoc =
          XmlDocument.parse(utf8.decode(presFile.content as List<int>));
      final ordered = <String>[];
      for (final sldId in presDoc.findAllElements('sldId', namespaceUri: '*')) {
        final rId = sldId.getAttribute('id', namespaceUri: '*') ??
            sldId.getAttribute('r:id');
        final target = rId != null ? relMap[rId] : null;
        if (target != null) {
          var clean = target.replaceAll('\\', '/');
          if (clean.startsWith('/')) clean = clean.substring(1);
          if (!clean.startsWith('ppt/')) clean = 'ppt/$clean';
          ordered.add(clean);
        }
      }
      if (ordered.isNotEmpty) return ordered;
    }

    // Fallback: sort ppt/slides/slideN.xml numerically
    final slideEntries = files.keys
        .where((k) => RegExp(r'^ppt/slides/slide\d+\.xml$').hasMatch(k))
        .toList()
      ..sort((a, b) {
        final na = int.parse(RegExp(r'slide(\d+)\.xml$').firstMatch(a)!.group(1)!);
        final nb = int.parse(RegExp(r'slide(\d+)\.xml$').firstMatch(b)!.group(1)!);
        return na.compareTo(nb);
      });
    return slideEntries;
  }

  String _extractSlideNotes(
    Map<String, ArchiveFile> files,
    String slidePath,
  ) {
    final slideName = slidePath.split('/').last;
    final relPath = 'ppt/slides/_rels/$slideName.rels';
    final relFile = files[relPath];
    if (relFile == null) return '';

    final relDoc = XmlDocument.parse(utf8.decode(relFile.content as List<int>));
    String? notesTarget;
    for (final rel in relDoc.findAllElements('Relationship')) {
      final type = rel.getAttribute('Type') ?? '';
      final target = rel.getAttribute('Target') ?? '';
      if (type.contains('notesSlide') || target.contains('notesSlides/')) {
        notesTarget = target;
        break;
      }
    }
    if (notesTarget == null) return '';

    var normalizedPath = notesTarget.replaceAll('\\', '/');
    while (normalizedPath.startsWith('../')) {
      normalizedPath = normalizedPath.substring(3);
    }
    if (!normalizedPath.startsWith('ppt/')) {
      normalizedPath = 'ppt/$normalizedPath';
    }

    final notesFile = files[normalizedPath];
    if (notesFile == null) return '';

    final notesDoc =
        XmlDocument.parse(utf8.decode(notesFile.content as List<int>));
    final lines = <String>[];
    for (final sp in _findNonFallbackElements(notesDoc.rootElement, 'sp')) {
      final nvPr = sp.findAllElements('ph', namespaceUri: '*').firstOrNull;
      final phType = nvPr?.getAttribute('type');
      // Skip slide number placeholder in notes
      if (phType == 'sldNum') continue;
      final txBody = sp.getElement('txBody', namespaceUri: '*');
      if (txBody == null) continue;
      for (final pEl in txBody.findElements('p', namespaceUri: '*')) {
        final text = _findNonFallbackElements(pEl, 't')
            .map((t) => t.innerText)
            .join();
        if (text.trim().isNotEmpty) {
          lines.add(text);
        }
      }
    }
    return lines.join('\n');
  }

  Iterable<XmlElement> _findNonFallbackElements(
    XmlElement root,
    String targetLocalName,
  ) sync* {
    for (final child in root.childElements) {
      final local = child.name.local;
      if (local == 'Fallback') continue;
      if (local == targetLocalName) {
        yield child;
      }
      yield* _findNonFallbackElements(child, targetLocalName);
    }
  }

  List<String> _extractSlideSmartArt(
    Map<String, ArchiveFile> files,
    String slidePath,
  ) {
    final slideName = slidePath.split('/').last;
    final relPath = 'ppt/slides/_rels/$slideName.rels';
    final relFile = files[relPath];
    if (relFile == null) return const <String>[];

    final relDoc = XmlDocument.parse(utf8.decode(relFile.content as List<int>));
    final out = <String>[];
    for (final rel in relDoc.findAllElements('Relationship')) {
      final type = rel.getAttribute('Type') ?? '';
      final target = rel.getAttribute('Target') ?? '';
      if (!type.contains('diagramData') && !target.contains('diagrams/data')) {
        continue;
      }
      var normalizedPath = target.replaceAll('\\', '/');
      while (normalizedPath.startsWith('../')) {
        normalizedPath = normalizedPath.substring(3);
      }
      if (!normalizedPath.startsWith('ppt/')) {
        normalizedPath = 'ppt/$normalizedPath';
      }
      final dataFile = files[normalizedPath];
      if (dataFile == null) continue;
      try {
        final dataDoc =
            XmlDocument.parse(utf8.decode(dataFile.content as List<int>));
        for (final pt in dataDoc.findAllElements('pt', namespaceUri: '*')) {
          final pointText = _findNonFallbackElements(pt, 't')
              .map((t) => t.innerText)
              .join()
              .trim();
          if (pointText.isNotEmpty && !out.contains(pointText)) {
            out.add(pointText);
          }
        }
      } catch (_) {
        // Ignore malformed diagram XML; other slide content remains intact.
      }
    }
    return out;
  }
}
