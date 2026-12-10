import '../../knowledge_base/domain/document_models.dart';
import 'sentence_segmenter.dart';
import 'text_preprocessor.dart';

class ChunkingConfig {
  const ChunkingConfig({
    this.maxTokensPerChunk = 220,
    this.overlapTokens = 30,
  });

  final int maxTokensPerChunk;
  final int overlapTokens;
}

/// Algorithms 4, 5 & 6: Deterministic Text Chunking, Hierarchical Section-Aware
/// Chunking, and Overlapping Chunks with Full Source Traceability.
///
/// Guarantees:
/// - Preserves original ordering (`chunkIndex` strictly monotonic).
/// - Respects section boundaries (`sectionLocalKey`).
/// - Never cuts structured tables (`contentType == 'table'`) mid-row; keeps
///   tables intact or splits strictly on full row boundaries with header context.
/// - Never silently discards oversized units (splits on sentence boundaries with
///   exact `char_start` / `char_end` offsets and `is_oversized_split: true`).
/// - Preserves original `rawText` and `sourceLocator` links to source units.
class StructureAwareChunker {
  const StructureAwareChunker({
    this.config = const ChunkingConfig(),
    this.segmenter = const SentenceSegmenter(),
    this.preprocessor = const TextPreprocessor(),
  });

  final ChunkingConfig config;
  final SentenceSegmenter segmenter;
  final TextPreprocessor preprocessor;

  List<ExtractedChunkRecord> chunkUnits(List<ExtractedChunkRecord> sourceUnits) {
    if (sourceUnits.isEmpty) return const [];
    final output = <ExtractedChunkRecord>[];

    var pendingUnits = <ExtractedChunkRecord>[];
    var pendingTokens = 0;
    String? pendingSection;

    void flushPending() {
      if (pendingUnits.isEmpty) return;
      final combinedRaw = pendingUnits.map((u) => u.rawText).join('\n\n');
      final first = pendingUnits.first;
      final last = pendingUnits.last;
      final parentIndices = pendingUnits.map((u) => u.chunkIndex).toList();

      // Carry overlap tail from previous emitted text chunk in the same section
      var overlapPrefix = '';
      if (output.isNotEmpty &&
          output.last.sectionLocalKey == pendingSection &&
          output.last.contentType == 'text' &&
          config.overlapTokens > 0) {
        overlapPrefix = _tailWords(output.last.rawText, config.overlapTokens);
      }

      final effectiveRaw = overlapPrefix.isEmpty
          ? combinedRaw
          : '$overlapPrefix\n$combinedRaw';
      final effectiveNorm = preprocessor.normalizeForSearch(effectiveRaw);

      final locator = <String, Object?>{
        ...first.sourceLocator,
        'parent_unit_indices': parentIndices,
        if (last.sourceLocator['page'] != null &&
            last.sourceLocator['page'] != first.sourceLocator['page'])
          'end_page': last.sourceLocator['page'],
        if (overlapPrefix.isNotEmpty) 'has_overlap_context': true,
      };

      output.add(
        ExtractedChunkRecord(
          chunkIndex: output.length,
          sectionLocalKey: pendingSection,
          contentType: 'text',
          rawText: effectiveRaw,
          normalizedText: effectiveNorm,
          tokenCountEst: _countWords(effectiveRaw),
          sourceLocator: locator,
          confidence: pendingUnits
              .map((u) => u.confidence)
              .reduce((a, b) => a < b ? a : b),
          needsVisualAi: pendingUnits.any((u) => u.needsVisualAi),
        ),
      );
      pendingUnits = [];
      pendingTokens = 0;
    }

    for (final unit in sourceUnits) {
      // Headings, tables, slide notes, and code blocks are emitted with their
      // structural boundaries intact (never merged across incompatible types).
      if (unit.contentType == 'heading' ||
          unit.contentType == 'table' ||
          unit.contentType == 'slide_note' ||
          unit.contentType == 'code') {
        flushPending();
        if (unit.contentType == 'table' &&
            _countWords(unit.rawText) > config.maxTokensPerChunk) {
          _emitSplitTable(unit, output);
        } else {
          output.add(
            ExtractedChunkRecord(
              chunkIndex: output.length,
              sectionLocalKey: unit.sectionLocalKey,
              contentType: unit.contentType,
              rawText: unit.rawText,
              normalizedText: preprocessor.normalizeForSearch(unit.rawText),
              tokenCountEst: _countWords(unit.rawText),
              sourceLocator: {
                ...unit.sourceLocator,
                'parent_unit_indices': [unit.chunkIndex],
              },
              confidence: unit.confidence,
              needsVisualAi: unit.needsVisualAi,
            ),
          );
        }
        pendingSection = unit.sectionLocalKey;
        continue;
      }

      // Section boundary flush
      if (pendingUnits.isNotEmpty && unit.sectionLocalKey != pendingSection) {
        flushPending();
      }
      pendingSection = unit.sectionLocalKey;

      final unitTokens = _countWords(unit.rawText);

      // Oversized single text unit -> split cleanly on sentence boundaries
      if (unitTokens > config.maxTokensPerChunk) {
        flushPending();
        _emitSplitOversizedText(unit, output);
        continue;
      }

      if (pendingTokens + unitTokens > config.maxTokensPerChunk &&
          pendingUnits.isNotEmpty) {
        flushPending();
      }

      pendingUnits.add(unit);
      pendingTokens += unitTokens;
    }

    flushPending();
    return output;
  }

