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

  /// Maps Arabic Presentation Forms-A/B (`U+FB50–U+FDFF`, `U+FE70–U+FEFF`)
  /// back to canonical Arabic codepoints (`U+0621–U+064A`) cleanly without
  /// applying blind NFKC over non-Arabic compatibility forms.
  static String canonicalizeArabicPresentationForms(String input) {
    if (input.isEmpty) return input;
    var hasPresForm = false;
    for (final r in input.runes) {
      if ((r >= 0xFB50 && r <= 0xFDFF) || (r >= 0xFE70 && r <= 0xFEFF)) {
        hasPresForm = true;
        break;
      }
    }
    if (!hasPresForm) return input;

    final sb = StringBuffer();
    for (final r in input.runes) {
      final mapped = _arabicPresentationFormMap[r];
      if (mapped != null) {
        sb.write(mapped);
      } else {
        sb.writeCharCode(r);
      }
    }
    return sb.toString();
  }

  static const Map<int, String> _arabicPresentationFormMap = <int, String>{
    // Presentation Forms-B (U+FE70–U+FEFC)
    0xFE70: '\u064B', 0xFE71: '\u064B', 0xFE72: '\u064C', 0xFE74: '\u064D',
    0xFE76: '\u064E', 0xFE77: '\u064E', 0xFE78: '\u064F', 0xFE79: '\u064F',
    0xFE7A: '\u0650', 0xFE7B: '\u0650', 0xFE7C: '\u0651', 0xFE7D: '\u0651',
    0xFE7E: '\u0652', 0xFE7F: '\u0652',
    0xFE80: '\u0621', // ء
    0xFE81: '\u0622', 0xFE82: '\u0622', // آ
    0xFE83: '\u0623', 0xFE84: '\u0623', // أ
    0xFE85: '\u0624', 0xFE86: '\u0624', // ؤ
    0xFE87: '\u0625', 0xFE88: '\u0625', // إ
    0xFE89: '\u0626', 0xFE8A: '\u0626', 0xFE8B: '\u0626', 0xFE8C: '\u0626', // ئ
    0xFE8D: '\u0627', 0xFE8E: '\u0627', // ا
    0xFE8F: '\u0628', 0xFE90: '\u0628', 0xFE91: '\u0628', 0xFE92: '\u0628', // ب
    0xFE93: '\u0629', 0xFE94: '\u0629', // ة
    0xFE95: '\u062A', 0xFE96: '\u062A', 0xFE97: '\u062A', 0xFE98: '\u062A', // ت
    0xFE99: '\u062B', 0xFE9A: '\u062B', 0xFE9B: '\u062B', 0xFE9C: '\u062B', // ث
    0xFE9D: '\u062C', 0xFE9E: '\u062C', 0xFE9F: '\u062C', 0xFEA0: '\u062C', // ج
    0xFEA1: '\u062D', 0xFEA2: '\u062D', 0xFEA3: '\u062D', 0xFEA4: '\u062D', // ح
    0xFEA5: '\u062E', 0xFEA6: '\u062E', 0xFEA7: '\u062E', 0xFEA8: '\u062E', // خ
    0xFEA9: '\u062F', 0xFEAA: '\u062F', // د
    0xFEAB: '\u0630', 0xFEAC: '\u0630', // ذ
    0xFEAD: '\u0631', 0xFEAE: '\u0631', // ر
    0xFEAF: '\u0632', 0xFEB0: '\u0632', // ز
    0xFEB1: '\u0633', 0xFEB2: '\u0633', 0xFEB3: '\u0633', 0xFEB4: '\u0633', // س
    0xFEB5: '\u0634', 0xFEB6: '\u0634', 0xFEB7: '\u0634', 0xFEB8: '\u0634', // ش
    0xFEB9: '\u0635', 0xFEBA: '\u0635', 0xFEBB: '\u0635', 0xFEBC: '\u0635', // ص
    0xFEBD: '\u0636', 0xFEBE: '\u0636', 0xFEBF: '\u0636', 0xFEC0: '\u0636', // ض
    0xFEC1: '\u0637', 0xFEC2: '\u0637', 0xFEC3: '\u0637', 0xFEC4: '\u0637', // ط
    0xFEC5: '\u0638', 0xFEC6: '\u0638', 0xFEC7: '\u0638', 0xFEC8: '\u0638', // ظ
    0xFEC9: '\u0639', 0xFECA: '\u0639', 0xFECB: '\u0639', 0xFECC: '\u0639', // ع
    0xFECD: '\u063A', 0xFECE: '\u063A', 0xFECF: '\u063A', 0xFED0: '\u063A', // غ
    0xFED1: '\u0641', 0xFED2: '\u0641', 0xFED3: '\u0641', 0xFED4: '\u0641', // ف
    0xFED5: '\u0642', 0xFED6: '\u0642', 0xFED7: '\u0642', 0xFED8: '\u0642', // ق
    0xFED9: '\u0643', 0xFEDA: '\u0643', 0xFEDB: '\u0643', 0xFEDC: '\u0643', // ك
    0xFEDD: '\u0644', 0xFEDE: '\u0644', 0xFEDF: '\u0644', 0xFEE0: '\u0644', // ل
    0xFEE1: '\u0645', 0xFEE2: '\u0645', 0xFEE3: '\u0645', 0xFEE4: '\u0645', // م
    0xFEE5: '\u0646', 0xFEE6: '\u0646', 0xFEE7: '\u0646', 0xFEE8: '\u0646', // ن
    0xFEE9: '\u0647', 0xFEEA: '\u0647', 0xFEEB: '\u0647', 0xFEEC: '\u0647', // ه
    0xFEED: '\u0648', 0xFEEE: '\u0648', // و
    0xFEEF: '\u0649', 0xFEF0: '\u0649', // ى
    0xFEF1: '\u064A', 0xFEF2: '\u064A', 0xFEF3: '\u064A', 0xFEF4: '\u064A', // ي
    // Mandatory Lam-Alef ligatures
    0xFEF5: '\u0644\u0622', 0xFEF6: '\u0644\u0622',
    0xFEF7: '\u0644\u0623', 0xFEF8: '\u0644\u0623',
    0xFEF9: '\u0644\u0625', 0xFEFA: '\u0644\u0625',
    0xFEFB: '\u0644\u0627', 0xFEFC: '\u0644\u0627',
    // Common Presentation Forms-A ligatures / extended letters
    0xFB50: '\u0671', 0xFB51: '\u0671', // ٱ
    0xFB66: '\u0679', 0xFB67: '\u0679', 0xFB68: '\u0679', 0xFB69: '\u0679',
    0xFB7A: '\u0686', 0xFB7B: '\u0686', 0xFB7C: '\u0686', 0xFB7D: '\u0686',
    0xFB8A: '\u0698', 0xFB8B: '\u0698',
    0xFB8E: '\u06A9', 0xFB8F: '\u06A9', 0xFB90: '\u06A9', 0xFB91: '\u06A9',
    0xFB92: '\u06AF', 0xFB93: '\u06AF', 0xFB94: '\u06AF', 0xFB95: '\u06AF',
    0xFBFC: '\u06CC', 0xFBFD: '\u06CC', 0xFBFE: '\u06CC', 0xFBFF: '\u06CC',
    0xFDF2: '\u0627\u0644\u0644\u0647', // ﷲ
    0xFDFA: '\u0635\u0644\u0649 \u0627\u0644\u0644\u0647 \u0639\u0644\u064a\u0647 \u0648\u0633\u0644\u0645',
    0xFDFB: '\u062c\u0644 \u062c\u0644\u0627\u0644\u0647',
  };

  String normalizeForSearch(String input) {
    if (input.isEmpty) return '';
    var s = canonicalizeArabicPresentationForms(input).toLowerCase();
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
          (rune >= 0x08A0 && rune <= 0x08FF) ||
          (rune >= 0xFB50 && rune <= 0xFDFF) ||
          (rune >= 0xFE70 && rune <= 0xFEFF)) {
        ar++;
      } else if ((rune >= 0x0041 && rune <= 0x005A) ||
          (rune >= 0x0061 && rune <= 0x007A)) {
        lat++;
      }
    }
    return (ar, lat);
  }
}
