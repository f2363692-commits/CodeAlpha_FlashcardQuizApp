import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../nlp/domain/text_preprocessor.dart';
import 'quiz_models.dart';

/// Generates canonical source IDs and shuffle-invariant SHA-256 content
/// fingerprints so duplicate or slightly reordered questions (e.g., shuffled MCQ
/// choices or matching columns) are accurately detected across quiz attempts.
class QuizQuestionFingerprint {
  const QuizQuestionFingerprint({
    TextPreprocessor? preprocessor,
  }) : _preprocessor = preprocessor ?? const TextPreprocessor();

  final TextPreprocessor _preprocessor;

  static String buildCanonicalKey({
    required String sourceKind,
    required String sourceItemId,
    required QuizQuestionType type,
    int variantIndex = 0,
  }) {
    return '$sourceKind:$sourceItemId:${type.wireName}:v$variantIndex';
  }

  /// Strips surface phrasing wrappers ("True or False:", "صح أم خطأ:", etc.)
  /// and canonicalizes the underlying concept + answer cleanly.
  String computeFingerprint({
    required QuizQuestionType questionType,
    required String coreConceptText,
    required Object canonicalAnswer,
    String? sourceItemId,
  }) {
    final cleanedConcept = _stripSurfacePrefix(coreConceptText);
    final normConcept = _preprocessor.normalizeForSearch(cleanedConcept);
    final normAnswer = _canonicalizeAnswer(canonicalAnswer);
    final normSource = sourceItemId?.trim() ?? '';
    final material = '${questionType.wireName}|$normSource|$normConcept|$normAnswer';
    return sha256.convert(utf8.encode(material)).toString();
  }

  String _stripSurfacePrefix(String raw) {
    return raw
        .replaceFirst(
          RegExp(
            r'^(true\s+or\s+false:|verify\s+this\s+statement:|evaluate:|'
            r'صح\s+أم\s+خطأ:|هل\s+العبارة\s+التالية\s+صحيحة:|تحقق\s+من\s+العبارة:|'
            r'summarize\s+the\s+main\s+point\s+about|briefly\s+explain:|'
            r'اشرح\s+باختصار:|ما\s+المقصود\s+بـ?)\s*',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
  }

  String _canonicalizeAnswer(Object answer) {
    if (answer is Map) {
      final entries = answer.entries
          .map(
            (e) =>
                '${_preprocessor.normalizeForSearch(e.key.toString())}=>${_preprocessor.normalizeForSearch(e.value.toString())}',
          )
          .toList()
        ..sort();
      return entries.join(';');
    }
    if (answer is List) {
      return answer
          .map((e) => _preprocessor.normalizeForSearch(e.toString()))
          .join('>');
    }
    return _preprocessor.normalizeForSearch(answer.toString());
  }
}
