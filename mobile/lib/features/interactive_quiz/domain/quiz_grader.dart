import '../../nlp/domain/text_preprocessor.dart';
import '../../nlp/domain/tokenizer.dart';
import 'quiz_models.dart';

/// Deterministic 100% offline bilingual grader for all 6 Interactive Quiz question types.
class QuizGrader {
  const QuizGrader({
    TextPreprocessor? preprocessor,
    BilingualTokenizer? tokenizer,
  })  : _preprocessor = preprocessor ?? const TextPreprocessor(),
        _tokenizer = tokenizer ?? const BilingualTokenizer();

  final TextPreprocessor _preprocessor;
  final BilingualTokenizer _tokenizer;

  static const Set<String> _trueSet = <String>{
    'true',
    'yes',
    'صح',
    'صحيح',
    'نعم',
  };

  static const Set<String> _falseSet = <String>{
    'false',
    'no',
    'خطا',
    'خاطئ',
    'لا',
  };

  GradedQuestionResult grade(
    QuizQuestionItem question,
    Object? userAnswer, {
    bool skipped = false,
    int answeredAt = 0,
    int timeSpentSeconds = 0,
    String sourceTitle = '',
  }) {
    final isSkipped = skipped ||
        userAnswer == null ||
        (userAnswer is String && userAnswer.trim().isEmpty) ||
        (userAnswer is Map && userAnswer.isEmpty);
    final isCorrect = skipped
        ? false
        : switch (question.questionType) {
            QuizQuestionType.mcq => _gradeExactText(question.correctAnswer, userAnswer),
            QuizQuestionType.trueFalse => _gradeTrueFalse(question.correctAnswer, userAnswer),
            QuizQuestionType.fillBlank => _gradeFillBlank(question.correctAnswer, userAnswer),
            QuizQuestionType.matching => _gradeMatching(question.correctAnswer, userAnswer),
            QuizQuestionType.ordering => _gradeOrdering(question.correctAnswer, userAnswer),
            QuizQuestionType.shortAnswer => _gradeShortAnswer(question.correctAnswer, userAnswer),
          };

    return GradedQuestionResult(
      questionId: question.id,
      questionType: question.questionType,
      userAnswer: userAnswer,
      correctAnswer: question.correctAnswer,
      isCorrect: isCorrect,
      explanation: question.explanation,
      earnedScore: isCorrect ? 1.0 : 0.0,
      answeredAt: answeredAt,
      timeSpentSeconds: timeSpentSeconds,
      skipped: isSkipped && !isCorrect,
      topic: question.topic,
      sourceTitle: sourceTitle,
      sourceLocatorJson: question.sourceLocatorJson,
    );
  }

  bool _gradeExactText(Object expected, Object? actual) {
    if (actual == null) return false;
    return _preprocessor.normalizeForSearch(expected.toString()) ==
        _preprocessor.normalizeForSearch(actual.toString());
  }

  bool _gradeTrueFalse(Object expected, Object? actual) {
    if (actual == null) return false;
    final expBool = _toBool(expected);
    final actBool = _toBool(actual);
    if (expBool == null || actBool == null) return false;
    return expBool == actBool;
  }

  bool? _toBool(Object val) {
    if (val is bool) return val;
    final norm = _preprocessor.normalizeForSearch(val.toString());
    if (_trueSet.contains(norm)) return true;
    if (_falseSet.contains(norm)) return false;
    return null;
  }

  bool _gradeFillBlank(Object expected, Object? actual) {
    if (actual == null) return false;
    final normAct = _preprocessor.normalizeForSearch(actual.toString());
    if (expected is List) {
      return expected.any(
        (e) => _preprocessor.normalizeForSearch(e.toString()) == normAct,
      );
    }
    return _preprocessor.normalizeForSearch(expected.toString()) == normAct;
  }

  bool _gradeMatching(Object expected, Object? actual) {
    if (expected is! Map || actual is! Map) return false;
    if (expected.length != actual.length || expected.isEmpty) return false;
    for (final entry in expected.entries) {
      final expKey = _preprocessor.normalizeForSearch(entry.key.toString());
      final expVal = _preprocessor.normalizeForSearch(entry.value.toString());
      String? matchedVal;
      for (final actEntry in actual.entries) {
        if (_preprocessor.normalizeForSearch(actEntry.key.toString()) == expKey) {
          matchedVal = _preprocessor.normalizeForSearch(actEntry.value.toString());
          break;
        }
      }
      if (matchedVal != expVal) return false;
    }
    return true;
  }

  bool _gradeOrdering(Object expected, Object? actual) {
    if (expected is! List || actual is! List) return false;
    if (expected.length != actual.length || expected.isEmpty) return false;
    for (var i = 0; i < expected.length; i++) {
      if (_preprocessor.normalizeForSearch(expected[i].toString()) !=
          _preprocessor.normalizeForSearch(actual[i].toString())) {
        return false;
      }
    }
    return true;
  }

  bool _gradeShortAnswer(Object expected, Object? actual) {
    if (actual == null) return false;
    final actText = actual.toString().trim();
    if (actText.isEmpty) return false;

    final expText = expected.toString();
    if (_preprocessor.normalizeForSearch(expText) ==
        _preprocessor.normalizeForSearch(actText)) {
      return true;
    }

    final expTokens = _tokenizer.tokenize(expText, removeStopwords: true).toSet();
    final actTokens = _tokenizer.tokenize(actText, removeStopwords: true).toSet();
    if (expTokens.isEmpty) return false;
    final coverage = expTokens.intersection(actTokens).length / expTokens.length;
    return coverage >= 0.70;
  }
}
