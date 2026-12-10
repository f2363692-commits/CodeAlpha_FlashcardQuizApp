import 'dart:convert';

/// The 6 supported Interactive Quiz question types (Phase 7 + Enhanced Controls).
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

  String localizedLabel(bool isAr) => isAr ? labelAr : labelEn;

  static QuizQuestionType parse(String raw) {
    final norm = raw.trim().toLowerCase();
    for (final v in QuizQuestionType.values) {
      if (v.wireName == norm) return v;
    }
    return QuizQuestionType.mcq;
  }
}

/// Supported quiz difficulty levels (Phase 2C).
enum QuizDifficultyMode {
  easy('easy', 'Easy', 'سهل'),
  medium('medium', 'Medium', 'متوسط'),
  hard('hard', 'Hard', 'صعب'),
  mixed('mixed', 'Mixed', 'مختلط');

  const QuizDifficultyMode(this.wireName, this.labelEn, this.labelAr);
  final String wireName;
  final String labelEn;
  final String labelAr;

  String localizedLabel(bool isAr) => isAr ? labelAr : labelEn;

  static QuizDifficultyMode parse(String raw) {
    final norm = raw.trim().toLowerCase();
    for (final v in QuizDifficultyMode.values) {
      if (v.wireName == norm) return v;
    }
    return QuizDifficultyMode.medium;
  }
}

/// User question-type selection mode (Mandatory Type Control).
enum QuizTypeSelectionMode {
  singleType('single_type', 'Single Type', 'نوع واحد'),
  multiType('multi_type', 'Multiple Types', 'متعدد الأنواع'),
  comprehensive('comprehensive', 'Comprehensive (All 6)', 'شامل (الأنواع الستة)');

  const QuizTypeSelectionMode(this.wireName, this.labelEn, this.labelAr);
  final String wireName;
  final String labelEn;
  final String labelAr;

  String localizedLabel(bool isAr) => isAr ? labelAr : labelEn;

  static QuizTypeSelectionMode parse(String raw) {
    final norm = raw.trim().toLowerCase();
    for (final v in QuizTypeSelectionMode.values) {
      if (v.wireName == norm) return v;
    }
    return QuizTypeSelectionMode.comprehensive;
  }
}

/// Source scope for quiz generation.
enum QuizSourceKind {
  documents('documents', 'Documents', 'المستندات'),
  flashcards('flashcards', 'Flashcards', 'البطاقات');

  const QuizSourceKind(this.wireName, this.labelEn, this.labelAr);
  final String wireName;
  final String labelEn;
  final String labelAr;

  String localizedLabel(bool isAr) => isAr ? labelAr : labelEn;

  static QuizSourceKind parse(String raw) {
    final norm = raw.trim().toLowerCase();
    for (final v in QuizSourceKind.values) {
      if (v.wireName == norm) return v;
    }
    return QuizSourceKind.documents;
  }
}

/// Lifecycle state of a quiz attempt (Phase 3).
enum QuizAttemptStatus {
  notStarted('not_started', 'Not Started', 'لم يبدأ'),
  inProgress('in_progress', 'In Progress', 'قيد التقدم'),
  completed('completed', 'Completed', 'مكتمل'),
  abandoned('abandoned', 'Abandoned', 'متروك');

  const QuizAttemptStatus(this.wireName, this.labelEn, this.labelAr);
  final String wireName;
  final String labelEn;
  final String labelAr;

  String localizedLabel(bool isAr) => isAr ? labelAr : labelEn;

  static QuizAttemptStatus parse(String raw) {
    final norm = raw.trim().toLowerCase();
    for (final v in QuizAttemptStatus.values) {
      if (v.wireName == norm) return v;
    }
    return QuizAttemptStatus.completed;
  }
}

/// Typed exception thrown when attempting to alter a locked/completed attempt.
class QuizAttemptLockedException implements Exception {
  const QuizAttemptLockedException(this.attemptId);
  final String attemptId;

  @override
  String toString() =>
      'QuizAttemptLockedException: Completed attempt "$attemptId" is immutable.';
}

