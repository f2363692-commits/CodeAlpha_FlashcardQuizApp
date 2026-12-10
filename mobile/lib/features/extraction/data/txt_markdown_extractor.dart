import 'dart:io';
import 'dart:typed_data';

import '../../knowledge_base/domain/document_models.dart';
import 'text_normalizer.dart';

/// Structural extractor for `.txt`, `.md`, and `.markdown` files.
///
/// Preserves 100% of decoded text (UTF-8, UTF-16LE/BE, Windows-1256 CP1256,
/// Arabic Tashkeel, RTL punctuation, lists, and code blocks) and extracts
/// nested Markdown headings (`#` through `######`) into a section tree.
class TxtMarkdownExtractor {
  const TxtMarkdownExtractor();

  UnifiedExtractionResult extract(String filePath, {required bool isMarkdown}) {
    final bytes = File(filePath).readAsBytesSync();
    final decoded = ExtractionTextHelper.decodeTextBytes(Uint8List.fromList(bytes));
    final cleanText = ExtractionTextHelper.normalizeLineEndings(
      ExtractionTextHelper.stripUtf8Bom(decoded.text),
    );
    final warnings = <String>[
      if (decoded.warningCode != null)
        '${decoded.warningCode}: Decoded text using ${decoded.encoding} fallback.',
    ];

    if (cleanText.trim().isEmpty) {
      return const UnifiedExtractionResult(
        extractionStatus: 'extracted',
        totalUnits: 1,
        extractedUnits: 0,
        sections: [],
        chunks: [],
        unitReports: [
          UnitReportRecord(
            unitIndex: 1,
            unitType: 'txt_block',
            sourceLocator: {'line_start': 1, 'line_end': 1},
            status: ExtractionUnitStatus.intentionallyEmpty,
            isRecoverable: false,
          ),
        ],
      );
    }

    final lines = cleanText.split('\n');
    final sections = <ExtractedSectionRecord>[];
    final chunks = <ExtractedChunkRecord>[];
    final reports = <UnitReportRecord>[];

    // Stack of (level, localKey) for nested heading parent tracking.
    final headingStack = <(int, String)>[];
    String? currentSectionKey;
    var sectionOrder = 0;
    var chunkIdx = 0;
    var unitIdx = 0;

    final buffer = StringBuffer();
    var blockStartLine = 1;
    var inFence = false;
    var blockIsCode = false;

    void flushBlock(int endLine) {
      final raw = buffer.toString();
      buffer.clear();
      if (raw.trim().isEmpty) return;
      unitIdx++;
      final normalized = ExtractionTextHelper.normalizeWhitespace(raw);
      final locator = <String, Object?>{
        'line_start': blockStartLine,
        'line_end': endLine,
      };
      chunks.add(
        ExtractedChunkRecord(
          chunkIndex: chunkIdx++,
          sectionLocalKey: currentSectionKey,
          contentType: blockIsCode ? 'code' : 'text',
          rawText: raw,
          normalizedText: normalized,
          tokenCountEst: ExtractionTextHelper.estimateTokenCount(normalized),
          sourceLocator: locator,
        ),
      );
      reports.add(
        UnitReportRecord(
          unitIndex: unitIdx,
          unitType: 'txt_block',
          sourceLocator: locator,
          status: ExtractionUnitStatus.extractedText,
        ),
      );
      blockIsCode = false;
    }

    final headingRegex = RegExp(r'^(#{1,6})\s+(.+?)\s*#*$');

    for (var i = 0; i < lines.length; i++) {
      final lineNum = i + 1;
      final line = lines[i];

      if (isMarkdown && line.trimLeft().startsWith('```')) {
        if (!inFence) {
          flushBlock(lineNum - 1);
          inFence = true;
          blockIsCode = true;
          blockStartLine = lineNum;
          buffer.writeln(line);
        } else {
          buffer.writeln(line);
          inFence = false;
          flushBlock(lineNum);
        }
        continue;
      }

      if (inFence) {
        buffer.writeln(line);
        continue;
      }

      if (isMarkdown) {
        final match = headingRegex.firstMatch(line);
        if (match != null) {
          flushBlock(lineNum - 1);
          final level = match.group(1)!.length;
          final headingText = match.group(2)!.trim();
          while (headingStack.isNotEmpty && headingStack.last.$1 >= level) {
            headingStack.removeLast();
          }
          final parentKey = headingStack.isEmpty ? null : headingStack.last.$2;
          final localKey = 'sec_${sectionOrder++}';
          headingStack.add((level, localKey));
          currentSectionKey = localKey;

          sections.add(
            ExtractedSectionRecord(
              localKey: localKey,
              parentLocalKey: parentKey,
              heading: headingText,
              level: level,
              orderIndex: sectionOrder - 1,
              startUnit: lineNum,
            ),
          );

          unitIdx++;
          final locator = <String, Object?>{
            'line_start': lineNum,
            'line_end': lineNum,
            'heading_level': level,
          };
          chunks.add(
            ExtractedChunkRecord(
              chunkIndex: chunkIdx++,
              sectionLocalKey: localKey,
              contentType: 'heading',
              rawText: headingText,
              normalizedText:
                  ExtractionTextHelper.normalizeWhitespace(headingText),
              tokenCountEst:
                  ExtractionTextHelper.estimateTokenCount(headingText),
              sourceLocator: locator,
            ),
          );
          reports.add(
            UnitReportRecord(
              unitIndex: unitIdx,
              unitType: 'txt_block',
              sourceLocator: locator,
              status: ExtractionUnitStatus.extractedText,
            ),
          );
          continue;
        }
      }

      if (line.trim().isEmpty) {
        flushBlock(lineNum - 1);
      } else {
        if (buffer.isEmpty) {
          blockStartLine = lineNum;
        } else {
          buffer.write('\n');
        }
        buffer.write(line);
      }
    }

    flushBlock(lines.length);

    return UnifiedExtractionResult(
      extractionStatus: 'extracted',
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
}
