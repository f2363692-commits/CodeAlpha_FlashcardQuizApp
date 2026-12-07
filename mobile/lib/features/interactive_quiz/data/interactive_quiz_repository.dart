import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../domain/quiz_grader.dart';
import '../domain/quiz_models.dart';

class QuizWeaknessSummary {
  const QuizWeaknessSummary({
    required this.totalAttempts,
    required this.averageScorePercent,
    required this.weakQuestionTypes,
  });

  final int totalAttempts;
  final double averageScorePercent;
  final Map<QuizQuestionType, int> weakQuestionTypes;
}

/// Offline-First Interactive Quiz Repository (Phase 7).
///
/// CRITICAL ISOLATION GUARANTEE:
/// - Stores quizzes, questions, and attempts in `interactive_quizzes`,
///   `quiz_questions`, and `quiz_attempts` ONLY.
/// - NEVER writes to `review_logs`, `fsrs_states`, or `flashcards`.
class InteractiveQuizRepository {
  InteractiveQuizRepository(
    this._db, {
    QuizGrader? grader,
    Uuid? uuid,
  })  : _grader = grader ?? const QuizGrader(),
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final QuizGrader _grader;
  final Uuid _uuid;

  Future<String> createQuiz({
    required String title,
    required List<QuizQuestionItem> questions,
    String? sourceDocumentId,
    String difficulty = 'medium',
    int? timerSeconds,
    bool isRemediation = false,
  }) async {
    if (questions.isEmpty) {
      throw ArgumentError('Quiz must contain at least one question.');
    }
    final quizId = _uuid.v4();
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    await _db.transaction(() async {
      await _db.into(_db.interactiveQuizzes).insert(
            InteractiveQuizzesCompanion.insert(
              id: quizId,
              title: title.trim().isEmpty ? 'Interactive Quiz' : title.trim(),
              sourceDocumentId: Value(sourceDocumentId),
              difficulty: Value(difficulty),
              timerSeconds: Value(timerSeconds),
              isRemediation: Value(isRemediation),
              createdAt: nowMs,
            ),
          );

      for (var i = 0; i < questions.length; i++) {
        final q = questions[i];
        await _db.into(_db.quizQuestions).insert(
              QuizQuestionsCompanion.insert(
                id: q.id.isEmpty ? _uuid.v4() : q.id,
                quizId: quizId,
                orderIndex: i,
                questionType: q.questionType.wireName,
                prompt: q.prompt,
                payloadJson: Value(jsonEncode(q.payload)),
                correctAnswerJson: jsonEncode(q.correctAnswer),
                explanation: q.explanation,
                difficulty: Value(q.difficulty),
                sourceDocumentId: Value(q.sourceDocumentId ?? sourceDocumentId),
                sourceChunkId: Value(q.sourceChunkId),
                sourceLocatorJson: Value(q.sourceLocatorJson),
              ),
            );
      }
    });

    return quizId;
  }