  void _emitSplitTable(
    ExtractedChunkRecord tableUnit,
    List<ExtractedChunkRecord> output,
  ) {
    final lines = tableUnit.rawText
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .toList();
    if (lines.length <= 1) {
      output.add(
        ExtractedChunkRecord(
          chunkIndex: output.length,
          sectionLocalKey: tableUnit.sectionLocalKey,
          contentType: 'table',
          rawText: tableUnit.rawText,
          normalizedText: preprocessor.normalizeForSearch(tableUnit.rawText),
          tokenCountEst: _countWords(tableUnit.rawText),
          sourceLocator: {
            ...tableUnit.sourceLocator,
            'parent_unit_indices': [tableUnit.chunkIndex],
          },
          confidence: tableUnit.confidence,
        ),
      );
      return;
    }

    final header = lines.first;
    final batch = <String>[header];
    var batchTokens = _countWords(header);
    var part = 0;

    void flushRows() {
      if (batch.length <= 1 && part > 0) return;
      final raw = batch.join('\n');
      output.add(
        ExtractedChunkRecord(
          chunkIndex: output.length,
          sectionLocalKey: tableUnit.sectionLocalKey,
          contentType: 'table',
          rawText: raw,
          normalizedText: preprocessor.normalizeForSearch(raw),
          tokenCountEst: _countWords(raw),
          sourceLocator: {
            ...tableUnit.sourceLocator,
            'parent_unit_indices': [tableUnit.chunkIndex],
            'table_part': ++part,
            'is_oversized_split': true,
          },
          confidence: tableUnit.confidence,
        ),
      );
      batch
        ..clear()
        ..add(header);
      batchTokens = _countWords(header);
    }

    for (var i = 1; i < lines.length; i++) {
      final rowTokens = _countWords(lines[i]);
      if (batch.length > 1 && batchTokens + rowTokens > config.maxTokensPerChunk) {
        flushRows();
      }
      batch.add(lines[i]);
      batchTokens += rowTokens;
    }
    if (batch.length > 1 || part == 0) {
      flushRows();
    }
  }

