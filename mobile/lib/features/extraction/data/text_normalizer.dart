/// Lightweight normalization utilities for Phase 1 extraction.
///
/// IMPORTANT: Never modifies `rawText` and never applies classical NLP
/// stopword removal or content pruning. Only normalizes whitespace for
/// `normalizedText` and estimates token counts.
class ExtractionTextHelper {
  const ExtractionTextHelper._();

  static String stripUtf8Bom(String input) {
    if (input.isNotEmpty && input.codeUnitAt(0) == 0xFEFF) {
      return input.substring(1);
    }
    return input;
  }

  static String normalizeLineEndings(String input) {
    return input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  }

  /// Collapses repeated horizontal spaces/blank runs for indexing convenience
  /// without dropping any words, Arabic diacritics, numbers, or punctuation.
  static String normalizeWhitespace(String raw) {
    return raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static int estimateTokenCount(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 0;
    return trimmed.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).length;
  }
}