  /// Generates an offline multi-type quiz directly from a local Knowledge Base
  /// document's chunks (zero network required, preserving exact source locators).
  Future<String> generateOfflineQuizFromDocument({
    required String documentId,
    String difficulty = 'medium',
    int? timerSeconds,
  }) async {
    final doc = await (_db.select(_db.documents)
          ..where((d) => d.id.equals(documentId) & d.deletedAt.isNull()))
        .getSingleOrNull();
    if (doc == null) {
      throw StateError('Document "$documentId" not found.');
    }
    final chunks = await (_db.select(_db.documentChunks)
          ..where((c) => c.documentId.equals(documentId))
          ..orderBy([(c) => OrderingTerm.asc(c.chunkIndex)])
          ..limit(6))
        .get();
    if (chunks.isEmpty) {
      throw StateError('Document "$documentId" has no extracted chunks.');
    }

    final questions = <QuizQuestionItem>[];
    for (var i = 0; i < chunks.length; i++) {
      final chunk = chunks[i];
      final sentence = chunk.rawText.trim();
      final words = sentence.split(RegExp(r'\s+')).where((w) => w.length > 3).toList();
      final keyWord = words.isNotEmpty ? words.first : 'concept';

      if (i % 3 == 0) {
        questions.add(
          QuizQuestionItem(
            id: _uuid.v4(),
            quizId: '',
            orderIndex: i,
            questionType: QuizQuestionType.trueFalse,
            prompt: 'True or False: $sentence',
            payload: const <String, Object?>{'options': ['True', 'False']},
            correctAnswer: 'True',
            explanation: 'Directly stated in ${doc.title}: "$sentence"',
            difficulty: difficulty,
            sourceDocumentId: doc.id,
            sourceChunkId: chunk.id,
            sourceLocatorJson: chunk.sourceLocatorJson,
          ),
        );
      } else if (i % 3 == 1) {
        final blanked = sentence.replaceFirst(keyWord, '___');
        questions.add(
          QuizQuestionItem(
            id: _uuid.v4(),
            quizId: '',
            orderIndex: i,
            questionType: QuizQuestionType.fillBlank,
            prompt: blanked,
            payload: const <String, Object?>{},
            correctAnswer: keyWord,
            explanation: 'Missing term "$keyWord" from ${doc.title}.',
            difficulty: difficulty,
            sourceDocumentId: doc.id,
            sourceChunkId: chunk.id,
            sourceLocatorJson: chunk.sourceLocatorJson,
          ),
        );
      } else {
        questions.add(
          QuizQuestionItem(
            id: _uuid.v4(),
            quizId: '',
            orderIndex: i,
            questionType: QuizQuestionType.shortAnswer,
            prompt: 'Summarize the main point about "$keyWord" from ${doc.title}:',
            payload: const <String, Object?>{},
            correctAnswer: sentence,
            explanation: 'Grounded in ${doc.title}: "$sentence"',
            difficulty: difficulty,
            sourceDocumentId: doc.id,
            sourceChunkId: chunk.id,
            sourceLocatorJson: chunk.sourceLocatorJson,
          ),
        );
      }
    }

    return createQuiz(
      title: '${doc.title} — Practice Quiz',
      questions: questions,
      sourceDocumentId: doc.id,
      difficulty: difficulty,
      timerSeconds: timerSeconds,
    );
  }

  /// Grades all submitted answers offline and persists the attempt into `quiz_attempts`.
  /// NEVER touches `review_logs` or `fsrs_states`.
  Future<QuizAttemptRecord> submitAttempt({
    required String quizId,
    required Map<String, Object?> userAnswersByQuestionId,
    int durationSeconds = 0,
  }) async {
    final quiz = await (_db.select(_db.interactiveQuizzes)
          ..where((q) => q.id.equals(quizId)))
        .getSingleOrNull();
    if (quiz == null) {
      throw StateError('Quiz "$quizId" not found.');
    }

    final questions = await getQuestions(quizId);
    final graded = <GradedQuestionResult>[];
    var correct = 0;
    for (final q in questions) {
      final res = _grader.grade(q, userAnswersByQuestionId[q.id]);
      if (res.isCorrect) correct += 1;
      graded.add(res);
    }

    final total = questions.length;
    final score = total == 0 ? 0.0 : (correct / total) * 100.0;
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final attemptId = _uuid.v4();

    await _db.into(_db.quizAttempts).insert(
          QuizAttemptsCompanion.insert(
            id: attemptId,
            quizId: quizId,
            startedAt: nowMs - (durationSeconds * 1000),
            completedAt: Value(nowMs),
            durationSeconds: Value(durationSeconds),
            totalQuestions: total,
            correctCount: correct,
            scorePercent: score,
            answersJson: jsonEncode(graded.map((g) => g.toJson()).toList()),
            isRemediation: Value(quiz.isRemediation),
          ),
        );

    return QuizAttemptRecord(
      id: attemptId,
      quizId: quizId,
      startedAt: nowMs - (durationSeconds * 1000),
      completedAt: nowMs,
      durationSeconds: durationSeconds,
      totalQuestions: total,
      correctCount: correct,
      scorePercent: score,
      results: graded,
      isRemediation: quiz.isRemediation,
    );
  }

