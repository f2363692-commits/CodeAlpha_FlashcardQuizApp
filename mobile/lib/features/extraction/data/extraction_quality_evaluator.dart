/// Deterministic intrinsic extraction quality evaluator detecting garbled
/// fonts, UTF-8/Latin-1 mojibake, detached Arabic glyphs, visual-order
/// reversed Arabic, replacement/PUA corruption, and unreadable symbol soup.
///
/// Produces explainable per-unit / per-chunk diagnostics so unreadable units are
/// quarantined cleanly without polluting RAG, Generator, Quiz, or Professor Mode.
class ExtractionQualityAssessment {
  const ExtractionQualityAssessment({
    required this.qualityScore,
    required this.isQuarantined,
    required this.charValidityRatio,
    required this.arabicIntegrityRatio,
    required this.mixedScriptRatio,
    required this.presentationFormCount,
    required this.mojibakeHits,
    required this.warningCodes,
    required this.reasons,
  });

  final double qualityScore;
  final bool isQuarantined;
  final double charValidityRatio;
  final double arabicIntegrityRatio;
  final double mixedScriptRatio;
  final int presentationFormCount;
  final int mojibakeHits;
  final List<String> warningCodes;
  final List<String> reasons;
}

class ExtractionQualityEvaluator {
  const ExtractionQualityEvaluator({
    this.quarantineThreshold = 0.45,
  });

  final double quarantineThreshold;

  static final RegExp _mojibakeRegex = RegExp(
    r'[\u00C2\u00C3\u00D8\u00D9\u00E2][\u0080-\u00BF\u00A0-\u00FF]',
  );
  static final RegExp _arabicTokenRegex = RegExp(r'^[\u0600-\u06FF\uFB50-\uFEFF]+$');
  // In logical canonical Arabic, Taa Marbouta (ة) only terminates a word and
  // never precedes another Arabic letter (initial ة... or medial ...ة...).
  static final RegExp _reversedTaaMarbouta = RegExp(
    r'\u0629[\u0621-\u064A\uFB50-\uFEFF]',
  );

