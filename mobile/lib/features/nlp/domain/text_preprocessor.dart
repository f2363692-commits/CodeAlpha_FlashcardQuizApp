enum DetectedLanguage {
  arabic('ar'),
  english('en'),
  mixed('mixed'),
  unknown('unknown');

  const DetectedLanguage(this.code);
  final String code;
}

class PreprocessedText {
  const PreprocessedText({
    required this.rawText,
    required this.normalizedForSearch,
    required this.language,
    required this.arabicCharCount,
    required this.latinCharCount,
  });

  /// Original text preserved 100% untouched (zero content loss).
  final String rawText;

  /// Normalized representation strictly for lexical search / analytical matching.
  final String normalizedForSearch;
  final DetectedLanguage language;
  final int arabicCharCount;
  final int latinCharCount;
}

/// Algorithm 1: Bilingual Text Preprocessor & Language Identifier (AR / EN / Mixed).
///
/// Produces a normalized search/analysis view (removing Arabic Tashkeel/Tatweel,
/// unifying Alef/Hamza `أ/إ/آ/ٱ -> ا`, `ى -> ي`, `ة -> ه`, lowercasing Latin)
/// while ALWAYS preserving `rawText` completely intact.
class TextPreprocessor {
  const TextPreprocessor();

  static final RegExp _arabicDiacritics = RegExp(r'[\u064B-\u065F\u0670\u0640]');
  static final RegExp _alefVariants = RegExp(r'[أإآٱ]');
  static final RegExp _nonWordKeepHyphen =
      RegExp(r'[^\u0600-\u06FFa-z0-9\-\s]');
  static final RegExp _multiSpace = RegExp(r'\s+');

  String normalizeForSearch(String input) {
    if (input.isEmpty) return '';
    var s = input.toLowerCase();
    s = s.replaceAll(_arabicDiacritics, '');
    s = s.replaceAll(_alefVariants, 'ا');
    s = s.replaceAll('ى', 'ي');
    s = s.replaceAll('ة', 'ه');
    s = s.replaceAll(_nonWordKeepHyphen, ' ');
    return s.replaceAll(_multiSpace, ' ').trim();
  }

  DetectedLanguage identifyLanguage(String input) {
    final counts = _countScripts(input);
    final ar = counts.$1;
    final lat = counts.$2;
    final total = ar + lat;
    if (total == 0) return DetectedLanguage.unknown;
    final arRatio = ar / total;
    final latRatio = lat / total;
    if (arRatio >= 0.80) return DetectedLanguage.arabic;
    if (latRatio >= 0.80) return DetectedLanguage.english;
    return DetectedLanguage.mixed;
  }

  PreprocessedText process(String rawText) {
    final counts = _countScripts(rawText);
    return PreprocessedText(
      rawText: rawText,
      normalizedForSearch: normalizeForSearch(rawText),
      language: identifyLanguage(rawText),
      arabicCharCount: counts.$1,
      latinCharCount: counts.$2,
    );
  }

  (int, int) _countScripts(String text) {
    var ar = 0;
    var lat = 0;
    for (final rune in text.runes) {
      if ((rune >= 0x0600 && rune <= 0x06FF) ||
          (rune >= 0x0750 && rune <= 0x077F) ||
          (rune >= 0x08A0 && rune <= 0x08FF)) {
        ar++;
      } else if ((rune >= 0x0041 && rune <= 0x005A) ||
          (rune >= 0x0061 && rune <= 0x007A)) {
        lat++;
      }
    }
    return (ar, lat);
  }
}