  /// Creates a targeted remediation quiz containing ONLY the missed questions
  /// from a prior attempt (`isRemediation = true`).
  Future<String?> createRemediationQuizFromAttempt(
    String attemptId, {
    int? timerSeconds,
  }) async {
    final row = await (_db.select(_db.quizAttempts)
          ..where((a) => a.id.equals(attemptId)))
        .getSingleOrNull();
    if (row == null) return null;

    final attempt = _mapAttempt(row);
    final missedIds = attempt.incorrectQuestionIds.toSet();
    if (missedIds.isEmpty) return null;

    final origQuiz = await (_db.select(_db.interactiveQuizzes)
          ..where((q) => q.id.equals(attempt.quizId)))
        .getSingle();
    final origQuestions = await getQuestions(attempt.quizId);
    final remediationQuestions = origQuestions
        .where((q) => missedIds.contains(q.id))
        .map(
          (q) => QuizQuestionItem(
            id: _uuid.v4(),
            quizId: '',
            orderIndex: q.orderIndex,
            questionType: q.questionType,
            prompt: q.prompt,
            payload: q.payload,
            correctAnswer: q.correctAnswer,
            explanation: q.explanation,
            difficulty: q.difficulty,
            sourceDocumentId: q.sourceDocumentId,
            sourceChunkId: q.sourceChunkId,
            sourceLocatorJson: q.sourceLocatorJson,
          ),
        )
        .toList();

    return createQuiz(
      title: '${origQuiz.title} (Remediation)',
      questions: remediationQuestions,
      sourceDocumentId: origQuiz.sourceDocumentId,
      difficulty: origQuiz.difficulty,
      timerSeconds: timerSeconds ?? origQuiz.timerSeconds,
      isRemediation: true,
    );
  }

  Future<List<InteractiveQuizItem>> listQuizzes() async {
    final rows = await (_db.select(_db.interactiveQuizzes)
          ..orderBy([(q) => OrderingTerm.desc(q.createdAt)]))
        .get();
    return rows
        .map(
          (r) => InteractiveQuizItem(
            id: r.id,
            title: r.title,
            sourceDocumentId: r.sourceDocumentId,
            difficulty: r.difficulty,
            timerSeconds: r.timerSeconds,
            isRemediation: r.isRemediation,
            createdAt: r.createdAt,
          ),
        )
        .toList();
  }

  Future<List<QuizQuestionItem>> getQuestions(String quizId) async {
    final rows = await (_db.select(_db.quizQuestions)
          ..where((q) => q.quizId.equals(quizId))
          ..orderBy([(q) => OrderingTerm.asc(q.orderIndex)]))
        .get();
    return rows.map((r) {
      final payload =
          (jsonDecode(r.payloadJson) as Map).cast<String, Object?>();
      final correct = jsonDecode(r.correctAnswerJson) as Object;
      return QuizQuestionItem(
        id: r.id,
        quizId: r.quizId,
        orderIndex: r.orderIndex,
        questionType: QuizQuestionType.parse(r.questionType),
        prompt: r.prompt,
        payload: payload,
        correctAnswer: correct,
        explanation: r.explanation,
        difficulty: r.difficulty,
        sourceDocumentId: r.sourceDocumentId,
        sourceChunkId: r.sourceChunkId,
        sourceLocatorJson: r.sourceLocatorJson,
      );
    }).toList();
  }

  Future<List<QuizAttemptRecord>> getAttemptsForQuiz(String quizId) async {
    final rows = await (_db.select(_db.quizAttempts)
          ..where((a) => a.quizId.equals(quizId))
          ..orderBy([(a) => OrderingTerm.desc(a.startedAt)]))
        .get();
    return rows.map(_mapAttempt).toList();
  }

  /// Read-only quiz analytics for AI Study Assistant recommendations (never modifies FSRS-5).
  Future<QuizWeaknessSummary> getWeaknessSummary() async {
    final rows = await _db.select(_db.quizAttempts).get();
    if (rows.isEmpty) {
      return const QuizWeaknessSummary(
        totalAttempts: 0,
        averageScorePercent: 0.0,
        weakQuestionTypes: <QuizQuestionType, int>{},
      );
    }
    var sumScore = 0.0;
    final missesByType = <QuizQuestionType, int>{};
    for (final row in rows) {
      final a = _mapAttempt(row);
      sumScore += a.scorePercent;
      for (final r in a.results) {
        if (!r.isCorrect) {
          missesByType[r.questionType] = (missesByType[r.questionType] ?? 0) + 1;
        }
      }
    }
    return QuizWeaknessSummary(
      totalAttempts: rows.length,
      averageScorePercent: sumScore / rows.length,
      weakQuestionTypes: missesByType,
    );
  }

  QuizAttemptRecord _mapAttempt(QuizAttempt row) {
    final list = (jsonDecode(row.answersJson) as List<dynamic>)
        .cast<Map<String, dynamic>>();
    return QuizAttemptRecord(
      id: row.id,
      quizId: row.quizId,
      startedAt: row.startedAt,
      completedAt: row.completedAt,
      durationSeconds: row.durationSeconds,
      totalQuestions: row.totalQuestions,
      correctCount: row.correctCount,
      scorePercent: row.scorePercent,
      results: list.map(GradedQuestionResult.fromJson).toList(),
      isRemediation: row.isRemediation,
    );
  }
}
