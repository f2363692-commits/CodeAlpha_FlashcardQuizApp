/// The 6 supported Interactive Quiz question types (Phase 7).
enum QuizQuestionType {
  mcq('mcq', 'Multiple Choice', 'اختيار من متعدد'),
  trueFalse('true_false', 'True / False', 'صح أو خطأ'),
  fillBlank('fill_blank', 'Fill in the Blank', 'أكمل الفراغ'),
  matching('matching', 'Matching', 'مطابقة'),
  ordering('ordering', 'Ordering', 'ترتيب'),
  shortAnswer('short_answer', 'Short Answer', 'إجابة قصيرة');

  const QuizQuestionType(this.wireName, this.labelEn, this.labelAr);
  final String wireName;
  final String labelEn;
  final String labelAr;

  static QuizQuestionType parse(String raw) {
    final norm = raw.trim().toLowerCase();
    for (final v in QuizQuestionType.values) {
      if (v.wireName == norm) return v;
    }
    return QuizQuestionType.mcq;
  }
}

class QuizQuestionItem {
  const QuizQuestionItem({
    required this.id,
    required this.quizId,
    required this.orderIndex,
    required this.questionType,
    required this.prompt,
    required this.payload,
    required this.correctAnswer,
    required this.explanation,
    this.difficulty = 'medium',
    this.sourceDocumentId,
    this.sourceChunkId,
    this.sourceLocatorJson,
  });

  final String id;
  final String quizId;
  final int orderIndex;
  final QuizQuestionType questionType;
  final String prompt;
  final Map<String, Object?> payload;
  final Object correctAnswer;
  final String explanation;
  final String difficulty;
  final String? sourceDocumentId;
  final String? sourceChunkId;
  final String? sourceLocatorJson;
}

class InteractiveQuizItem {
  const InteractiveQuizItem({
    required this.id,
    required this.title,
    required this.difficulty,
    required this.isRemediation,
    required this.createdAt,
    this.sourceDocumentId,
    this.timerSeconds,
  });

  final String id;
  final String title;
  final String? sourceDocumentId;
  final String difficulty;
  final int? timerSeconds;
  final bool isRemediation;
  final int createdAt;
}

class GradedQuestionResult {
  const GradedQuestionResult({
    required this.questionId,
    required this.questionType,
    required this.userAnswer,
    required this.correctAnswer,
    required this.isCorrect,
    required this.explanation,
  });

  final String questionId;
  final QuizQuestionType questionType;
  final Object? userAnswer;
  final Object correctAnswer;
  final bool isCorrect;
  final String explanation;

  Map<String, Object?> toJson() => <String, Object?>{
        'question_id': questionId,
        'question_type': questionType.wireName,
        'user_answer': userAnswer,
        'correct_answer': correctAnswer,
        'is_correct': isCorrect,
        'explanation': explanation,
      };

  factory GradedQuestionResult.fromJson(Map<String, dynamic> json) {
    return GradedQuestionResult(
      questionId: (json['question_id'] as String?) ?? '',
      questionType: QuizQuestionType.parse(
        (json['question_type'] as String?) ?? 'mcq',
      ),
      userAnswer: json['user_answer'],
      correctAnswer: json['correct_answer'] ?? '',
      isCorrect: json['is_correct'] == true,
      explanation: (json['explanation'] as String?) ?? '',
    );
  }
}

class QuizAttemptRecord {
  const QuizAttemptRecord({
    required this.id,
    required this.quizId,
    required this.startedAt,
    required this.completedAt,
    required this.durationSeconds,
    required this.totalQuestions,
    required this.correctCount,
    required this.scorePercent,
    required this.results,
    required this.isRemediation,
  });

  final String id;
  final String quizId;
  final int startedAt;
  final int? completedAt;
  final int durationSeconds;
  final int totalQuestions;
  final int correctCount;
  final double scorePercent;
  final List<GradedQuestionResult> results;
  final bool isRemediation;

  List<String> get incorrectQuestionIds => results
      .where((r) => !r.isCorrect)
      .map((r) => r.questionId)
      .toList();
}