/// Persisted user configuration for generating & re-running quizzes.
class QuizSetupConfig {
  const QuizSetupConfig({
    this.selectionMode = QuizTypeSelectionMode.comprehensive,
    this.selectedTypes = const <QuizQuestionType>[
      QuizQuestionType.mcq,
      QuizQuestionType.trueFalse,
      QuizQuestionType.fillBlank,
      QuizQuestionType.matching,
      QuizQuestionType.ordering,
      QuizQuestionType.shortAnswer,
    ],
    this.difficultyMode = QuizDifficultyMode.medium,
    this.questionCount = 6,
    this.sourceKind = QuizSourceKind.documents,
    this.documentIds = const <String>[],
    this.deckId,
    this.excludeRecentlyUsed = true,
    this.useAiGeneration = false,
    this.timerSeconds = 300,
  });

  final QuizTypeSelectionMode selectionMode;
  final List<QuizQuestionType> selectedTypes;
  final QuizDifficultyMode difficultyMode;
  final int questionCount;
  final QuizSourceKind sourceKind;
  final List<String> documentIds;
  final String? deckId;
  final bool excludeRecentlyUsed;
  final bool useAiGeneration;
  final int? timerSeconds;

  /// Enforces user's chosen types strictly without silently adding unselected types.
  List<QuizQuestionType> get effectiveTypes {
    switch (selectionMode) {
      case QuizTypeSelectionMode.comprehensive:
        return QuizQuestionType.values;
      case QuizTypeSelectionMode.singleType:
        if (selectedTypes.isEmpty) {
          return const <QuizQuestionType>[QuizQuestionType.mcq];
        }
        return <QuizQuestionType>[selectedTypes.first];
      case QuizTypeSelectionMode.multiType:
        final unique = selectedTypes.toSet().toList();
        return unique;
    }
  }

  QuizSetupConfig copyWith({
    QuizTypeSelectionMode? selectionMode,
    List<QuizQuestionType>? selectedTypes,
    QuizDifficultyMode? difficultyMode,
    int? questionCount,
    QuizSourceKind? sourceKind,
    List<String>? documentIds,
    String? deckId,
    bool clearDeckId = false,
    bool? excludeRecentlyUsed,
    bool? useAiGeneration,
    int? timerSeconds,
    bool clearTimer = false,
  }) {
    return QuizSetupConfig(
      selectionMode: selectionMode ?? this.selectionMode,
      selectedTypes: selectedTypes ?? this.selectedTypes,
      difficultyMode: difficultyMode ?? this.difficultyMode,
      questionCount: questionCount ?? this.questionCount,
      sourceKind: sourceKind ?? this.sourceKind,
      documentIds: documentIds ?? this.documentIds,
      deckId: clearDeckId ? null : (deckId ?? this.deckId),
      excludeRecentlyUsed: excludeRecentlyUsed ?? this.excludeRecentlyUsed,
      useAiGeneration: useAiGeneration ?? this.useAiGeneration,
      timerSeconds: clearTimer ? null : (timerSeconds ?? this.timerSeconds),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'selection_mode': selectionMode.wireName,
        'selected_types': effectiveTypes.map((t) => t.wireName).toList(),
        'difficulty_mode': difficultyMode.wireName,
        'question_count': questionCount,
        'source_kind': sourceKind.wireName,
        'document_ids': documentIds,
        'deck_id': deckId,
        'exclude_recently_used': excludeRecentlyUsed,
        'use_ai_generation': useAiGeneration,
        'timer_seconds': timerSeconds,
      };

  static QuizSetupConfig fromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty || raw.trim() == '{}') {
      return const QuizSetupConfig();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return QuizSetupConfig.fromJson(decoded);
      }
    } catch (_) {}
    return const QuizSetupConfig();
  }

  factory QuizSetupConfig.fromJson(Map<String, dynamic> json) {
    final rawTypes = (json['selected_types'] as List?) ?? const <dynamic>[];
    final types = rawTypes
        .map((e) => QuizQuestionType.parse(e.toString()))
        .toSet()
        .toList();
    final rawDocs = (json['document_ids'] as List?) ?? const <dynamic>[];
    return QuizSetupConfig(
      selectionMode: QuizTypeSelectionMode.parse(
        (json['selection_mode'] as String?) ?? 'comprehensive',
      ),
      selectedTypes: types.isEmpty ? QuizQuestionType.values : types,
      difficultyMode: QuizDifficultyMode.parse(
        (json['difficulty_mode'] as String?) ?? 'medium',
      ),
      questionCount: (json['question_count'] as num?)?.toInt() ?? 6,
      sourceKind: QuizSourceKind.parse(
        (json['source_kind'] as String?) ?? 'documents',
      ),
      documentIds: rawDocs.map((e) => e.toString()).toList(),
      deckId: json['deck_id'] as String?,
      excludeRecentlyUsed: json['exclude_recently_used'] != false,
      useAiGeneration: json['use_ai_generation'] == true,
      timerSeconds: (json['timer_seconds'] as num?)?.toInt(),
    );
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
    this.canonicalKey = '',
    this.contentFingerprint = '',
    this.topic = 'General',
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
  final String canonicalKey;
  final String contentFingerprint;
  final String topic;
  final String? sourceDocumentId;
  final String? sourceChunkId;
  final String? sourceLocatorJson;

  QuizQuestionItem copyWith({
    String? id,
    String? quizId,
    int? orderIndex,
    QuizQuestionType? questionType,
    String? prompt,
    Map<String, Object?>? payload,
    Object? correctAnswer,
    String? explanation,
    String? difficulty,
    String? canonicalKey,
    String? contentFingerprint,
    String? topic,
    String? sourceDocumentId,
    String? sourceChunkId,
    String? sourceLocatorJson,
  }) {
    return QuizQuestionItem(
      id: id ?? this.id,
      quizId: quizId ?? this.quizId,
      orderIndex: orderIndex ?? this.orderIndex,
      questionType: questionType ?? this.questionType,
      prompt: prompt ?? this.prompt,
      payload: payload ?? this.payload,
      correctAnswer: correctAnswer ?? this.correctAnswer,
      explanation: explanation ?? this.explanation,
      difficulty: difficulty ?? this.difficulty,
      canonicalKey: canonicalKey ?? this.canonicalKey,
      contentFingerprint: contentFingerprint ?? this.contentFingerprint,
      topic: topic ?? this.topic,
      sourceDocumentId: sourceDocumentId ?? this.sourceDocumentId,
      sourceChunkId: sourceChunkId ?? this.sourceChunkId,
      sourceLocatorJson: sourceLocatorJson ?? this.sourceLocatorJson,
    );
  }
}

