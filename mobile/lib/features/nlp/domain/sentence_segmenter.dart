class TextSpanSegment {
  const TextSpanSegment({
    required this.index,
    required this.text,
    required this.charStart,
    required this.charEnd,
  });

  final int index;
  final String text;
  final int charStart;
  final int charEnd;
}

/// Algorithm 2: Bilingual Sentence & Paragraph Segmenter (AR / EN / Mixed).
///
/// Preserves exact `[charStart, charEnd]` offsets into the original `rawText`
/// without discarding any characters. Handles Arabic `؟`/`؛`, English `.`/`!`/`?`,
/// common abbreviations (`Dr.`, `e.g.`, `i.e.`, `Fig.`), and decimal numbers (`3.14`).
class SentenceSegmenter {
  const SentenceSegmenter();

  static const Set<String> _abbreviations = {
    'dr',
    'mr',
    'mrs',
    'ms',
    'prof',
    'fig',
    'eq',
    'no',
    'vs',
    'etc',
    'e.g',
    'i.e',
  };

  List<TextSpanSegment> segmentParagraphs(String text) {
    if (text.trim().isEmpty) return const [];
    final segments = <TextSpanSegment>[];
    final sep = RegExp(r'\n\s*\n');
    var start = 0;
    var idx = 0;

    for (final match in sep.allMatches(text)) {
      final raw = text.substring(start, match.start);
      final trimmed = raw.trim();
      if (trimmed.isNotEmpty) {
        final leadTrim = raw.indexOf(trimmed);
        final cStart = start + leadTrim;
        segments.add(
          TextSpanSegment(
            index: idx++,
            text: trimmed,
            charStart: cStart,
            charEnd: cStart + trimmed.length,
          ),
        );
      }
      start = match.end;
    }

    if (start < text.length) {
      final raw = text.substring(start);
      final trimmed = raw.trim();
      if (trimmed.isNotEmpty) {
        final leadTrim = raw.indexOf(trimmed);
        final cStart = start + leadTrim;
        segments.add(
          TextSpanSegment(
            index: idx++,
            text: trimmed,
            charStart: cStart,
            charEnd: cStart + trimmed.length,
          ),
        );
      }
    }
    return segments;
  }

  List<TextSpanSegment> segmentSentences(String text) {
    if (text.trim().isEmpty) return const [];
    final results = <TextSpanSegment>[];
    var start = 0;
    var idx = 0;

    void emit(int endExclusive) {
      if (endExclusive <= start) return;
      final raw = text.substring(start, endExclusive);
      final trimmed = raw.trim();
      if (trimmed.isEmpty) {
        start = endExclusive;
        return;
      }
      final leadTrim = raw.indexOf(trimmed);
      final cStart = start + leadTrim;
      results.add(
        TextSpanSegment(
          index: idx++,
          text: trimmed,
          charStart: cStart,
          charEnd: cStart + trimmed.length,
        ),
      );
      start = endExclusive;
    }

    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (ch == '\n') {
        emit(i);
        start = i + 1;
        continue;
      }
      if (ch == '!' || ch == '?' || ch == '؟' || ch == '؛') {
        emit(i + 1);
        continue;
      }
      if (ch == '.') {
        // Skip decimal numbers like 3.14
        final prevIsDigit = i > 0 && _isDigit(text.codeUnitAt(i - 1));
        final nextIsDigit =
            i + 1 < text.length && _isDigit(text.codeUnitAt(i + 1));
        if (prevIsDigit && nextIsDigit) continue;

        // Skip known abbreviations like Dr., Fig., e.g.
        if (_isAbbreviationAt(text, i)) continue;

        final nextIsBoundary = i + 1 >= text.length ||
            text[i + 1] == ' ' ||
            text[i + 1] == '\n' ||
            text[i + 1] == '\t' ||
            text[i + 1] == '"' ||
            text[i + 1] == ')' ||
            text[i + 1] == ']';
        if (nextIsBoundary) {
          emit(i + 1);
        }
      }
    }

    emit(text.length);
    return results;
  }

  bool _isDigit(int code) => code >= 0x30 && code <= 0x39;

  bool _isAbbreviationAt(String text, int dotIndex) {
    var j = dotIndex - 1;
    while (j >= 0 && text[j] != ' ' && text[j] != '\n' && text[j] != '(') {
      j--;
    }
    final word = text.substring(j + 1, dotIndex).toLowerCase();
    return _abbreviations.contains(word);
  }
}
