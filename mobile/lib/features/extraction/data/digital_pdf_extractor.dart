import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../../core/errors/app_exceptions.dart';
import '../../knowledge_base/domain/document_models.dart';
import 'extraction_quality_evaluator.dart';
import 'text_normalizer.dart';

/// Pure-Dart ISO-32000 native-text Digital PDF extractor (Option A upgraded).
///
/// Supports:
/// - Uncompressed and `/FlateDecode` streams via `dart:io` `ZLibDecoder`
///   including PNG/TIFF `/DecodeParms /Predictor` unfiltering.
/// - PDF 1.5+ compressed Object Streams (`/Type /ObjStm`).
/// - Balanced nested dictionary parsing (`<<...>>`), inherited `/Pages`
///   `/Resources`, indirect `/Resources` & `/Font` dictionaries, CIDFonts
///   (`/DescendantFonts`), and `/Subtype /Form` XObjects.
/// - `/ToUnicode` CMaps (`beginbfchar` & `beginbfrange` both scalar and `[...]`
///   array targets, multi-codepoint ligatures, UTF-16BE), plus `WinAnsiEncoding`.
/// - CTM (`q`/`Q`/`cm`) + text positioning (`Tm`, `Td`, `TD`, `TL`, `T*`) for
///   true top-to-bottom spatial line grouping across bottom-up and top-down PDFs.
/// - Safe skipping of inline property dicts (`/Span<</ActualText ...>> BDC`)
///   and visual-to-logical Arabic BiDi reconstruction (`/ReversedChars` & Word
///   LTR-glyph Arabic runs).
/// - Strict per-unit quarantine integration via [ExtractionQualityEvaluator].
class DigitalPdfExtractor {
  const DigitalPdfExtractor({
    ExtractionQualityEvaluator qualityEvaluator =
        const ExtractionQualityEvaluator(),
  }) : _qualityEvaluator = qualityEvaluator;

  final ExtractionQualityEvaluator _qualityEvaluator;