class InteractiveQuizItem {
  const InteractiveQuizItem({
    required this.id,
    required this.title,
    required this.difficulty,
    required this.isRemediation,
    required this.createdAt,
    this.sourceDocumentId,
    this.sourceIds = const <String>[],
    this.config = const QuizSetupConfig(),
    this.limitedSourceWarning,
    this.timerSeconds,
  });

  final String id;
  final String title;
  final String? sourceDocumentId;
  final List<String> sourceIds;
  final QuizSetupConfig config;
  final String? limitedSourceWarning;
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
    this.earnedScore,
    this.answeredAt = 0,
    this.timeSpentSeconds = 0,
    this.skipped = false,
    this.topic = 'General',
    this.sourceTitle = '',
    this.sourceLocatorJson,
  });

  final String questionId;
  final QuizQuestionType questionType;
  final Object? userAnswer;
  final Object correctAnswer;
  final bool isCorrect;
  final String explanation;
  final double? earnedScore;
  final int answeredAt;
  final int timeSpentSeconds;
  final bool skipped;
  final String topic;
  final String sourceTitle;
  final String? sourceLocatorJson;

  double get effectiveScore => earnedScore ?? (isCorrect ? 1.0 : 0.0);

  Map<String, Object?> toJson() => <String, Object?>{
        'question_id': questionId,
        'question_type': questionType.wireName,
        'user_answer': userAnswer,
        'correct_answer': correctAnswer,
        'is_correct': isCorrect,
        'earned_score': effectiveScore,
        'answered_at': answeredAt,
        'time_spent_seconds': timeSpentSeconds,
        'skipped': skipped,
        'explanation': explanation,
        'topic': topic,
        'source_title': sourceTitle,
        'source_locator_json': sourceLocatorJson,
      };

  factory GradedQuestionResult.fromJson(Map<String, dynamic> json) {
    final isCorr = json['is_correct'] == true;
    return GradedQuestionResult(
      questionId: (json['question_id'] as String?) ?? '',
      questionType: QuizQuestionType.parse(
        (json['question_type'] as String?) ?? 'mcq',
      ),
      userAnswer: json['user_answer'],
      correctAnswer: json['correct_answer'] ?? '',
      isCorrect: isCorr,
      earnedScore: (json['earned_score'] as num?)?.toDouble() ??
          (isCorr ? 1.0 : 0.0),
      answeredAt: (json['answered_at'] as num?)?.toInt() ?? 0,
      timeSpentSeconds: (json['time_spent_seconds'] as num?)?.toInt() ?? 0,
      skipped: json['skipped'] == true,
      explanation: (json['explanation'] as String?) ?? '',
      topic: (json['topic'] as String?) ?? 'General',
      sourceTitle: (json['source_title'] as String?) ?? '',
      sourceLocatorJson: json['source_locator_json'] as String?,
    );
  }
}

