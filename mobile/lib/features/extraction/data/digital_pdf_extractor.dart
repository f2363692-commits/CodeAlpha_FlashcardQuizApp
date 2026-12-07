import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../../core/errors/app_exceptions.dart';
import '../../knowledge_base/domain/document_models.dart';
import 'text_normalizer.dart';

/// Pure-Dart ISO-32000 native-text Digital PDF extractor for Phase 1.
///
/// Supports:
/// - Uncompressed and `/FlateDecode` content streams via `dart:io` `ZLibDecoder`.
/// - `/ToUnicode` CMap (`beginbfchar` & `beginbfrange`, including Arabic UTF-16BE).
/// - `BT ... ET` text operators (`Tj`, `TJ`, `'`, `"`, `Td`, `TD`, `T*`).
/// - Explicit `/Encrypt` detection -> `WARN_UNIT_ENCRYPTED_OR_CORRUPT`.
/// - Scanned image-only page detection -> `WARN_SCANNED_PAGE_NEEDS_OCR`.
/// - Corrupted Arabic font encoding / garble detection -> `WARN_ARABIC_FONT_GARBLE`.
/// - Strict Zero Silent Drop accounting across every page (`1..pageCount`).
class DigitalPdfExtractor {
  const DigitalPdfExtractor();

  UnifiedExtractionResult extract(String filePath) {
    final bytes = File(filePath).readAsBytesSync();
    if (bytes.length < 8) {
      throw const ExtractionException('PDF file is truncated or empty.');
    }

    final latin1Text = latin1.decode(bytes, allowInvalid: true);
    if (!latin1Text.contains('%PDF-')) {
      throw const ExtractionException('Invalid PDF header: missing %PDF- marker.');
    }

    // Detect encrypted / password-protected PDF cleanly without crashing.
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

      final pageFonts = _resolvePageFontCmaps(pageObj, objects, globalToUnicode);
      final hasImageXObject = _pageHasImageXObject(pageObj, objects);
      final contentStreamIds = _resolvePageContentStreams(pageObj);

      final extractedPageText = StringBuffer();
      var streamError = false;
      for (final streamId in contentStreamIds) {
        final streamObj = objects[streamId];
        if (streamObj == null || streamObj.streamBytes == null) {
          streamError = true;
          continue;
        }
        try {
          final decodedStream = _decodeStream(streamObj);
          final text = _extractTextFromContentStream(
            decodedStream,
            pageFonts,
            globalToUnicode,
          );
          if (text.isNotEmpty) {
            if (extractedPageText.isNotEmpty) extractedPageText.write('\n');
            extractedPageText.write(text);
          }
        } catch (_) {
          streamError = true;
        }
      }

      final rawText = extractedPageText.toString().trim();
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

      if (_isGarbledFontText(rawText)) {
        const code = 'WARN_ARABIC_FONT_GARBLE';
        warnings.add('$code at page $pageNum: corrupted font/ToUnicode encoding');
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
    final objHeaderRegex = RegExp(r'(\d+)\s+(\d+)\s+obj\b');
    final matches = objHeaderRegex.allMatches(latin1Text).toList();

    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      final objId = int.parse(m.group(1)!);
      final bodyStart = m.end;
      final endObjIdx = latin1Text.indexOf('endobj', bodyStart);
      if (endObjIdx == -1) continue;

      final bodyText = latin1Text.substring(bodyStart, endObjIdx);
      final streamIdx = bodyText.indexOf('stream');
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
          map[objId] = _PdfObject(
            id: objId,
            dictText: dictPart,
            streamBytes: Uint8List.sublistView(bytes, dataStart, dataEnd),
          );
          continue;
        }
      }
      map[objId] = _PdfObject(id: objId, dictText: bodyText);
    }
    return map;
  }

  List<int> _resolveOrderedPageObjectIds(Map<int, _PdfObject> objects) {
    // Prefer traversing /Type /Pages tree via /Kids for exact page ordering.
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

    // Fallback: collect all /Type /Page objects sorted by object ID.
    final fallback = objects.values
        .where((o) =>
            RegExp(r'/Type\s*/Page\b').hasMatch(o.dictText) &&
            !RegExp(r'/Type\s*/Pages\b').hasMatch(o.dictText))
        .map((o) => o.id)
        .toList()
      ..sort();
    return fallback;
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
    _PdfObject pageObj,
    Map<int, _PdfObject> objects,
  ) {
    var resourceText = pageObj.dictText;
    final resRef =
        RegExp(r'/Resources\s+(\d+)\s+\d+\s+R').firstMatch(pageObj.dictText);
    if (resRef != null) {
      resourceText += objects[int.parse(resRef.group(1)!)]?.dictText ?? '';
    }
    final xObjMatch =
        RegExp(r'/XObject\s*<<([^>]*)>>').firstMatch(resourceText);
    if (xObjMatch != null) {
      for (final m
          in RegExp(r'(\d+)\s+\d+\s+R').allMatches(xObjMatch.group(1)!)) {
        final xObj = objects[int.parse(m.group(1)!)];
        if (xObj != null &&
            RegExp(r'/Subtype\s*/Image\b').hasMatch(xObj.dictText)) {
          return true;
        }
      }
    }
    return false;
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
        final cmapText = _decodeStream(cmapObj);
        maps[obj.id] = _parseCMap(cmapText);
      } catch (_) {
        // Ignore broken CMap here; garble detector will flag affected page.
      }
    }
    return maps;
  }

  Map<String, _ParsedCMap> _resolvePageFontCmaps(
    _PdfObject pageObj,
    Map<int, _PdfObject> objects,
    Map<int, _ParsedCMap> fontCmaps,
  ) {
    final result = <String, _ParsedCMap>{};
    var resourceText = pageObj.dictText;
    final resRef =
        RegExp(r'/Resources\s+(\d+)\s+\d+\s+R').firstMatch(pageObj.dictText);
    if (resRef != null) {
      resourceText += objects[int.parse(resRef.group(1)!)]?.dictText ?? '';
    }
    final fontBlock = RegExp(r'/Font\s*<<([^>]*)>>').firstMatch(resourceText);
    if (fontBlock != null) {
      for (final m in RegExp(r'/([A-Za-z0-9_+-]+)\s+(\d+)\s+\d+\s+R')
          .allMatches(fontBlock.group(1)!)) {
        final fontName = m.group(1)!;
        final fontObjId = int.parse(m.group(2)!);
        final cmap = fontCmaps[fontObjId];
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
    // Parse beginbfchar ... endbfchar
    for (final section
        in RegExp(r'beginbfchar([\s\S]*?)endbfchar').allMatches(cmapText)) {
      for (final pair in RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>')
          .allMatches(section.group(1)!)) {
        if (pair.group(1)!.length >= 4) codeHexWidth = 4;
        final src = int.parse(pair.group(1)!, radix: 16);
        table[src] = _decodeUtf16BeHex(pair.group(2)!);
      }
    }
    // Parse beginbfrange ... endbfrange
    for (final section
        in RegExp(r'beginbfrange([\s\S]*?)endbfrange').allMatches(cmapText)) {
      for (final range in RegExp(
        r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>',
      ).allMatches(section.group(1)!)) {
        if (range.group(1)!.length >= 4) codeHexWidth = 4;
        final start = int.parse(range.group(1)!, radix: 16);
        final end = int.parse(range.group(2)!, radix: 16);
        var dst = int.parse(range.group(3)!, radix: 16);
        for (var code = start; code <= end && (code - start) < 4096; code++) {
          table[code] = String.fromCharCode(dst++);
        }
      }
    }
    return _ParsedCMap(table: table, codeHexWidth: codeHexWidth);
  }

  String _decodeUtf16BeHex(String hex) {
    final clean = hex.length.isOdd ? '0$hex' : hex;
    final codeUnits = <int>[];
    for (var i = 0; i < clean.length; i += 4) {
      final chunk = i + 4 <= clean.length
          ? clean.substring(i, i + 4)
          : clean.substring(i);
      codeUnits.add(int.parse(chunk, radix: 16));
    }
    return String.fromCharCodes(codeUnits);
  }

  String _decodeStream(_PdfObject obj) {
    final raw = obj.streamBytes!;
    if (RegExp(r'/FlateDecode\b').hasMatch(obj.dictText)) {
      final inflated = ZLibDecoder().convert(raw);
      return latin1.decode(inflated, allowInvalid: true);
    }
    return latin1.decode(raw, allowInvalid: true);
  }

  String _extractTextFromContentStream(
    String stream,
    Map<String, _ParsedCMap> pageFonts,
    Map<int, _ParsedCMap> globalCmaps,
  ) {
    final fallbackCmap =
        globalCmaps.values.isNotEmpty ? globalCmaps.values.first : null;
    final out = StringBuffer();

    for (final btMatch in RegExp(r'BT([\s\S]*?)ET').allMatches(stream)) {
      final block = btMatch.group(1)!;
      _ParsedCMap? activeCmap = fallbackCmap;
      final blockOut = StringBuffer();

      var i = 0;
      while (i < block.length) {
        // Track active font: /F1 12 Tf
        if (block[i] == '/') {
          final fontMatch = RegExp(r'^/([A-Za-z0-9_+-]+)\s+[\d.]+\s+Tf')
              .firstMatch(block.substring(i));
          if (fontMatch != null) {
            activeCmap = pageFonts[fontMatch.group(1)!] ?? activeCmap;
            i += fontMatch.end;
            continue;
          }
        }

        // Literal string (...) Tj or '
        if (block[i] == '(') {
          final (decoded, nextIdx) = _readPdfLiteralString(block, i);
          i = nextIdx;
          blockOut.write(_applyCmapOrRaw(decoded, activeCmap));
          continue;
        }

        // Hex string <...> Tj
        if (block[i] == '<' && (i + 1 < block.length && block[i + 1] != '<')) {
          final close = block.indexOf('>', i + 1);
          if (close != -1) {
            final hex = block.substring(i + 1, close).replaceAll(RegExp(r'\s+'), '');
            blockOut.write(_decodeHexString(hex, activeCmap));
            i = close + 1;
            continue;
          }
        }

        // Array [...] TJ
        if (block[i] == '[') {
          final close = _findMatchingBracket(block, i);
          if (close != -1) {
            final inner = block.substring(i + 1, close);
            blockOut.write(_extractTjArray(inner, activeCmap));
            i = close + 1;
            continue;
          }
        }

        // Line movement operators T* / Td / TD
        if (block.startsWith('T*', i)) {
          if (blockOut.isNotEmpty) blockOut.write('\n');
          i += 2;
          continue;
        }
        if ((block.startsWith('Td', i) || block.startsWith('TD', i)) &&
            (i == 0 || block[i - 1] == ' ' || block[i - 1] == '\n')) {
          if (blockOut.isNotEmpty && !blockOut.toString().endsWith('\n')) {
            blockOut.write(' ');
          }
          i += 2;
          continue;
        }
        i++;
      }

      final cleanedBlock = blockOut.toString().trim();
      if (cleanedBlock.isNotEmpty) {
        if (out.isNotEmpty) out.write('\n');
        out.write(cleanedBlock);
      }
    }

    return out.toString();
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
            // Octal escape \ddd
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

  String _applyCmapOrRaw(String raw, _ParsedCMap? cmap) {
    if (cmap == null || cmap.table.isEmpty) return raw;
    final sb = StringBuffer();
    for (final unit in raw.codeUnits) {
      sb.write(cmap.table[unit] ?? String.fromCharCode(unit));
    }
    return sb.toString();
  }

  String _decodeHexString(String hex, _ParsedCMap? cmap) {
    if (hex.isEmpty) return '';
    final clean = hex.length.isOdd ? '${hex}0' : hex;
    final sb = StringBuffer();
    // Check UTF-16BE BOM (FEFF)
    if (clean.toUpperCase().startsWith('FEFF') && clean.length % 4 == 0) {
      return _decodeUtf16BeHex(clean.substring(4));
    }
    final width = (cmap != null && cmap.codeHexWidth == 4 && clean.length % 4 == 0)
        ? 4
        : 2;
    for (var i = 0; i < clean.length; i += width) {
      final code = int.parse(clean.substring(i, i + width), radix: 16);
      sb.write(cmap?.table[code] ?? String.fromCharCode(code));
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
          final hex = inner.substring(i + 1, close).replaceAll(RegExp(r'\s+'), '');
          sb.write(_decodeHexString(hex, cmap));
          i = close + 1;
          continue;
        }
      }
      // Kerning shift <= -180 typically indicates word space in TJ arrays
      final numMatch = RegExp(r'^-?\d+(\.\d+)?').firstMatch(inner.substring(i));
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

  /// Detects corrupted ToUnicode / missing CMap garble (replacement char U+FFFD,
  /// Private Use Area glyphs U+E000..U+F8FF, or non-printable control chars).
  bool _isGarbledFontText(String text) {
    var nonSpace = 0;
    var badChars = 0;
    for (final rune in text.runes) {
      if (rune == 0x20 || rune == 0x0A || rune == 0x0D || rune == 0x09) {
        continue;
      }
      nonSpace++;
      if (rune == 0xFFFD ||
          (rune >= 0xE000 && rune <= 0xF8FF) ||
          (rune < 0x20)) {
        badChars++;
      }
    }
    if (nonSpace == 0) return false;
    return (badChars / nonSpace) >= 0.10;
  }
}

class _PdfObject {
  const _PdfObject({
    required this.id,
    required this.dictText,
    this.streamBytes,
  });

  final int id;
  final String dictText;
  final Uint8List? streamBytes;
}

class _ParsedCMap {
  const _ParsedCMap({
    required this.table,
    required this.codeHexWidth,
  });

  final Map<int, String> table;
  final int codeHexWidth;
}