  void _emitSplitOversizedText(
    ExtractedChunkRecord unit,
    List<ExtractedChunkRecord> output,
  ) {
    final sentences = segmenter.segmentSentences(unit.rawText);
    if (sentences.length <= 1) {
      // Single indivisible long sentence: preserve completely, never discard!
      output.add(
        ExtractedChunkRecord(
          chunkIndex: output.length,
          sectionLocalKey: unit.sectionLocalKey,
          contentType: unit.contentType,
          rawText: unit.rawText,
          normalizedText: preprocessor.normalizeForSearch(unit.rawText),
          tokenCountEst: _countWords(unit.rawText),
          sourceLocator: {
            ...unit.sourceLocator,
            'parent_unit_indices': [unit.chunkIndex],
            'char_start': 0,
            'char_end': unit.rawText.length,
            'is_oversized_split': true,
          },
          confidence: unit.confidence,
          needsVisualAi: unit.needsVisualAi,
        ),
      );
      return;
    }

    var slice = <TextSpanSegment>[];
    var sliceTokens = 0;

    void flushSlice() {
      if (slice.isEmpty) return;
      final cStart = slice.first.charStart;
      final cEnd = slice.last.charEnd;
      final raw = unit.rawText.substring(cStart, cEnd);
      output.add(
        ExtractedChunkRecord(
          chunkIndex: output.length,
          sectionLocalKey: unit.sectionLocalKey,
          contentType: unit.contentType,
          rawText: raw,
          normalizedText: preprocessor.normalizeForSearch(raw),
          tokenCountEst: _countWords(raw),
          sourceLocator: {
            ...unit.sourceLocator,
            'parent_unit_indices': [unit.chunkIndex],
            'char_start': cStart,
            'char_end': cEnd,
            'is_oversized_split': true,
          },
          confidence: unit.confidence,
          needsVisualAi: unit.needsVisualAi,
        ),
      );

      // Retain trailing overlap sentence(s) up to overlapTokens
      final overlap = <TextSpanSegment>[];
      var ovTokens = 0;
      for (var k = slice.length - 1; k >= 0; k--) {
        final t = _countWords(slice[k].text);
        if (ovTokens + t > config.overlapTokens && overlap.isNotEmpty) break;
        overlap.insert(0, slice[k]);
        ovTokens += t;
      }
      slice = overlap;
      sliceTokens = ovTokens;
    }

    for (final s in sentences) {
      final t = _countWords(s.text);
      if (slice.isNotEmpty && sliceTokens + t > config.maxTokensPerChunk) {
        flushSlice();
      }
      slice.add(s);
      sliceTokens += t;
    }

    if (slice.isNotEmpty) {
      final cStart = slice.first.charStart;
      final cEnd = slice.last.charEnd;
      final raw = unit.rawText.substring(cStart, cEnd);
      // Avoid emitting a duplicate tail equal to the previous chunk's exact span
      final alreadyEmitted = output.isNotEmpty &&
          output.last.sourceLocator['char_start'] == cStart &&
          output.last.sourceLocator['char_end'] == cEnd &&
          output.last.rawText == raw;
      if (!alreadyEmitted) {
        output.add(
          ExtractedChunkRecord(
            chunkIndex: output.length,
            sectionLocalKey: unit.sectionLocalKey,
            contentType: unit.contentType,
            rawText: raw,
            normalizedText: preprocessor.normalizeForSearch(raw),
            tokenCountEst: _countWords(raw),
            sourceLocator: {
              ...unit.sourceLocator,
              'parent_unit_indices': [unit.chunkIndex],
              'char_start': cStart,
              'char_end': cEnd,
              'is_oversized_split': true,
            },
            confidence: unit.confidence,
            needsVisualAi: unit.needsVisualAi,
          ),
        );
      }
    }
  }

  int _countWords(String s) {
    final trimmed = s.trim();
    if (trimmed.isEmpty) return 0;
    return trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  }

  String _tailWords(String s, int maxWords) {
    final words = s.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '';
    final take = words.length <= maxWords ? words : words.sublist(words.length - maxWords);
    return take.join(' ');
  }
}