  ExtractionQualityAssessment evaluate(
    String rawText, {
    String contentType = 'text',
    double? ocrConfidence,
  }) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      return const ExtractionQualityAssessment(
        qualityScore: 0.0,
        isQuarantined: true,
        charValidityRatio: 0.0,
        arabicIntegrityRatio: 0.0,
        mixedScriptRatio: 0.0,
        presentationFormCount: 0,
        mojibakeHits: 0,
        warningCodes: <String>['WARN_EMPTY_OR_UNREADABLE'],
        reasons: <String>['Extracted unit contains no readable text.'],
      );
    }

    var nonSpace = 0;
    var badChars = 0;
    var arChars = 0;
    var latChars = 0;
    var digitChars = 0;
    var presForms = 0;
    var symbolNoiseChars = 0;

    for (final rune in trimmed.runes) {
      if (rune == 0x20 || rune == 0x0A || rune == 0x0D || rune == 0x09) {
        continue;
      }
      nonSpace++;
      if (rune == 0xFFFD ||
          (rune >= 0xE000 && rune <= 0xF8FF) ||
          rune < 0x20) {
        badChars++;
      } else if ((rune >= 0xFB50 && rune <= 0xFDFF) ||
          (rune >= 0xFE70 && rune <= 0xFEFF)) {
        presForms++;
        arChars++;
      } else if ((rune >= 0x0600 && rune <= 0x06FF) ||
          (rune >= 0x0750 && rune <= 0x077F) ||
          (rune >= 0x08A0 && rune <= 0x08FF)) {
        arChars++;
      } else if ((rune >= 0x0041 && rune <= 0x005A) ||
          (rune >= 0x0061 && rune <= 0x007A)) {
        latChars++;
      } else if ((rune >= 0x0030 && rune <= 0x0039) ||
          (rune >= 0x0660 && rune <= 0x0669)) {
        digitChars++;
      } else if ((rune >= 0x0370 && rune <= 0x03FF)) {
        // Greek mojibake artifacts unless math symbols; checked alongside ratios
        symbolNoiseChars++;
      } else if ((rune >= 0x21 && rune <= 0x2F) ||
          (rune >= 0x3A && rune <= 0x40) ||
          (rune >= 0x5B && rune <= 0x60) ||
          (rune >= 0x7B && rune <= 0x7E)) {
        // Common prose punctuation (.,:()-/) vs dense symbol soup (`!#$%&@^_~`|`)
        if (rune != 0x2E &&
            rune != 0x2C &&
            rune != 0x2D &&
            rune != 0x3A &&
            rune != 0x28 &&
            rune != 0x29) {
          symbolNoiseChars++;
        }
      }
    }

    final charValidity = nonSpace == 0 ? 0.0 : (nonSpace - badChars) / nonSpace;
    final scriptTotal = arChars + latChars;
    final mixedScriptRatio = scriptTotal == 0
        ? 0.0
        : (arChars < latChars ? arChars : latChars) / scriptTotal;

    final mojibakeHits = _mojibakeRegex.allMatches(trimmed).length;
    final warningCodes = <String>[];
    final reasons = <String>[];
    var score = 1.0;

    // 1. Replacement / PUA / Control char check
    final badRatio = nonSpace == 0 ? 1.0 : badChars / nonSpace;
    if (badRatio >= 0.03 && badChars >= 2) {
      warningCodes.add('WARN_LOW_CHAR_VALIDITY');
      reasons.add(
        'Detected ${(badRatio * 100).toStringAsFixed(1)}% invalid/PUA/replacement glyphs.',
      );
      score -= (badRatio * 3.0).clamp(0.60, 0.95);
    }

    // 2. UTF-8 interpreted as Latin-1 / CP1252 mojibake
    if (mojibakeHits >= 3 || (nonSpace >= 12 && mojibakeHits / nonSpace >= 0.06)) {
      warningCodes.add('WARN_ENCODING_MOJIBAKE');
      reasons.add('Detected $mojibakeHits UTF-8/Latin-1 encoding mojibake sequences.');
      score -= 0.70;
    }

    // 3. Unreadable ASCII symbol soup outside code & structured tables
    final tokens = trimmed.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final longWordTokens = tokens
        .where((t) => RegExp(r'[A-Za-z\u0600-\u06FF\uFB50-\uFEFF]{2,}').hasMatch(t))
        .length;
    final symbolRatio = nonSpace == 0 ? 0.0 : symbolNoiseChars / nonSpace;
    if (contentType != 'code' &&
        contentType != 'table' &&
        nonSpace >= 20 &&
        symbolRatio >= 0.25 &&
        (tokens.isEmpty || longWordTokens / tokens.length < 0.40)) {
      warningCodes.add('WARN_UNREADABLE_SYMBOL_SOUP');
      reasons.add(
        'Dense ASCII symbol ratio (${(symbolRatio * 100).toStringAsFixed(0)}%) with low readable word density.',
      );
      score -= 0.70;
    }

    // 4. Zero readable alpha/digit script at all
    if (arChars + latChars + digitChars == 0 && nonSpace >= 4) {
      warningCodes.add('WARN_NO_READABLE_SCRIPT');
      reasons.add('Text contains only symbols or punctuation with no readable script.');
      score = 0.05;
    }

    // 5. Arabic integrity checks (detached single letters + reversed visual ة)
    var arabicIntegrity = 1.0;
    final arabicTokens = tokens.where((t) => _arabicTokenRegex.hasMatch(t)).toList();
    if (arabicTokens.length >= 4) {
      var detachedCount = 0;
      var consecutiveSingle = 0;
      var maxConsecutiveSingle = 0;
      for (final tok in arabicTokens) {
        if (tok.length == 1 && tok != 'و') {
          detachedCount++;
          consecutiveSingle++;
          if (consecutiveSingle > maxConsecutiveSingle) {
            maxConsecutiveSingle = consecutiveSingle;
          }
        } else {
          consecutiveSingle = 0;
        }
      }
      final detachedRatio = detachedCount / arabicTokens.length;
      if (arabicTokens.length >= 6 &&
          (maxConsecutiveSingle >= 4 || detachedRatio > 0.40)) {
        arabicIntegrity -= 0.65;
        warningCodes.add('WARN_DETACHED_ARABIC_GLYPHS');
        reasons.add(
          'Detected detached Arabic glyph spacing ($detachedCount/${arabicTokens.length} 1-char tokens).',
        );
        score -= 0.60;
      }

      final reversedHits = _reversedTaaMarbouta.allMatches(trimmed).length;
      if (reversedHits >= 2) {
        arabicIntegrity -= 0.60;
        warningCodes.add('WARN_REVERSED_ARABIC_ORDER');
        reasons.add(
          'Detected $reversedHits reversed Arabic visual-order tokens (non-final ة).',
        );
        score -= 0.60;
      }
    }

    // 6. Arabic Presentation Forms diagnostic (preserved cleanly, flagged if heavy)
    if (presForms > 0) {
      warningCodes.add('WARN_ARABIC_PRESENTATION_FORMS');
      reasons.add(
        'Detected $presForms Arabic Presentation Form glyphs (FB50-FEFF); search index canonicalizes them cleanly.',
      );
      score = score.clamp(0.0, 0.85);
    }

    // 7. Blend OCR confidence if unit originated from OCR
    if (ocrConfidence != null && ocrConfidence > 0) {
      score = score < ocrConfidence ? score : ocrConfidence;
      if (ocrConfidence < 0.55) {
        warningCodes.add('WARN_LOW_OCR_CONFIDENCE');
        reasons.add('Low OCR confidence (${ocrConfidence.toStringAsFixed(2)}).');
      }
    }

    final clampedScore = score.clamp(0.0, 1.0);
    final quarantined = clampedScore < quarantineThreshold;

    return ExtractionQualityAssessment(
      qualityScore: double.parse(clampedScore.toStringAsFixed(3)),
      isQuarantined: quarantined,
      charValidityRatio: double.parse(charValidity.toStringAsFixed(3)),
      arabicIntegrityRatio:
          double.parse(arabicIntegrity.clamp(0.0, 1.0).toStringAsFixed(3)),
      mixedScriptRatio: double.parse(mixedScriptRatio.toStringAsFixed(3)),
      presentationFormCount: presForms,
      mojibakeHits: mojibakeHits,
      warningCodes: warningCodes.toSet().toList(),
      reasons: reasons,
    );
  }
}