class QuizAttemptAnswerRecord {
  const QuizAttemptAnswerRecord({
    required this.id,
    required this.attemptId,
    required this.questionId,
    required this.questionType,
    required this.userAnswer,
    required this.correctAnswer,
    required this.isCorrect,
    required this.earnedScore,
    required this.answeredAt,
    required this.timeSpentSeconds,
    required this.skipped,
    required this.explanation,
    this.topic = 'General',
    this.sourceTitle = '',
    this.sourceLocatorJson,
  });

  final String id;
  final String attemptId;
  final String questionId;
  final QuizQuestionType questionType;
  final Object? userAnswer;
  final Object correctAnswer;
  final bool isCorrect;
  final double earnedScore;
  final int answeredAt;
  final int timeSpentSeconds;
  final bool skipped;
  final String explanation;
  final String topic;
  final String sourceTitle;
  final String? sourceLocatorJson;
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
    this.status = QuizAttemptStatus.completed,
    this.currentQuestionIndex = 0,
    this.config = const QuizSetupConfig(),
    this.isLocked = false,
    this.updatedAt = 0,
    this.quizTitle = '',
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
  final QuizAttemptStatus status;
  final int currentQuestionIndex;
  final QuizSetupConfig config;
  final bool isLocked;
  final int updatedAt;
  final String quizTitle;

  List<String> get incorrectQuestionIds => results
      .where((r) => !r.isCorrect)
      .map((r) => r.questionId)
      .toList();
}

class QuizReviewItem {
  const QuizReviewItem({
    required this.question,
    this.answer,
  });

  final QuizQuestionItem question;
  final QuizAttemptAnswerRecord? answer;
}

class QuizAttemptReviewData {
  const QuizAttemptReviewData({
    required this.quiz,
    required this.attempt,
    required this.items,
  });

  final InteractiveQuizItem quiz;
  final QuizAttemptRecord attempt;
  final List<QuizReviewItem> items;
}

class QuizPerformanceBucket {
  const QuizPerformanceBucket({
    required this.totalAnswered,
    required this.correctCount,
    required this.incorrectCount,
    required this.skippedCount,
  });

  final int totalAnswered;
  final int correctCount;
  final int incorrectCount;
  final int skippedCount;

  double get accuracyPercent =>
      totalAnswered == 0 ? 0.0 : (correctCount / totalAnswered) * 100.0;
}

class QuizTrendPoint {
  const QuizTrendPoint({
    required this.attemptId,
    required this.quizTitle,
    required this.completedAt,
    required this.scorePercent,
  });

  final String attemptId;
  final String quizTitle;
  final int completedAt;
  final double scorePercent;
}

class QuizAnalyticsSummary {
  const QuizAnalyticsSummary({
    required this.completedCount,
    required this.inProgressCount,
    required this.averageScorePercent,
    required this.bestScorePercent,
    required this.totalCorrect,
    required this.totalIncorrect,
    required this.totalSkipped,
    required this.performanceByType,
    required this.performanceByTopic,
    required this.timelineTrend,
  });

  final int completedCount;
  final int inProgressCount;
  final double averageScorePercent;
  final double bestScorePercent;
  final int totalCorrect;
  final int totalIncorrect;
  final int totalSkipped;
  final Map<QuizQuestionType, QuizPerformanceBucket> performanceByType;
  final Map<String, QuizPerformanceBucket> performanceByTopic;
  final List<QuizTrendPoint> timelineTrend;
}

class QuizGenerationOutcome {
  const QuizGenerationOutcome({
    required this.quizId,
    required this.quiz,
    required this.questions,
    this.limitedMaterialNotice,
    this.reusedCount = 0,
    this.usedAi = false,
  });

  final String quizId;
  final InteractiveQuizItem quiz;
  final List<QuizQuestionItem> questions;
  final String? limitedMaterialNotice;
  final int reusedCount;
  final bool usedAi;
}