  UnifiedExtractionResult extract(String filePath) {
    final bytes = File(filePath).readAsBytesSync();
    if (bytes.length < 8) {
      throw const ExtractionException('PDF file is truncated or empty.');
    }

    final latin1Text = latin1.decode(bytes, allowInvalid: true);
    if (!latin1Text.contains('%PDF-')) {
      throw const ExtractionException(
        'Invalid PDF header: missing %PDF- marker.',
      );
    }

    if (RegExp(r'/Encrypt\s+(\d+\s+\d+\s+R|<<)').hasMatch(latin1Text)) {
      const code = 'WARN_UNIT_ENCRYPTED_OR_CORRUPT';
      return const UnifiedExtractionResult(
        extractionStatus: 'failed',
        totalUnits: 1,
        extractedUnits: 0,
        sections: [],
        chunks: [],
        unitReports: [
          UnitReportRecord(
            unitIndex: 1,
            unitType: 'pdf_page',
            sourceLocator: {'page': 1},
            status: ExtractionUnitStatus.unsupportedOrFailed,
            warningCode: code,
            errorDetail: 'PDF is encrypted or password-protected.',
            isRecoverable: true,
          ),
        ],
        warnings: ['$code: PDF is encrypted or password-protected.'],
      );
    }

    final objects = _parseObjects(bytes, latin1Text);
    if (objects.isEmpty) {
      throw const ExtractionException(
        'Damaged or unreadable PDF: no valid indirect objects found.',
      );
    }

    final pageObjIds = _resolveOrderedPageObjectIds(objects);
    if (pageObjIds.isEmpty) {
      throw const ExtractionException(
        'Damaged or truncated PDF: no page objects found.',
      );
    }

    final globalToUnicode = _extractToUnicodeMaps(objects);
    final chunks = <ExtractedChunkRecord>[];
    final reports = <UnitReportRecord>[];
    final warnings = <String>[];

    for (var i = 0; i < pageObjIds.length; i++) {
      final pageNum = i + 1;
      final pageObj = objects[pageObjIds[i]];
      if (pageObj == null) {
        const code = 'WARN_UNIT_ENCRYPTED_OR_CORRUPT';
        warnings.add('$code at page $pageNum: missing page object');
        reports.add(
          UnitReportRecord(
            unitIndex: pageNum,
            unitType: 'pdf_page',
            sourceLocator: {'page': pageNum},
            status: ExtractionUnitStatus.unsupportedOrFailed,
            warningCode: code,
            errorDetail: 'Page object ${pageObjIds[i]} missing in PDF.',
            isRecoverable: false,
          ),
        );
        continue;
      }

      final pageResourceDicts = _collectPageResourceDicts(pageObj, objects);
      final pageFonts = _resolvePageFontCmaps(
        pageResourceDicts,
        objects,
        globalToUnicode,
      );
      final declaredFontNames = _collectPageFontNames(pageResourceDicts, objects);
      final formXObjects = _resolvePageFormXObjects(pageResourceDicts, objects);
      final hasImageXObject = _pageHasImageXObject(pageResourceDicts, objects);
      final contentStreamIds = _resolvePageContentStreams(pageObj);

      final combinedStreamBuffer = StringBuffer();
      var streamError = false;
      for (final streamId in contentStreamIds) {
        final streamObj = objects[streamId];
        if (streamObj == null || streamObj.streamBytes == null) {
          streamError = true;
          continue;
        }
        try {
          final decodedStream = _decodeStreamText(streamObj, objects);
          if (decodedStream.isNotEmpty) {
            if (combinedStreamBuffer.isNotEmpty) {
              combinedStreamBuffer.write('\n');
            }
            combinedStreamBuffer.write(decodedStream);
          }
        } catch (_) {
          streamError = true;
        }
      }

      final rawText = combinedStreamBuffer.isNotEmpty
          ? _extractTextFromContentStream(
              combinedStreamBuffer.toString(),
              pageFonts,
              declaredFontNames,
              globalToUnicode,
              formXObjects,
              objects,
            )
              .replaceAll(_atomStart, '')
              .replaceAll(_atomEnd, '')
              .trim()
          : '';
      final locator = <String, Object?>{'page': pageNum};

      if (streamError && rawText.isEmpty) {
        const code = 'WARN_UNIT_ENCRYPTED_OR_CORRUPT';
        warnings.add('$code at page $pageNum: corrupted content stream');
        reports.add(
          UnitReportRecord(
            unitIndex: pageNum,
            unitType: 'pdf_page',
            sourceLocator: locator,
            status: ExtractionUnitStatus.unsupportedOrFailed,
            warningCode: code,
            errorDetail: 'Corrupted or undecodable stream on page $pageNum.',
            isRecoverable: false,
          ),
        );
        continue;
      }

      if (rawText.isEmpty) {
        if (hasImageXObject) {
          const code = 'WARN_SCANNED_PAGE_NEEDS_OCR';
          warnings.add('$code at page $pageNum (scanned/image-only page)');
          reports.add(
            UnitReportRecord(
              unitIndex: pageNum,
              unitType: 'pdf_page',
              sourceLocator: locator,
              status: ExtractionUnitStatus.needsOcr,
              warningCode: code,
              errorDetail:
                  'Page $pageNum contains raster image(s) with no native text layer.',
              isRecoverable: true,
            ),
          );
        } else {
          reports.add(
            UnitReportRecord(
              unitIndex: pageNum,
              unitType: 'pdf_page',
              sourceLocator: locator,
              status: ExtractionUnitStatus.intentionallyEmpty,
            ),
          );
        }
        continue;
      }

      final eval = _qualityEvaluator.evaluate(rawText);
      if (eval.isQuarantined) {
        const code = 'WARN_ARABIC_FONT_GARBLE';
        warnings.add(
          '$code at page $pageNum: corrupted font/ToUnicode encoding [${eval.warningCodes.join(",")}]',
        );
        reports.add(
          UnitReportRecord(
            unitIndex: pageNum,
            unitType: 'pdf_page',
            sourceLocator: locator,
            status: ExtractionUnitStatus.needsOcr,
            warningCode: code,
            errorDetail:
                'Page $pageNum text layer has corrupted font encoding/CMap and requires OCR.',
            isRecoverable: true,
          ),
        );
        continue;
      }

      final normalized = ExtractionTextHelper.normalizeWhitespace(rawText);
      chunks.add(
        ExtractedChunkRecord(
          chunkIndex: chunks.length,
          contentType: 'text',
          rawText: rawText,
          normalizedText: normalized,
          tokenCountEst: ExtractionTextHelper.estimateTokenCount(normalized),
          sourceLocator: locator,
          needsVisualAi: hasImageXObject,
        ),
      );
      reports.add(
        UnitReportRecord(
          unitIndex: pageNum,
          unitType: 'pdf_page',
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

  Map<int, _PdfObject> _parseObjects(Uint8List bytes, String latin1Text) {
    final map = <int, _PdfObject>{};
    final scalarInts = <int, int>{};
    final objHeaderRegex = RegExp(r'(?:^|[\r\n\s])(\d+)\s+(\d+)\s+obj\b');
    final matches = objHeaderRegex.allMatches(latin1Text).toList();

    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      final objId = int.tryParse(m.group(1)!);
      if (objId == null) continue;
      final bodyStart = m.end;
      final endObjIdx = latin1Text.indexOf('endobj', bodyStart);
      if (endObjIdx == -1) continue;

      final bodyText = latin1Text.substring(bodyStart, endObjIdx);
      final trimmed = bodyText.trim();
      final scalarVal = int.tryParse(trimmed);
      if (scalarVal != null) {
        scalarInts[objId] = scalarVal;
      }

      // Only recognize `stream` occurring after the root dictionary closes,
      // never inside dictionary key names or string literals.
      final dictEnd = _findRootDictEnd(bodyText);
      final streamIdx = _findStreamKeyword(bodyText, dictEnd >= 0 ? dictEnd : 0);
      if (streamIdx != -1) {
        final dictPart = bodyText.substring(0, streamIdx);
        var dataStart = bodyStart + streamIdx + 'stream'.length;
        if (dataStart < bytes.length && bytes[dataStart] == 0x0D) dataStart++;
        if (dataStart < bytes.length && bytes[dataStart] == 0x0A) dataStart++;
        final endStreamIdx = latin1Text.lastIndexOf('endstream', endObjIdx);
        if (endStreamIdx != -1 && endStreamIdx >= dataStart) {
          var dataEnd = endStreamIdx;
          if (dataEnd > dataStart && bytes[dataEnd - 1] == 0x0A) dataEnd--;
          if (dataEnd > dataStart && bytes[dataEnd - 1] == 0x0D) dataEnd--;
          // Preserve alternative exact slice end (without stripping 0x0A) when
          // binary Flate payload itself terminates in 0x0A before endstream.
          final rawEnd = endStreamIdx;
          map[objId] = _PdfObject(
            id: objId,
            dictText: dictPart,
            streamBytes: Uint8List.sublistView(bytes, dataStart, dataEnd),
            untrimmedStreamBytes: Uint8List.sublistView(bytes, dataStart, rawEnd),
          );
          continue;
        }
      }
      map[objId] = _PdfObject(id: objId, dictText: bodyText);
    }

    // Refine stream slices using explicit /Length (direct or indirect integer)
    final updated = <int, _PdfObject>{};
    for (final entry in map.entries) {
      final obj = entry.value;
      if (obj.streamBytes == null || obj.untrimmedStreamBytes == null) {
        continue;
      }
      int? declaredLen;
      final directLen = RegExp(r'/Length\s+(\d+)\b').firstMatch(obj.dictText);
      if (directLen != null) {
        declaredLen = int.tryParse(directLen.group(1)!);
      } else {
        final refLen =
            RegExp(r'/Length\s+(\d+)\s+\d+\s+R\b').firstMatch(obj.dictText);
        if (refLen != null) {
          final refId = int.tryParse(refLen.group(1)!);
          if (refId != null) declaredLen = scalarInts[refId];
        }
      }
      if (declaredLen != null &&
          declaredLen >= 0 &&
          declaredLen <= obj.untrimmedStreamBytes!.length) {
        updated[entry.key] = _PdfObject(
          id: obj.id,
          dictText: obj.dictText,
          streamBytes: Uint8List.sublistView(
            obj.untrimmedStreamBytes!,
            0,
            declaredLen,
          ),
          untrimmedStreamBytes: obj.untrimmedStreamBytes,
        );
      }
    }
    map.addAll(updated);

    // Expand PDF 1.5+ compressed Object Streams (/Type /ObjStm) so fonts,
    // encodings, /Resources, and /Pages dicts inside ObjStm are resolved cleanly.
    final objStmIds = map.values
        .where((o) =>
            o.streamBytes != null &&
            RegExp(r'/Type\s*/ObjStm\b').hasMatch(o.dictText))
        .map((o) => o.id)
        .toList();
    for (final stmId in objStmIds) {
      final stmObj = map[stmId];
      if (stmObj == null) continue;
      _unpackObjStm(stmObj, map);
    }

    return map;
  }

  void _unpackObjStm(_PdfObject stmObj, Map<int, _PdfObject> objects) {
    final nMatch = RegExp(r'/N\s+(\d+)').firstMatch(stmObj.dictText);
    final firstMatch = RegExp(r'/First\s+(\d+)').firstMatch(stmObj.dictText);
    if (nMatch == null || firstMatch == null) return;
    final n = int.tryParse(nMatch.group(1)!) ?? 0;
    final first = int.tryParse(firstMatch.group(1)!) ?? 0;
    if (n <= 0 || first <= 0) return;

    try {
      final decoded = _decodeStreamBytes(stmObj, objects);
      if (first > decoded.length) return;
      final header = latin1.decode(decoded.sublist(0, first), allowInvalid: true);
      final nums = RegExp(r'\d+')
          .allMatches(header)
          .map((m) => int.parse(m.group(0)!))
          .toList();
      final count = (nums.length ~/ 2) < n ? (nums.length ~/ 2) : n;
      final pairs = <(int, int)>[];
      for (var i = 0; i < count; i++) {
        pairs.add((nums[i * 2], nums[i * 2 + 1]));
      }
      for (var i = 0; i < pairs.length; i++) {
        final objId = pairs[i].$1;
        final start = first + pairs[i].$2;
        final end = i + 1 < pairs.length ? first + pairs[i + 1].$2 : decoded.length;
        if (start < 0 || start >= decoded.length || end <= start || end > decoded.length) {
          continue;
        }
        final body = latin1.decode(decoded.sublist(start, end), allowInvalid: true);
        objects.putIfAbsent(objId, () => _PdfObject(id: objId, dictText: body));
      }
    } catch (_) {
      // Malformed /ObjStm cannot crash extraction; existing objects remain intact.
    }
  }

  int _findRootDictEnd(String s) {
    final open = s.indexOf('<<');
    if (open == -1) return -1;
    var depth = 0;
    var inLiteral = false;
    var i = open;
    while (i < s.length - 1) {
      final ch = s[i];
      if (ch == '\\' && inLiteral) {
        i += 2;
        continue;
      }
      if (ch == '(') inLiteral = true;
      if (ch == ')' && inLiteral) inLiteral = false;
      if (!inLiteral) {
        if (s[i] == '<' && s[i + 1] == '<') {
          depth++;
          i += 2;
          continue;
        }
        if (s[i] == '>' && s[i + 1] == '>') {
          depth--;
          i += 2;
          if (depth == 0) return i;
          continue;
        }
      }
      i++;
    }
    return -1;
  }

  int _findStreamKeyword(String s, int fromIdx) {
    final idx = s.indexOf('stream', fromIdx);
    if (idx == -1) return -1;
    if (idx + 6 < s.length) {
      final next = s.codeUnitAt(idx + 6);
      if (next != 0x0A && next != 0x0D && next != 0x20 && next != 0x09) {
        return -1;
      }
    }
    return idx;
  }

  /// Extracts balanced `<< ... >>` block immediately following [keyRegex],
  /// supporting arbitrary nested dictionaries inside `/Font`, `/XObject`, etc.
  String? _extractBalancedDict(String text, RegExp keyRegex) {
    final m = keyRegex.firstMatch(text);
    if (m == null) return null;
    final start = text.indexOf('<<', m.end);
    if (start == -1) return null;
    var depth = 0;
    var inLiteral = false;
    var i = start;
    while (i < text.length - 1) {
      final ch = text[i];
      if (ch == '\\' && inLiteral) {
        i += 2;
        continue;
      }
      if (ch == '(') inLiteral = true;
      if (ch == ')' && inLiteral) inLiteral = false;
      if (!inLiteral) {
        if (text[i] == '<' && text[i + 1] == '<') {
          depth++;
          i += 2;
          continue;
        }
        if (text[i] == '>' && text[i + 1] == '>') {
          depth--;
          i += 2;
          if (depth == 0) {
            return text.substring(start + 2, i - 2);
          }
          continue;
        }
      }
      i++;
    }
    return null;
  }

  List<int> _resolveOrderedPageObjectIds(Map<int, _PdfObject> objects) {
    _PdfObject? rootPages;
    for (final obj in objects.values) {
      if (RegExp(r'/Type\s*/Pages\b').hasMatch(obj.dictText) &&
          !RegExp(r'/Parent\s+\d+\s+\d+\s+R').hasMatch(obj.dictText)) {
        rootPages = obj;
        break;
      }
    }

    final ordered = <int>[];
    if (rootPages != null) {
      final visited = <int>{};
      void walk(int nodeId) {
        if (!visited.add(nodeId)) return;
        final node = objects[nodeId];
        if (node == null) return;
        if (RegExp(r'/Type\s*/Pages\b').hasMatch(node.dictText)) {
          final kidsMatch =
              RegExp(r'/Kids\s*\[([^\]]*)\]').firstMatch(node.dictText);
          if (kidsMatch != null) {
            for (final ref
                in RegExp(r'(\d+)\s+\d+\s+R').allMatches(kidsMatch.group(1)!)) {
              walk(int.parse(ref.group(1)!));
            }
          }
        } else if (RegExp(r'/Type\s*/Page\b').hasMatch(node.dictText)) {
          ordered.add(nodeId);
        }
      }

      walk(rootPages.id);
    }

    if (ordered.isNotEmpty) return ordered;

    final fallback = objects.values
        .where((o) =>
            RegExp(r'/Type\s*/Page\b').hasMatch(o.dictText) &&
            !RegExp(r'/Type\s*/Pages\b').hasMatch(o.dictText))
        .map((o) => o.id)
        .toList()
      ..sort();
    return fallback;
  }

  /// Collects page and ancestor `/Pages` `/Resources` strings in order from
  /// highest precedence (leaf page) up to root `/Pages` for PDF resource inheritance.
  List<String> _collectPageResourceDicts(
    _PdfObject pageObj,
    Map<int, _PdfObject> objects,
  ) {
    final out = <String>[];
    final visited = <int>{};
    _PdfObject? cur = pageObj;
    while (cur != null && visited.add(cur.id)) {
      final inlineRes = _extractBalancedDict(
        cur.dictText,
        RegExp(r'/Resources\b'),
      );
      if (inlineRes != null) {
        out.add(inlineRes);
      } else {
        final ref = RegExp(r'/Resources\s+(\d+)\s+\d+\s+R')
            .firstMatch(cur.dictText);
        if (ref != null) {
          final resObj = objects[int.parse(ref.group(1)!)];
          if (resObj != null) out.add(resObj.dictText);
        } else {
          out.add(cur.dictText);
        }
      }
      final parentMatch =
          RegExp(r'/Parent\s+(\d+)\s+\d+\s+R').firstMatch(cur.dictText);
      if (parentMatch == null) break;
      cur = objects[int.parse(parentMatch.group(1)!)];
    }
    return out;
  }

  List<int> _resolvePageContentStreams(_PdfObject pageObj) {
    final ids = <int>[];
    final arrayMatch =
        RegExp(r'/Contents\s*\[([^\]]*)\]').firstMatch(pageObj.dictText);
    if (arrayMatch != null) {
      for (final m
          in RegExp(r'(\d+)\s+\d+\s+R').allMatches(arrayMatch.group(1)!)) {
        ids.add(int.parse(m.group(1)!));
      }
      return ids;
    }
    final singleMatch =
        RegExp(r'/Contents\s+(\d+)\s+\d+\s+R').firstMatch(pageObj.dictText);
    if (singleMatch != null) {
      ids.add(int.parse(singleMatch.group(1)!));
    }
    return ids;
  }

  bool _pageHasImageXObject(
    List<String> resourceDicts,
    Map<int, _PdfObject> objects,
  ) {
    for (final resText in resourceDicts) {
      final xObjDict =
          _extractBalancedDict(resText, RegExp(r'/XObject\b')) ?? '';
      var body = xObjDict;
      if (body.isEmpty) {
        final ref = RegExp(r'/XObject\s+(\d+)\s+\d+\s+R').firstMatch(resText);
        if (ref != null) {
          body = objects[int.parse(ref.group(1)!)]?.dictText ?? '';
        }
      }
      for (final m in RegExp(r'(\d+)\s+\d+\s+R').allMatches(body)) {
        final xObj = objects[int.parse(m.group(1)!)];
        if (xObj != null &&
            RegExp(r'/Subtype\s*/Image\b').hasMatch(xObj.dictText)) {
          return true;
        }
      }
    }
    return false;
  }

  Map<String, int> _resolvePageFormXObjects(
    List<String> resourceDicts,
    Map<int, _PdfObject> objects,
  ) {
    final forms = <String, int>{};
    for (final resText in resourceDicts) {
      var body = _extractBalancedDict(resText, RegExp(r'/XObject\b')) ?? '';
      if (body.isEmpty) {
        final ref = RegExp(r'/XObject\s+(\d+)\s+\d+\s+R').firstMatch(resText);
        if (ref != null) {
          body = objects[int.parse(ref.group(1)!)]?.dictText ?? '';
        }
      }
      for (final m
          in RegExp(r'/([A-Za-z0-9_.+-]+)\s+(\d+)\s+\d+\s+R').allMatches(body)) {
        final name = m.group(1)!;
        final objId = int.parse(m.group(2)!);
        final xObj = objects[objId];
        if (xObj != null &&
            RegExp(r'/Subtype\s*/Form\b').hasMatch(xObj.dictText)) {
          forms.putIfAbsent(name, () => objId);
        }
      }
    }
    return forms;
  }

  Map<int, _ParsedCMap> _extractToUnicodeMaps(
    Map<int, _PdfObject> objects,
  ) {
    final maps = <int, _ParsedCMap>{};
    for (final obj in objects.values) {
      final toUniRef =
          RegExp(r'/ToUnicode\s+(\d+)\s+\d+\s+R').firstMatch(obj.dictText);
      if (toUniRef == null) continue;
      final cmapObj = objects[int.parse(toUniRef.group(1)!)];
      if (cmapObj == null || cmapObj.streamBytes == null) continue;
      try {
        final cmapText = _decodeStreamText(cmapObj, objects);
        final parsed = _parseCMap(cmapText);
        if (parsed.table.isNotEmpty) {
          maps[obj.id] = parsed;
        }
      } catch (_) {
        // Broken CMap skipped; quality evaluator catches residual garble.
      }
    }
    return maps;
  }

  Set<String> _collectPageFontNames(
    List<String> resourceDicts,
    Map<int, _PdfObject> objects,
  ) {
    final names = <String>{};
    for (final resText in resourceDicts) {
      var fontBody = _extractBalancedDict(resText, RegExp(r'/Font\b')) ?? '';
      if (fontBody.isEmpty) {
        final ref = RegExp(r'/Font\s+(\d+)\s+\d+\s+R').firstMatch(resText);
        if (ref != null) {
          fontBody = objects[int.parse(ref.group(1)!)]?.dictText ?? '';
        }
      }
      for (final m in RegExp(r'/([A-Za-z0-9_.+-]+)\s+\d+\s+\d+\s+R')
          .allMatches(fontBody)) {
        names.add(m.group(1)!);
      }
    }
    return names;
  }

  Map<String, _ParsedCMap> _resolvePageFontCmaps(
    List<String> resourceDicts,
    Map<int, _PdfObject> objects,
    Map<int, _ParsedCMap> fontCmaps,
  ) {
    final result = <String, _ParsedCMap>{};
    for (final resText in resourceDicts) {
      var fontBody = _extractBalancedDict(resText, RegExp(r'/Font\b')) ?? '';
      if (fontBody.isEmpty) {
        final ref = RegExp(r'/Font\s+(\d+)\s+\d+\s+R').firstMatch(resText);
        if (ref != null) {
          fontBody = objects[int.parse(ref.group(1)!)]?.dictText ?? '';
        }
      }
      if (fontBody.isEmpty) continue;
      for (final m in RegExp(r'/([A-Za-z0-9_.+-]+)\s+(\d+)\s+\d+\s+R')
          .allMatches(fontBody)) {
        final fontName = m.group(1)!;
        if (result.containsKey(fontName)) continue;
        final fontObjId = int.parse(m.group(2)!);
        var cmap = fontCmaps[fontObjId];
        // Check CIDFont descendants if outer Type0 lacks direct match
        if (cmap == null) {
          final fontObj = objects[fontObjId];
          if (fontObj != null) {
            final descMatch = RegExp(r'/DescendantFonts\s*\[?\s*(\d+)\s+\d+\s+R')
                .firstMatch(fontObj.dictText);
            if (descMatch != null) {
              cmap = fontCmaps[int.parse(descMatch.group(1)!)];
            }
          }
        }
        if (cmap != null) {
          result[fontName] = cmap;
        }
      }
    }
    return result;
  }

  _ParsedCMap _parseCMap(String cmapText) {
    final table = <int, String>{};
    var codeHexWidth = 2;
    final csMatch = RegExp(
      r'begincodespacerange[\s\S]*?<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>',
    ).firstMatch(cmapText);
    if (csMatch != null && csMatch.group(1)!.length >= 4) {
      codeHexWidth = 4;
    }

    // 1. beginbfchar: <src> <dstUtf16BeHex>
    for (final section
        in RegExp(r'beginbfchar([\s\S]*?)endbfchar').allMatches(cmapText)) {
      for (final pair in RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>')
          .allMatches(section.group(1)!)) {
        if (pair.group(1)!.length >= 4) codeHexWidth = 4;
        final src = int.parse(pair.group(1)!, radix: 16);
        table[src] = _decodeUtf16BeHex(pair.group(2)!);
      }
    }

    // 2. beginbfrange: BOTH scalar `<start> <end> <dst>` AND array `<start> <end> [<d1> <d2> ...]`
    //    (used by Microsoft Word 16+ Arabic Identity-H CMaps!).
    for (final section
        in RegExp(r'beginbfrange([\s\S]*?)endbfrange').allMatches(cmapText)) {
      final entryRegex = RegExp(
        r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*(\[[^\]]*\]|<[0-9A-Fa-f]+>)',
      );
      for (final entry in entryRegex.allMatches(section.group(1)!)) {
        if (entry.group(1)!.length >= 4) codeHexWidth = 4;
        final start = int.parse(entry.group(1)!, radix: 16);
        final end = int.parse(entry.group(2)!, radix: 16);
        final rhs = entry.group(3)!.trim();
        if (rhs.startsWith('[')) {
          final arr = RegExp(r'<([0-9A-Fa-f]+)>').allMatches(rhs).toList();
          for (var idx = 0; idx < arr.length && (start + idx) <= end; idx++) {
            table[start + idx] = _decodeUtf16BeHex(arr[idx].group(1)!);
          }
        } else {
          final dstHex = rhs.substring(1, rhs.length - 1);
          var dst = int.parse(dstHex, radix: 16);
          for (var code = start; code <= end && (code - start) < 4096; code++) {
            table[code] = String.fromCharCode(dst++);
          }
        }
      }
    }
    return _ParsedCMap(table: table, codeHexWidth: codeHexWidth);
  }

  String _decodeUtf16BeHex(String hex) {
    final clean = hex.length.isOdd ? '0$hex' : hex;
    final padded = clean.length % 4 == 2 ? '00$clean' : clean;
    final codeUnits = <int>[];
    for (var i = 0; i < padded.length; i += 4) {
      codeUnits.add(int.parse(padded.substring(i, i + 4), radix: 16));
    }
    return String.fromCharCodes(codeUnits);
  }

  Uint8List _decodeStreamBytes(_PdfObject obj, Map<int, _PdfObject> objects) {
    final primary = obj.streamBytes!;
    final isFlate = RegExp(r'/FlateDecode\b').hasMatch(obj.dictText);
    Uint8List decoded;
    if (isFlate) {
      try {
        decoded = Uint8List.fromList(ZLibDecoder().convert(primary));
      } catch (_) {
        // Fallback when trailing 0x0A belonged to the ZLib stream itself
        final alt = obj.untrimmedStreamBytes;
        if (alt != null && alt.length > primary.length) {
          decoded = Uint8List.fromList(ZLibDecoder().convert(alt));
        } else {
          rethrow;
        }
      }
    } else {
      decoded = primary;
    }

    // Apply Predictor unfiltering (/DecodeParms << /Predictor P /Columns C >>)
    final predMatch =
        RegExp(r'/Predictor\s+(\d+)').firstMatch(obj.dictText);
    final predictor = predMatch != null ? int.tryParse(predMatch.group(1)!) ?? 1 : 1;
    if (predictor >= 10) {
      final colMatch = RegExp(r'/Columns\s+(\d+)').firstMatch(obj.dictText);
      final columns = colMatch != null ? int.tryParse(colMatch.group(1)!) ?? 1 : 1;
      decoded = _unfilterPngPredictor(decoded, columns);
    }
    return decoded;
  }

  Uint8List _unfilterPngPredictor(Uint8List data, int columns) {
    final rowStride = columns + 1;
    if (columns <= 0 || data.length < rowStride) return data;
    final rows = data.length ~/ rowStride;
    final out = BytesBuilder(copy: false);
    var prevRow = Uint8List(columns);
    for (var r = 0; r < rows; r++) {
      final offset = r * rowStride;
      final filterType = data[offset];
      final curRow = Uint8List(columns);
      for (var c = 0; c < columns; c++) {
        final raw = data[offset + 1 + c];
        final left = c > 0 ? curRow[c - 1] : 0;
        final up = prevRow[c];
        final upLeft = c > 0 ? prevRow[c - 1] : 0;
        final val = switch (filterType) {
          0 => raw,
          1 => (raw + left) & 0xFF,
          2 => (raw + up) & 0xFF,
          3 => (raw + ((left + up) >> 1)) & 0xFF,
          4 => (raw + _paethPredictor(left, up, upLeft)) & 0xFF,
          _ => raw,
        };
        curRow[c] = val;
      }
      out.add(curRow);
      prevRow = curRow;
    }
    return out.toBytes();
  }

  int _paethPredictor(int a, int b, int c) {
    final p = a + b - c;
    final pa = (p - a).abs();
    final pb = (p - b).abs();
    final pc = (p - c).abs();
    if (pa <= pb && pa <= pc) return a;
    if (pb <= pc) return b;
    return c;
  }

  String _decodeStreamText(_PdfObject obj, Map<int, _PdfObject> objects) {
    return latin1.decode(_decodeStreamBytes(obj, objects), allowInvalid: true);
  }

  String _extractTextFromContentStream(
    String stream,
    Map<String, _ParsedCMap> pageFonts,
    Set<String> declaredFontNames,
    Map<int, _ParsedCMap> globalCmaps,
    Map<String, int> formXObjects,
    Map<int, _PdfObject> objects, {
    int depth = 0,
  }) {
    if (depth > 3) return '';
    final fallbackCmap = (declaredFontNames.isEmpty && globalCmaps.values.isNotEmpty)
        ? globalCmaps.values.first
        : null;
    final runs = <_PdfTextRun>[];

    // Graphics CTM stack: [a, b, c, d, e, f]
    final ctmStack = <List<double>>[];
    var ctm = <double>[1, 0, 0, 1, 0, 0];
    var tm = <double>[1, 0, 0, 1, 0, 0];
    var tlm = <double>[1, 0, 0, 1, 0, 0];
    var leading = 14.0;
    var activeFontSize = 12.0;
    _ParsedCMap? activeCmap = fallbackCmap;
    var inTextObject = false;
    var reversedCharsDepth = 0;
    var syntheticY = 10000.0;
    var currentLineHasCoords = false;
    var movedSinceLastRun = true;

    final pendingNums = <double>[];
    String? pendingName;

    void emitRun(String text, {bool forceNewLine = false}) {
      if (text.isEmpty) return;
      final matrix = _mulMatrix(tm, ctm);
      final scaleX = math.sqrt(matrix[0] * matrix[0] + matrix[1] * matrix[1]);
      final effSize = (activeFontSize * (scaleX > 0.01 ? scaleX : 1.0)).clamp(4.0, 120.0);
      final x = matrix[4];
      final y = currentLineHasCoords ? matrix[5] : syntheticY;

      // Concatenate consecutive Tj/TJ calls in the same BT with no Td/Tm
      // between them (e.g. Chromium per-glyph /Span<</ActualText>> runs)
      // so glyphs inside one word never get broken apart by synthetic spaces.
      if (!movedSinceLastRun &&
          !forceNewLine &&
          runs.isNotEmpty &&
          runs.last.inReversedChars == (reversedCharsDepth > 0) &&
          (runs.last.y - y).abs() <= 2.5) {
        final prev = runs.removeLast();
        runs.add(
          _PdfTextRun(
            text: '${prev.text}$text',
            x: prev.x,
            y: prev.y,
            fontSize: prev.fontSize,
            inReversedChars: prev.inReversedChars,
            sequenceOrder: prev.sequenceOrder,
          ),
        );
      } else {
        runs.add(
          _PdfTextRun(
            text: text,
            x: x,
            y: y,
            fontSize: effSize,
            inReversedChars: reversedCharsDepth > 0,
            sequenceOrder: runs.length,
          ),
        );
      }
      movedSinceLastRun = forceNewLine;
      if (forceNewLine && !currentLineHasCoords) {
        syntheticY -= leading > 0 ? leading : 14.0;
      }
      tm[4] += text.length * (activeFontSize * 0.45);
    }

    var i = 0;
    while (i < stream.length) {
      final ch = stream[i];

      // Skip comments
      if (ch == '%') {
        final nl = stream.indexOf('\n', i);
        i = nl == -1 ? stream.length : nl + 1;
        continue;
      }

      // Skip whitespace
      if (ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n') {
        i++;
        continue;
      }

      // Skip nested dictionary `<< ... >>` (e.g., `/Span<</ActualText <FEFF...>>> BDC`)
      if (ch == '<' && i + 1 < stream.length && stream[i + 1] == '<') {
        i = _skipBalancedDict(stream, i);
        continue;
      }

      // Pdf literal string `(...)`
      if (ch == '(') {
        final (decoded, nextIdx) = _readPdfLiteralString(stream, i);
        i = nextIdx;
        if (inTextObject) {
          emitRun(_applyCmapOrRaw(decoded, activeCmap));
        }
        continue;
      }

      // Hex string `<...>` (never `<<`)
      if (ch == '<') {
        final close = stream.indexOf('>', i + 1);
        if (close != -1) {
          final hex =
              stream.substring(i + 1, close).replaceAll(RegExp(r'\s+'), '');
          if (inTextObject && RegExp(r'^[0-9A-Fa-f]*$').hasMatch(hex)) {
            emitRun(_decodeHexString(hex, activeCmap));
          }
          i = close + 1;
          continue;
        }
      }

      // Array `[...] TJ`
      if (ch == '[') {
        final close = _findMatchingBracket(stream, i);
        if (close != -1) {
          final inner = stream.substring(i + 1, close);
          if (inTextObject) {
            emitRun(_extractTjArray(inner, activeCmap));
          }
          i = close + 1;
          continue;
        }
      }

      // Name `/Foo`
      if (ch == '/') {
        final nameMatch =
            RegExp(r'^/([A-Za-z0-9_.+-]+)').firstMatch(stream.substring(i));
        if (nameMatch != null) {
          pendingName = nameMatch.group(1)!;
          i += nameMatch.end;
          continue;
        }
      }

      // Number
      final numMatch =
          RegExp(r'^[+-]?(?:\d+\.?\d*|\.\d+)(?![A-Za-z_])').firstMatch(stream.substring(i));
      if (numMatch != null) {
        final val = double.tryParse(numMatch.group(0)!);
        if (val != null) {
          pendingNums.add(val);
          if (pendingNums.length > 8) pendingNums.removeAt(0);
        }
        i += numMatch.end;
        continue;
      }

      // Operator token
      final opMatch = RegExp(r"^[A-Za-z*']+").firstMatch(stream.substring(i));
      if (opMatch != null) {
        final op = opMatch.group(0)!;
        i += op.length;
        switch (op) {
          case 'q':
            ctmStack.add(List<double>.from(ctm));
          case 'Q':
            if (ctmStack.isNotEmpty) ctm = ctmStack.removeLast();
          case 'cm':
            if (pendingNums.length >= 6) {
              final m = pendingNums.sublist(pendingNums.length - 6);
              ctm = _mulMatrix(m, ctm);
            }
          case 'BT':
            inTextObject = true;
            tm = <double>[1, 0, 0, 1, 0, 0];
            tlm = <double>[1, 0, 0, 1, 0, 0];
            currentLineHasCoords = false;
            movedSinceLastRun = true;
          case 'ET':
            inTextObject = false;
            syntheticY -= leading > 0 ? leading : 14.0;
            movedSinceLastRun = true;
          case 'Tf':
            if (pendingName != null) {
              final fontKey = pendingName;
              // Never carry an Arabic CIDFont CMap over to a WinAnsi/standard font
              // declared on the same page without its own /ToUnicode CMap!
              if (declaredFontNames.contains(fontKey)) {
                activeCmap = pageFonts[fontKey];
              } else {
                activeCmap = pageFonts[fontKey] ?? activeCmap;
              }
            }
            if (pendingNums.isNotEmpty && pendingNums.last > 0) {
              activeFontSize = pendingNums.last;
            }
          case 'TL':
            if (pendingNums.isNotEmpty) {
              leading = pendingNums.last;
            }
          case 'Tm':
            if (pendingNums.length >= 6) {
              final m = pendingNums.sublist(pendingNums.length - 6);
              tm = List<double>.from(m);
              tlm = List<double>.from(m);
              currentLineHasCoords = true;
              movedSinceLastRun = true;
            }
          case 'Td':
          case 'TD':
            if (pendingNums.length >= 2) {
              final tx = pendingNums[pendingNums.length - 2];
              final ty = pendingNums[pendingNums.length - 1];
              if (op == 'TD') leading = -ty;
              final prevMatrix = _mulMatrix(tm, ctm);
              tlm = _mulMatrix(<double>[1, 0, 0, 1, tx, ty], tlm);
              tm = List<double>.from(tlm);
              if (tx != 0 || ty != 0) currentLineHasCoords = true;
              final nextMatrix = _mulMatrix(tm, ctm);
              final scaleX = ctm[0].abs() > 0.01 ? ctm[0].abs() : 1.0;
              final effSize = (activeFontSize * scaleX).clamp(4.0, 120.0);
              final dx = (nextMatrix[4] - prevMatrix[4]).abs();
              final dy = (nextMatrix[5] - prevMatrix[5]).abs();
              if (dy > 2.5 || dx > effSize * 0.22) {
                movedSinceLastRun = true;
              }
            }
          case 'T*':
            final step = leading != 0 ? -leading : -14.0;
            tlm = _mulMatrix(<double>[1, 0, 0, 1, 0, step], tlm);
            tm = List<double>.from(tlm);
            syntheticY -= leading.abs() > 0 ? leading.abs() : 14.0;
            movedSinceLastRun = true;
          case "'":
            final step = leading != 0 ? -leading : -14.0;
            tlm = _mulMatrix(<double>[1, 0, 0, 1, 0, step], tlm);
            tm = List<double>.from(tlm);
            movedSinceLastRun = true;
          case 'BMC':
          case 'BDC':
            if (pendingName == 'ReversedChars') {
              reversedCharsDepth++;
            } else if (reversedCharsDepth > 0) {
              reversedCharsDepth++;
            }
          case 'EMC':
            if (reversedCharsDepth > 0) reversedCharsDepth--;
          case 'Do':
            final formId = pendingName != null ? formXObjects[pendingName] : null;
            if (formId != null) {
              final formObj = objects[formId];
              if (formObj != null && formObj.streamBytes != null) {
                try {
                  final formText = _decodeStreamText(formObj, objects);
                  final formRes = _collectPageResourceDicts(formObj, objects);
                  final formFonts = _resolvePageFontCmaps(
                    formRes,
                    objects,
                    globalCmaps,
                  );
                  final subText = _extractTextFromContentStream(
                    formText,
                    {...pageFonts, ...formFonts},
                    {...declaredFontNames, ..._collectPageFontNames(formRes, objects)},
                    globalCmaps,
                    formXObjects,
                    objects,
                    depth: depth + 1,
                  );
                  if (subText.isNotEmpty) {
                    emitRun(subText, forceNewLine: true);
                  }
                } catch (_) {}
              }
            }
          default:
            break;
        }
        pendingNums.clear();
        if (op != 'BMC' && op != 'BDC') pendingName = null;
        continue;
      }

      i++;
    }

    return _assembleBiDiLines(runs);
  }

  int _skipBalancedDict(String s, int start) {
    var depth = 0;
    var inLiteral = false;
    var i = start;
    while (i < s.length - 1) {
      final ch = s[i];
      if (ch == '\\' && inLiteral) {
        i += 2;
        continue;
      }
      if (ch == '(') inLiteral = true;
      if (ch == ')' && inLiteral) inLiteral = false;
      if (!inLiteral) {
        if (s[i] == '<' && s[i + 1] == '<') {
          depth++;
          i += 2;
          continue;
        }
        if (s[i] == '>' && s[i + 1] == '>') {
          depth--;
          i += 2;
          if (depth == 0) return i;
          continue;
        }
      }
      i++;
    }
    return start + 2;
  }

  List<double> _mulMatrix(List<double> m1, List<double> m2) {
    // 3x3 affine row-vector product:
    // [a1 b1 0; c1 d1 0; e1 f1 1] * [a2 b2 0; c2 d2 0; e2 f2 1]
    return <double>[
      m1[0] * m2[0] + m1[1] * m2[2],
      m1[0] * m2[1] + m1[1] * m2[3],
      m1[2] * m2[0] + m1[3] * m2[2],
      m1[2] * m2[1] + m1[3] * m2[3],
      m1[4] * m2[0] + m1[5] * m2[2] + m2[4],
      m1[4] * m2[1] + m1[5] * m2[3] + m2[5],
    ];
  }

  /// Groups positioned PDF runs into top-to-bottom visual lines and normalizes
  /// visual-order Arabic word/line sequencing back into logical Unicode order
  /// without ever corrupting natively-logical Arabic PDFs.
  String _assembleBiDiLines(List<_PdfTextRun> rawRuns) {
    if (rawRuns.isEmpty) return '';

    final nonEmpty =
        rawRuns.where((r) => r.text.trim().isNotEmpty).toList();
    if (nonEmpty.isEmpty) return '';

    // Determine whether the page itself uses visual-order RTL Arabic glyphs
    // (Word 16.0 / Chromium / Skia).
    final pageVisualRtl = _detectPageVisualOrderArabic(nonEmpty);

    // Group into lines sharing baseline `y` within tolerance (0.45 * fontSize)
    final lines = <List<_PdfTextRun>>[];
    final sortedByY = List<_PdfTextRun>.from(nonEmpty)
      ..sort((a, b) {
        final dy = b.y.compareTo(a.y); // descending Y = top to bottom
        return dy != 0 ? dy : a.sequenceOrder.compareTo(b.sequenceOrder);
      });

    for (final run in sortedByY) {
      final tol = (run.fontSize * 0.45).clamp(2.5, 7.0);
      List<_PdfTextRun>? targetLine;
      for (final line in lines) {
        if ((line.first.y - run.y).abs() <= tol) {
          targetLine = line;
          break;
        }
      }
      if (targetLine != null) {
        targetLine.add(run);
      } else {
        lines.add(<_PdfTextRun>[run]);
      }
    }

    final outputLines = <String>[];
    for (final line in lines) {
      // Sort ascending X first to examine physical LTR visual layout on page
      line.sort((a, b) {
        final dx = a.x.compareTo(b.x);
        return dx != 0 ? dx : a.sequenceOrder.compareTo(b.sequenceOrder);
      });

      final isRtlLine = _isRtlDominantLine(line) ||
          line.any((r) => r.inReversedChars) ||
          (pageVisualRtl && _lineHasArabic(line));

      final logicalRuns = line.map((r) {
        final reverseRun = r.inReversedChars ||
            (pageVisualRtl && _shouldReverseVisualArabicRun(r.text));
        final text = reverseRun
            ? _reverseVisualArabicSegment(r.text)
            : r.text;
        return _PdfTextRun(
          text: text,
          x: r.x,
          y: r.y,
          fontSize: r.fontSize,
          inReversedChars: r.inReversedChars,
          sequenceOrder: r.sequenceOrder,
        );
      }).where((r) => r.text.trim().isNotEmpty).toList();

      if (logicalRuns.isEmpty) continue;

      if (!isRtlLine || !pageVisualRtl) {
        // LTR line or logically-ordered synthetic PDF line
        final ordered = pageVisualRtl
            ? logicalRuns
            : (List<_PdfTextRun>.from(logicalRuns)
              ..sort((a, b) => a.sequenceOrder.compareTo(b.sequenceOrder)));
        outputLines.add(_joinLtrRuns(ordered));
      } else {
        // RTL line in visual coordinates: walk right-to-left (descending X),
        // keeping contiguous purely-LTR English/code clusters in ascending X order!
        outputLines.add(_orderMixedRtlLine(logicalRuns));
      }
    }

    return outputLines.where((l) => l.isNotEmpty).join('\n');
  }

  String _joinLtrRuns(List<_PdfTextRun> runs) {
    final sb = StringBuffer();
    for (var i = 0; i < runs.length; i++) {
      final cur = runs[i];
      if (i > 0) {
        final prev = runs[i - 1];
        final prevEstWidth =
            prev.text.trimRight().length * prev.fontSize * 0.44;
        final gap = cur.x - (prev.x + prevEstWidth);
        final prevEndsSpace = prev.text.endsWith(' ');
        final curStartsSpace = cur.text.startsWith(' ');
        if (!prevEndsSpace && !curStartsSpace && gap > prev.fontSize * 0.14) {
          sb.write(' ');
        }
      }
      sb.write(cur.text);
    }
    return sb.toString().replaceAll(RegExp(r' +'), ' ').trim();
  }

  bool _detectPageVisualOrderArabic(List<_PdfTextRun> runs) {
    if (runs.any((r) => r.inReversedChars)) return true;

    // Signal A: Multiple Arabic runs with reversed non-final Taa Marbouta (`ة`
    // or final presentation `\uFE94` preceding another Arabic glyph).
    // Note: Do NOT include `\uFE8E` (isolated/final Alef) since canonical `ﺍﻟ` starts with it.
    final allText = runs
        .map((r) => r.text)
        .join(' ')
        .replaceAll(_atomStart, '')
        .replaceAll(_atomEnd, '');
    if (RegExp(r'[\u0629\uFE94][\u0621-\u064A\uFB50-\uFEFF]')
        .hasMatch(allText)) {
      return true;
    }

    // Signal B: Consecutive `al-` prefix inverted to `...لا` on >=2 distinct words in Arabic lines
    final alEndWords = RegExp(r'[\u0621-\u064A]{2,}\u0644\u0627(?=\s|$)')
        .allMatches(allText)
        .length;
    if (alEndWords >= 2) return true;

    return false;
  }

  bool _lineHasArabic(List<_PdfTextRun> line) =>
      line.any((r) => RegExp(r'[\u0600-\u06FF\uFB50-\uFEFF]').hasMatch(r.text));

  bool _isRtlDominantLine(List<_PdfTextRun> line) {
    var ar = 0;
    var lat = 0;
    for (final r in line) {
      for (final rune in r.text.runes) {
        if ((rune >= 0x0600 && rune <= 0x06FF) ||
            (rune >= 0xFB50 && rune <= 0xFEFF)) {
          ar++;
        } else if ((rune >= 0x41 && rune <= 0x5A) ||
            (rune >= 0x61 && rune <= 0x7A)) {
          lat++;
        }
      }
    }
    return ar > 0 && ar >= lat;
  }

  bool _shouldReverseVisualArabicRun(String text) {
    return RegExp(r'[\u0600-\u06FF\uFB50-\uFEFF]').hasMatch(text);
  }

  String _reverseVisualArabicSegment(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return '';
    // Only multi-codepoint glyphs explicitly tagged by CMap (_atomStart.._atomEnd,
    // such as a single-glyph Lam-Alef ligature) remain atomic; separate glyph
    // codes for 'ل' + 'ا' reverse normally so words become 'الـ...' accurately.
    final atoms = <String>[];
    var p = 0;
    while (p < trimmed.length) {
      if (trimmed.startsWith(_atomStart, p)) {
        final endIdx = trimmed.indexOf(_atomEnd, p + 1);
        if (endIdx != -1) {
          atoms.add(trimmed.substring(p + 1, endIdx));
          p = endIdx + 1;
          continue;
        }
      }
      final cp = trimmed.codeUnitAt(p);
      if (cp >= 0xD800 && cp <= 0xDBFF && p + 1 < trimmed.length) {
        atoms.add(trimmed.substring(p, p + 2));
        p += 2;
      } else {
        atoms.add(trimmed.substring(p, p + 1));
        p++;
      }
    }

    final rev = <String>[];
    var idx = atoms.length - 1;
    while (idx >= 0) {
      final atom = atoms[idx];
      if (atom.length == 1 && _isAsciiWordOrDigit(atom.codeUnitAt(0))) {
        final end = idx;
        while (idx >= 0 &&
            atoms[idx].length == 1 &&
            _isAsciiWordOrDigit(atoms[idx].codeUnitAt(0))) {
          idx--;
        }
        for (var k = idx + 1; k <= end; k++) {
          rev.add(atoms[k]);
        }
        continue;
      }
      if (atom == '(') {
        rev.add(')');
      } else if (atom == ')') {
        rev.add('(');
      } else if (atom == '[') {
        rev.add(']');
      } else if (atom == ']') {
        rev.add('[');
      } else {
        rev.add(atom);
      }
      idx--;
    }
    return rev.join().trim();
  }

  bool _isAsciiWordOrDigit(int r) =>
      (r >= 0x30 && r <= 0x39) ||
      (r >= 0x41 && r <= 0x5A) ||
      (r >= 0x61 && r <= 0x7A) ||
      r == 0x2D ||
      r == 0x2E ||
      r == 0x5F;

  /// Reorders runs on a visually-positioned RTL line (descending X) while keeping
  /// contiguous Latin/English/numeric sub-clusters in their ascending X order
  /// and only inserting word spaces when an actual inter-word gap or space
  /// run exists (so Word's split single-glyph Arabic `BT` blocks stay joined).
  String _orderMixedRtlLine(List<_PdfTextRun> runsAscX) {
    final rtlAscIdx = runsAscX.reversed.toList();
    final segments = <({String text, double minX, double maxX, double fontSize, bool hadTrailingSpace})>[];
    var i = 0;
    while (i < rtlAscIdx.length) {
      final cur = rtlAscIdx[i];
      if (_isPureLtrRun(cur.text)) {
        final cluster = <_PdfTextRun>[cur];
        var j = i + 1;
        while (j < rtlAscIdx.length && _isPureLtrOrNeutralRun(rtlAscIdx[j].text)) {
          if (!_isPureLtrRun(rtlAscIdx[j].text) &&
              (j + 1 >= rtlAscIdx.length || !_isPureLtrRun(rtlAscIdx[j + 1].text))) {
            break;
          }
          cluster.add(rtlAscIdx[j]);
          j++;
        }
        cluster.sort((a, b) => a.x.compareTo(b.x));
        final joined = _joinLtrRuns(cluster);
        final last = cluster.last;
        segments.add((
          text: joined,
          minX: cluster.first.x,
          maxX: last.x + last.text.trim().length * last.fontSize * 0.44,
          fontSize: cur.fontSize,
          hadTrailingSpace: last.text.endsWith(' '),
        ));
        i = j;
      } else {
        segments.add((
          text: cur.text,
          minX: cur.x,
          maxX: cur.x + cur.text.trim().length * cur.fontSize * 0.36,
          fontSize: cur.fontSize,
          hadTrailingSpace: cur.text.endsWith(' '),
        ));
        i++;
      }
    }

    final sb = StringBuffer();
    for (var k = 0; k < segments.length; k++) {
      final cur = segments[k];
      if (k > 0) {
        final prev = segments[k - 1];
        // Walking right-to-left: prev is at higher X than cur.
        final gap = prev.minX - cur.maxX;
        final curArabic = RegExp(r'[\u0600-\u06FF\uFB50-\uFEFF]').hasMatch(cur.text);
        final prevArabic = RegExp(r'[\u0600-\u06FF\uFB50-\uFEFF]').hasMatch(prev.text);
        // Word-ending Taa Marbouta (`ة`) can NEVER merge mid-word with the next token.
        final endsWithTaaMarbouta = prev.text.trimRight().endsWith('\u0629') &&
            RegExp(r'^[\u0621-\u064A\uFB50-\uFEFF]').hasMatch(cur.text.trimLeft());
        final needsSpace = endsWithTaaMarbouta ||
            prev.text.startsWith(' ') ||
            prev.hadTrailingSpace ||
            cur.text.endsWith(' ') ||
            (curArabic != prevArabic) ||
            gap > prev.fontSize * 0.14;
        if (needsSpace) {
          sb.write(' ');
        }
      }
      sb.write(cur.text);
    }
    return sb.toString().replaceAll(RegExp(r' +'), ' ').trim();
  }

  bool _isPureLtrRun(String s) {
    final hasAr = RegExp(r'[\u0600-\u06FF\uFB50-\uFEFF]').hasMatch(s);
    final hasLat = RegExp(r'[A-Za-z0-9]').hasMatch(s);
    return !hasAr && hasLat;
  }

  bool _isPureLtrOrNeutralRun(String s) {
    return !RegExp(r'[\u0600-\u06FF\uFB50-\uFEFF]').hasMatch(s);
  }

  (String, int) _readPdfLiteralString(String s, int start) {
    final sb = StringBuffer();
    var depth = 0;
    var i = start;
    while (i < s.length) {
      final ch = s[i];
      if (ch == '\\' && i + 1 < s.length) {
        final next = s[i + 1];
        switch (next) {
          case 'n':
            sb.write('\n');
            i += 2;
          case 'r':
            sb.write('\r');
            i += 2;
          case 't':
            sb.write('\t');
            i += 2;
          case '(':
          case ')':
          case '\\':
            sb.write(next);
            i += 2;
          default:
            final oct = RegExp(r'^[0-7]{1,3}').stringMatch(s.substring(i + 1));
            if (oct != null) {
              sb.writeCharCode(int.parse(oct, radix: 8));
              i += 1 + oct.length;
            } else {
              sb.write(next);
              i += 2;
            }
        }
        continue;
      }
      if (ch == '(') {
        if (depth > 0) sb.write('(');
        depth++;
      } else if (ch == ')') {
        depth--;
        if (depth == 0) return (sb.toString(), i + 1);
        sb.write(')');
      } else {
        sb.write(ch);
      }
      i++;
    }
    return (sb.toString(), i);
  }

  static const String _atomStart = '\uFFF9';
  static const String _atomEnd = '\uFFFB';

  String _wrapCmapOutput(String decoded) {
    if (decoded.length <= 1) return decoded;
    return '$_atomStart$decoded$_atomEnd';
  }

  String _applyCmapOrRaw(String raw, _ParsedCMap? cmap) {
    if (cmap == null || cmap.table.isEmpty) return raw;
    final sb = StringBuffer();
    for (final unit in raw.codeUnits) {
      final mapped = cmap.table[unit];
      sb.write(mapped != null ? _wrapCmapOutput(mapped) : String.fromCharCode(unit));
    }
    return sb.toString();
  }

  String _decodeHexString(String hex, _ParsedCMap? cmap) {
    if (hex.isEmpty) return '';
    final clean = hex.length.isOdd ? '${hex}0' : hex;
    if (clean.toUpperCase().startsWith('FEFF') && clean.length % 4 == 0) {
      return _decodeUtf16BeHex(clean.substring(4));
    }
    final width =
        (cmap != null && cmap.codeHexWidth == 4 && clean.length % 4 == 0)
            ? 4
            : 2;
    final sb = StringBuffer();
    for (var i = 0; i + width <= clean.length; i += width) {
      final code = int.parse(clean.substring(i, i + width), radix: 16);
      final mapped = cmap?.table[code];
      sb.write(mapped != null ? _wrapCmapOutput(mapped) : String.fromCharCode(code));
    }
    return sb.toString();
  }

  String _extractTjArray(String inner, _ParsedCMap? cmap) {
    final sb = StringBuffer();
    var i = 0;
    while (i < inner.length) {
      if (inner[i] == '(') {
        final (str, next) = _readPdfLiteralString(inner, i);
        sb.write(_applyCmapOrRaw(str, cmap));
        i = next;
        continue;
      }
      if (inner[i] == '<') {
        final close = inner.indexOf('>', i + 1);
        if (close != -1) {
          final hex =
              inner.substring(i + 1, close).replaceAll(RegExp(r'\s+'), '');
          if (RegExp(r'^[0-9A-Fa-f]*$').hasMatch(hex)) {
            sb.write(_decodeHexString(hex, cmap));
          }
          i = close + 1;
          continue;
        }
      }
      final numMatch =
          RegExp(r'^-?\d+(\.\d+)?').firstMatch(inner.substring(i));
      if (numMatch != null) {
        final val = double.tryParse(numMatch.group(0)!) ?? 0;
        if (val <= -180 && sb.isNotEmpty && !sb.toString().endsWith(' ')) {
          sb.write(' ');
        }
        i += numMatch.end;
        continue;
      }
      i++;
    }
    return sb.toString();
  }

  int _findMatchingBracket(String s, int start) {
    var inLit = false;
    for (var i = start + 1; i < s.length; i++) {
      final ch = s[i];
      if (ch == '\\' && inLit) {
        i++;
        continue;
      }
      if (ch == '(') inLit = true;
      if (ch == ')') inLit = false;
      if (!inLit && ch == ']') return i;
    }
    return -1;
  }

}

class _PdfObject {
  const _PdfObject({
    required this.id,
    required this.dictText,
    this.streamBytes,
    this.untrimmedStreamBytes,
  });

  final int id;
  final String dictText;
  final Uint8List? streamBytes;
  final Uint8List? untrimmedStreamBytes;
}

class _ParsedCMap {
  const _ParsedCMap({
    required this.table,
    required this.codeHexWidth,
  });

  final Map<int, String> table;
  final int codeHexWidth;
}

class _PdfTextRun {
  const _PdfTextRun({
    required this.text,
    required this.x,
    required this.y,
    required this.fontSize,
    required this.inReversedChars,
    required this.sequenceOrder,
  });

  final String text;
  final double x;
  final double y;
  final double fontSize;
  final bool inReversedChars;
  final int sequenceOrder;
}
