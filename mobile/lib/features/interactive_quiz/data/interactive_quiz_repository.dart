import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../ai_gateway/data/secure_ai_gateway_client.dart';
import '../domain/quiz_grader.dart';
import '../domain/quiz_models.dart';
import '../domain/quiz_question_fingerprint.dart';
import 'quiz_generation_service.dart';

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

/// Offline-First Interactive Quiz Repository (Phase 7 + Smart Variation & Attempt Persistence).
///
/// CRITICAL ISOLATION GUARANTEE:
/// - Stores quizzes, questions, attempt lifecycles, independent answers, and
///   question exposures strictly in `interactive_quizzes`, `quiz_questions`,
///   `quiz_attempts`, `quiz_attempt_answers`, and `quiz_question_exposures`.
/// - NEVER writes to `review_logs`, `fsrs_states`, or `flashcards`.
class InteractiveQuizRepository {
  InteractiveQuizRepository(
    this._db, {
    QuizGrader? grader,
    QuizQuestionFingerprint? fingerprinter,
    SecureAiGatewayClient? gatewayClient,
    math.Random? random,
    Uuid? uuid,
  })  : _grader = grader ?? const QuizGrader(),
        _fingerprinter = fingerprinter ?? const QuizQuestionFingerprint(),
        _gateway = gatewayClient,
        _random = random ?? math.Random(),
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final QuizGrader _grader;
  final QuizQuestionFingerprint _fingerprinter;
  final SecureAiGatewayClient? _gateway;
  final math.Random _random;
  final Uuid _uuid;

  Future<String> createQuiz({
    required String title,
    required List<QuizQuestionItem> questions,
    String? sourceDocumentId,
    List<String> sourceIds = const <String>[],
    QuizSetupConfig config = const QuizSetupConfig(),
    String? limitedSourceWarning,
    String difficulty = 'medium',
    int? timerSeconds,
    bool isRemediation = false,
  }) async {
    if (questions.isEmpty) {
      throw ArgumentError('Quiz must contain at least one question.');
    }
    final quizId = _uuid.v4();
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final effectiveSourceIds = sourceIds.isNotEmpty
        ? sourceIds
        : (sourceDocumentId != null ? <String>[sourceDocumentId] : const <String>[]);

    await _db.transaction(() async {
      await _db.into(_db.interactiveQuizzes).insert(
            InteractiveQuizzesCompanion.insert(
              id: quizId,
              title: title.trim().isEmpty ? 'Interactive Quiz' : title.trim(),
              sourceDocumentId: Value(sourceDocumentId),
              sourceIdsJson: Value(jsonEncode(effectiveSourceIds)),
              quizConfigJson: Value(jsonEncode(config.toJson())),
              limitedSourceWarning: Value(limitedSourceWarning),
              difficulty: Value(difficulty),
              timerSeconds: Value(timerSeconds),
              isRemediation: Value(isRemediation),
              createdAt: nowMs,
            ),
          );

      for (var i = 0; i < questions.length; i++) {
        final q = questions[i];
        final fp = q.contentFingerprint.isNotEmpty
            ? q.contentFingerprint
            : _fingerprinter.computeFingerprint(
                questionType: q.questionType,
                coreConceptText: q.prompt,
                canonicalAnswer: q.correctAnswer,
                sourceItemId: q.sourceChunkId ?? q.sourceDocumentId,
              );
        final cKey = q.canonicalKey.isNotEmpty
            ? q.canonicalKey
            : 'custom:${q.id.isEmpty ? i : q.id}:${q.questionType.wireName}';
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
                canonicalKey: Value(cKey),
                contentFingerprint: Value(fp),
                topic: Value(q.topic),
                sourceDocumentId: Value(q.sourceDocumentId ?? sourceDocumentId),
                sourceChunkId: Value(q.sourceChunkId),
                sourceLocatorJson: Value(q.sourceLocatorJson),
              ),
            );
      }
    });

    return quizId;
  }

  /// Full configurable quiz generator enforcing user type selection, difficulty,
  /// deduplication, balanced ordering, and transparent limited-source warnings.
  Future<QuizGenerationOutcome> generateConfiguredQuiz(
    QuizSetupConfig config, {
    bool isArabicUi = false,
    math.Random? randomOverride,
  }) async {
    final generator = QuizGenerationService(
      _db,
      gatewayClient: _gateway,
      fingerprinter: _fingerprinter,
      random: randomOverride ?? _random,
      uuid: _uuid,
    );
    final bundle = await generator.generateBundle(
      config,
      isArabicUi: isArabicUi,
    );

    final primaryDocId = config.sourceKind == QuizSourceKind.documents &&
            bundle.sourceIds.isNotEmpty
        ? bundle.sourceIds.first
        : null;

    final quizId = await createQuiz(
      title: bundle.title,
      questions: bundle.questions,
      sourceDocumentId: primaryDocId,
      sourceIds: bundle.sourceIds,
      config: config,
      limitedSourceWarning: bundle.limitedMaterialNotice,
      difficulty: config.difficultyMode.wireName,
      timerSeconds: config.timerSeconds,
    );

    final createdQuiz = await getQuizById(quizId);
    final storedQuestions = await getQuestions(quizId);
    return QuizGenerationOutcome(
      quizId: quizId,
      quiz: createdQuiz!,
      questions: storedQuestions,
      limitedMaterialNotice: bundle.limitedMaterialNotice,
      reusedCount: bundle.reusedCount,
      usedAi: bundle.usedAi,
    );
  }

  /// Retakes a quiz using a fresh non-repeating question & option variation from
  /// the original source configuration (without overwriting prior attempts).
  Future<QuizGenerationOutcome> createVariedRetakeQuiz(
    String quizId, {
    bool isArabicUi = false,
  }) async {
    final existing = await getQuizById(quizId);
    if (existing == null) {
      throw StateError('Quiz "$quizId" not found.');
    }
    if (existing.config.documentIds.isNotEmpty ||
        existing.sourceDocumentId != null ||
        existing.config.sourceKind == QuizSourceKind.flashcards) {
      final effectiveConfig = existing.config.documentIds.isEmpty &&
              existing.sourceDocumentId != null
          ? existing.config.copyWith(
              sourceKind: QuizSourceKind.documents,
              documentIds: <String>[existing.sourceDocumentId!],
              excludeRecentlyUsed: true,
            )
          : existing.config.copyWith(excludeRecentlyUsed: true);
      try {
        return await generateConfiguredQuiz(
          effectiveConfig,
          isArabicUi: isArabicUi,
        );
      } catch (_) {
        // Fallback cleanly to reshuffling stored questions if source docs were deleted.
      }
    }

    final existingQuestions = await getQuestions(quizId);
    final reshuffled = List<QuizQuestionItem>.from(existingQuestions)
      ..shuffle(_random);
    final varied = <QuizQuestionItem>[
      for (var i = 0; i < reshuffled.length; i++)
        _shuffleQuestionOptionsOnly(reshuffled[i], i),
    ];

    final newQuizId = await createQuiz(
      title: existing.title,
      questions: varied,
      sourceDocumentId: existing.sourceDocumentId,
      sourceIds: existing.sourceIds,
      config: existing.config,
      difficulty: existing.difficulty,
      timerSeconds: existing.timerSeconds,
      isRemediation: existing.isRemediation,
    );
    final created = await getQuizById(newQuizId);
    final savedQuestions = await getQuestions(newQuizId);
    return QuizGenerationOutcome(
      quizId: newQuizId,
      quiz: created!,
      questions: savedQuestions,
    );
  }

  QuizQuestionItem _shuffleQuestionOptionsOnly(
    QuizQuestionItem item,
    int orderIndex,
  ) {
    final payload = Map<String, Object?>.from(item.payload);
    if (item.questionType == QuizQuestionType.mcq &&
        payload['options'] is List) {
      final opts = (payload['options'] as List).map((e) => e.toString()).toList()
        ..shuffle(_random);
      payload['options'] = opts;
    } else if (item.questionType == QuizQuestionType.matching &&
        payload['right'] is List) {
      final rights = (payload['right'] as List).map((e) => e.toString()).toList()
        ..shuffle(_random);
      payload['right'] = rights;
    } else if (item.questionType == QuizQuestionType.ordering &&
        payload['items'] is List) {
      final items = (payload['items'] as List).map((e) => e.toString()).toList()
        ..shuffle(_random);
      payload['items'] = items;
    }
    return item.copyWith(
      id: _uuid.v4(),
      quizId: '',
      orderIndex: orderIndex,
      payload: payload,
    );
  }

  /// Backward-compatible offline document quiz generator (now delegates through
  /// deduplicating generation while honoring existing single-doc defaults).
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
    final allChunks = await (_db.select(_db.documentChunks)
          ..where((c) => c.documentId.equals(documentId))
          ..orderBy([(c) => OrderingTerm.asc(c.chunkIndex)]))
        .get();
    final chunks =
        allChunks.where((c) => c.extractionConfidence >= 0.45).toList();
    if (chunks.isEmpty) {
      throw StateError(
        allChunks.isEmpty
            ? 'Document "$documentId" has no extracted chunks.'
            : 'Document "$documentId" contains only quarantined/unreadable units and cannot generate quiz questions yet.',
      );
    }

    final config = QuizSetupConfig(
      selectionMode: QuizTypeSelectionMode.multiType,
      selectedTypes: const <QuizQuestionType>[
        QuizQuestionType.trueFalse,
        QuizQuestionType.fillBlank,
        QuizQuestionType.shortAnswer,
        QuizQuestionType.mcq,
      ],
      difficultyMode: QuizDifficultyMode.parse(difficulty),
      questionCount: math.min(6, math.max(chunks.length, 3)),
      sourceKind: QuizSourceKind.documents,
      documentIds: <String>[documentId],
      timerSeconds: timerSeconds,
    );
    final outcome = await generateConfiguredQuiz(config);
    return outcome.quizId;
  }

  /// Starts a persisted quiz attempt (`not_started` or `in_progress`) so every
  /// answer is saved immediately and survives Force Stop / app restart.
  Future<QuizAttemptRecord> startAttempt(
    String quizId, {
    QuizSetupConfig? configOverride,
    QuizAttemptStatus initialStatus = QuizAttemptStatus.notStarted,
  }) async {
    final quiz = await getQuizById(quizId);
    if (quiz == null) {
      throw StateError('Quiz "$quizId" not found.');
    }
    final questions = await getQuestions(quizId);
    final attemptId = _uuid.v4();
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final cfg = configOverride ?? quiz.config;

    await _db.into(_db.quizAttempts).insert(
          QuizAttemptsCompanion.insert(
            id: attemptId,
            quizId: quizId,
            startedAt: nowMs,
            completedAt: const Value(null),
            durationSeconds: const Value(0),
            totalQuestions: questions.length,
            correctCount: 0,
            scorePercent: 0.0,
            answersJson: '[]',
            status: Value(initialStatus.wireName),
            currentQuestionIndex: const Value(0),
            quizConfigJson: Value(jsonEncode(cfg.toJson())),
            isLocked: const Value(false),
            updatedAt: Value(nowMs),
            isRemediation: Value(quiz.isRemediation),
          ),
        );

    return (await getAttemptById(attemptId))!;
  }

  /// Saves a single question's answer (or skip) immediately in SQLite and updates
  /// attempt progress + cross-attempt question exposure history.
  /// Strictly rejects modifications to locked/completed attempts.
  Future<QuizAttemptAnswerRecord> saveQuestionAnswer({
    required String attemptId,
    required String questionId,
    required Object? userAnswer,
    int timeSpentSeconds = 0,
    bool skipped = false,
    int? currentQuestionIndex,
  }) async {
    final attRow = await (_db.select(_db.quizAttempts)
          ..where((a) => a.id.equals(attemptId)))
        .getSingleOrNull();
    if (attRow == null) {
      throw StateError('Quiz attempt "$attemptId" not found.');
    }
    if (attRow.isLocked || attRow.status == QuizAttemptStatus.completed.wireName) {
      throw QuizAttemptLockedException(attemptId);
    }

    final qRow = await (_db.select(_db.quizQuestions)
          ..where((q) => q.id.equals(questionId) & q.quizId.equals(attRow.quizId)))
        .getSingleOrNull();
    if (qRow == null) {
      throw StateError('Question "$questionId" not found in quiz "${attRow.quizId}".');
    }

    final question = _mapQuestion(qRow);
    final sourceTitle = await _resolveSourceTitle(question.sourceDocumentId);
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final graded = _grader.grade(
      question,
      userAnswer,
      skipped: skipped,
      answeredAt: nowMs,
      timeSpentSeconds: timeSpentSeconds,
      sourceTitle: sourceTitle,
    );

    final ansId = '${attemptId}_$questionId';
    await _db.transaction(() async {
      await _db.into(_db.quizAttemptAnswers).insert(
            QuizAttemptAnswersCompanion.insert(
              id: ansId,
              attemptId: attemptId,
              questionId: questionId,
              questionType: question.questionType.wireName,
              userAnswerJson: Value(userAnswer == null ? null : jsonEncode(userAnswer)),
              correctAnswerJson: jsonEncode(question.correctAnswer),
              isCorrect: Value(graded.isCorrect),
              earnedScore: Value(graded.effectiveScore),
              answeredAt: nowMs,
              timeSpentSeconds: Value(timeSpentSeconds),
              skipped: Value(graded.skipped),
              explanation: Value(question.explanation),
              topic: Value(question.topic),
              sourceTitle: Value(sourceTitle),
              sourceLocatorJson: Value(question.sourceLocatorJson),
            ),
            mode: InsertMode.insertOrReplace,
          );

      final savedAnswers = await getSavedAnswersForAttempt(attemptId);
      final correctCount = savedAnswers.where((a) => a.isCorrect).length;
      final scorePercent = attRow.totalQuestions == 0
          ? 0.0
          : (correctCount / attRow.totalQuestions) * 100.0;

      await (_db.update(_db.quizAttempts)..where((a) => a.id.equals(attemptId)))
          .write(
        QuizAttemptsCompanion(
          status: Value(QuizAttemptStatus.inProgress.wireName),
          currentQuestionIndex: Value(
            currentQuestionIndex ?? attRow.currentQuestionIndex,
          ),
          correctCount: Value(correctCount),
          scorePercent: Value(scorePercent),
          updatedAt: Value(nowMs),
        ),
      );

      await _upsertExposure(
        question: question,
        isCorrect: graded.isCorrect,
        seenAt: nowMs,
      );
    });

    return QuizAttemptAnswerRecord(
      id: ansId,
      attemptId: attemptId,
      questionId: questionId,
      questionType: question.questionType,
      userAnswer: userAnswer,
      correctAnswer: question.correctAnswer,
      isCorrect: graded.isCorrect,
      earnedScore: graded.effectiveScore,
      answeredAt: nowMs,
      timeSpentSeconds: timeSpentSeconds,
      skipped: graded.skipped,
      explanation: question.explanation,
      topic: question.topic,
      sourceTitle: sourceTitle,
      sourceLocatorJson: question.sourceLocatorJson,
    );
  }

  /// Persists navigation index & elapsed timer state without grading, so Force
  /// Stop resumes on the exact active question and elapsed clock.
  Future<void> updateAttemptProgress({
    required String attemptId,
    int? currentQuestionIndex,
    int? durationSeconds,
  }) async {
    final attRow = await (_db.select(_db.quizAttempts)
          ..where((a) => a.id.equals(attemptId)))
        .getSingleOrNull();
    if (attRow == null) return;
    if (attRow.isLocked || attRow.status == QuizAttemptStatus.completed.wireName) {
      throw QuizAttemptLockedException(attemptId);
    }
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final nextStatus = attRow.status == QuizAttemptStatus.notStarted.wireName
        ? QuizAttemptStatus.inProgress.wireName
        : attRow.status;
    await (_db.update(_db.quizAttempts)..where((a) => a.id.equals(attemptId)))
        .write(
      QuizAttemptsCompanion(
        status: Value(nextStatus),
        currentQuestionIndex: Value(
          currentQuestionIndex ?? attRow.currentQuestionIndex,
        ),
        durationSeconds: Value(durationSeconds ?? attRow.durationSeconds),
        updatedAt: Value(nowMs),
      ),
    );
  }

  /// Finalizes and locks an active attempt permanently (`status = 'completed'`,
  /// `isLocked = true`). Any unanswered question is recorded cleanly as skipped.
  Future<QuizAttemptRecord> completeAttempt(
    String attemptId, {
    int? durationSeconds,
  }) async {
    final attRow = await (_db.select(_db.quizAttempts)
          ..where((a) => a.id.equals(attemptId)))
        .getSingleOrNull();
    if (attRow == null) {
      throw StateError('Quiz attempt "$attemptId" not found.');
    }
    if (attRow.isLocked || attRow.status == QuizAttemptStatus.completed.wireName) {
      throw QuizAttemptLockedException(attemptId);
    }

    final questions = await getQuestions(attRow.quizId);
    final existingAnswers = await getSavedAnswersForAttempt(attemptId);
    final byQuestionId = <String, QuizAttemptAnswerRecord>{
      for (final a in existingAnswers) a.questionId: a,
    };
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    final finalResults = <GradedQuestionResult>[];
    var correct = 0;

    await _db.transaction(() async {
      for (final q in questions) {
        final saved = byQuestionId[q.id];
        if (saved != null) {
          if (saved.isCorrect) correct += 1;
          finalResults.add(
            GradedQuestionResult(
              questionId: q.id,
              questionType: q.questionType,
              userAnswer: saved.userAnswer,
              correctAnswer: q.correctAnswer,
              isCorrect: saved.isCorrect,
              explanation: saved.explanation,
              earnedScore: saved.earnedScore,
              answeredAt: saved.answeredAt,
              timeSpentSeconds: saved.timeSpentSeconds,
              skipped: saved.skipped,
              topic: saved.topic,
              sourceTitle: saved.sourceTitle,
              sourceLocatorJson: saved.sourceLocatorJson,
            ),
          );
        } else {
          final sourceTitle = await _resolveSourceTitle(q.sourceDocumentId);
          final skippedRes = _grader.grade(
            q,
            null,
            skipped: true,
            answeredAt: nowMs,
            timeSpentSeconds: 0,
            sourceTitle: sourceTitle,
          );
          await _db.into(_db.quizAttemptAnswers).insert(
                QuizAttemptAnswersCompanion.insert(
                  id: '${attemptId}_${q.id}',
                  attemptId: attemptId,
                  questionId: q.id,
                  questionType: q.questionType.wireName,
                  userAnswerJson: const Value(null),
                  correctAnswerJson: jsonEncode(q.correctAnswer),
                  isCorrect: const Value(false),
                  earnedScore: const Value(0.0),
                  answeredAt: nowMs,
                  timeSpentSeconds: const Value(0),
                  skipped: const Value(true),
                  explanation: Value(q.explanation),
                  topic: Value(q.topic),
                  sourceTitle: Value(sourceTitle),
                  sourceLocatorJson: Value(q.sourceLocatorJson),
                ),
                mode: InsertMode.insertOrReplace,
              );
          await _upsertExposure(question: q, isCorrect: false, seenAt: nowMs);
          finalResults.add(skippedRes);
        }
      }

      final total = questions.length;
      final score = total == 0 ? 0.0 : (correct / total) * 100.0;
      await (_db.update(_db.quizAttempts)..where((a) => a.id.equals(attemptId)))
          .write(
        QuizAttemptsCompanion(
          completedAt: Value(nowMs),
          durationSeconds: Value(durationSeconds ?? attRow.durationSeconds),
          totalQuestions: Value(total),
          correctCount: Value(correct),
          scorePercent: Value(score),
          answersJson: Value(
            jsonEncode(finalResults.map((r) => r.toJson()).toList()),
          ),
          status: Value(QuizAttemptStatus.completed.wireName),
          isLocked: const Value(true),
          updatedAt: Value(nowMs),
        ),
      );
    });

    return (await getAttemptById(attemptId))!;
  }

  Future<void> abandonAttempt(
    String attemptId, {
    int? durationSeconds,
  }) async {
    final attRow = await (_db.select(_db.quizAttempts)
          ..where((a) => a.id.equals(attemptId)))
        .getSingleOrNull();
    if (attRow == null) return;
    if (attRow.isLocked || attRow.status == QuizAttemptStatus.completed.wireName) {
      throw QuizAttemptLockedException(attemptId);
    }
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await (_db.update(_db.quizAttempts)..where((a) => a.id.equals(attemptId)))
        .write(
      QuizAttemptsCompanion(
        status: Value(QuizAttemptStatus.abandoned.wireName),
        durationSeconds: Value(durationSeconds ?? attRow.durationSeconds),
        updatedAt: Value(nowMs),
      ),
    );
  }

  /// Grades all submitted answers offline and persists the attempt into
  /// `quiz_attempts` + independent `quiz_attempt_answers` + exposures.
  /// NEVER touches `review_logs` or `fsrs_states`.
  Future<QuizAttemptRecord> submitAttempt({
    required String quizId,
    required Map<String, Object?> userAnswersByQuestionId,
    int durationSeconds = 0,
    String? existingAttemptId,
  }) async {
    final attempt = existingAttemptId != null
        ? (await getAttemptById(existingAttemptId)) ??
            await startAttempt(quizId)
        : await startAttempt(quizId);

    if (attempt.isLocked || attempt.status == QuizAttemptStatus.completed) {
      throw QuizAttemptLockedException(attempt.id);
    }

    final questions = await getQuestions(quizId);
    for (var i = 0; i < questions.length; i++) {
      final q = questions[i];
      final hasEntry = userAnswersByQuestionId.containsKey(q.id);
      final ans = userAnswersByQuestionId[q.id];
      final isSkipped = !hasEntry ||
          ans == null ||
          (ans is String && ans.trim().isEmpty);
      await saveQuestionAnswer(
        attemptId: attempt.id,
        questionId: q.id,
        userAnswer: ans,
        skipped: isSkipped,
        currentQuestionIndex: i,
      );
    }
    return completeAttempt(attempt.id, durationSeconds: durationSeconds);
  }

  /// Creates a targeted remediation quiz containing ONLY the missed questions
  /// from a prior attempt (`isRemediation = true`).
  Future<String?> createRemediationQuizFromAttempt(
    String attemptId, {
    int? timerSeconds,
  }) async {
    final attempt = await getAttemptById(attemptId);
    if (attempt == null) return null;

    final missedIds = attempt.incorrectQuestionIds.toSet();
    if (missedIds.isEmpty) return null;

    final origQuiz = await getQuizById(attempt.quizId);
    if (origQuiz == null) return null;
    final origQuestions = await getQuestions(attempt.quizId);
    final remediationQuestions = origQuestions
        .where((q) => missedIds.contains(q.id))
        .map(
          (q) => q.copyWith(
            id: _uuid.v4(),
            quizId: '',
          ),
        )
        .toList();

    return createQuiz(
      title: '${origQuiz.title} (Remediation)',
      questions: remediationQuestions,
      sourceDocumentId: origQuiz.sourceDocumentId,
      sourceIds: origQuiz.sourceIds,
      config: origQuiz.config,
      difficulty: origQuiz.difficulty,
      timerSeconds: timerSeconds ?? origQuiz.timerSeconds,
      isRemediation: true,
    );
  }

  Future<InteractiveQuizItem?> getQuizById(String quizId) async {
    final r = await (_db.select(_db.interactiveQuizzes)
          ..where((q) => q.id.equals(quizId)))
        .getSingleOrNull();
    return r == null ? null : _mapQuiz(r);
  }

  Future<List<InteractiveQuizItem>> listQuizzes() async {
    final rows = await (_db.select(_db.interactiveQuizzes)
          ..orderBy([(q) => OrderingTerm.desc(q.createdAt)]))
        .get();
    return rows.map(_mapQuiz).toList();
  }

  Future<List<QuizQuestionItem>> getQuestions(String quizId) async {
    final rows = await (_db.select(_db.quizQuestions)
          ..where((q) => q.quizId.equals(quizId))
          ..orderBy([(q) => OrderingTerm.asc(q.orderIndex)]))
        .get();
    return rows.map(_mapQuestion).toList();
  }

  Future<QuizAttemptRecord?> getAttemptById(String attemptId) async {
    final row = await (_db.select(_db.quizAttempts)
          ..where((a) => a.id.equals(attemptId)))
        .getSingleOrNull();
    if (row == null) return null;
    final quiz = await getQuizById(row.quizId);
    final savedAnswers = await getSavedAnswersForAttempt(attemptId);
    return _mapAttempt(row, quizTitle: quiz?.title ?? '', savedAnswers: savedAnswers);
  }

  Future<List<QuizAttemptRecord>> getAttemptsForQuiz(String quizId) async {
    final rows = await (_db.select(_db.quizAttempts)
          ..where((a) => a.quizId.equals(quizId))
          ..orderBy([(a) => OrderingTerm.desc(a.startedAt)]))
        .get();
    final quiz = await getQuizById(quizId);
    final out = <QuizAttemptRecord>[];
    for (final row in rows) {
      final saved = await getSavedAnswersForAttempt(row.id);
      out.add(_mapAttempt(row, quizTitle: quiz?.title ?? '', savedAnswers: saved));
    }
    return out;
  }

  Future<List<QuizAttemptAnswerRecord>> getSavedAnswersForAttempt(
    String attemptId,
  ) async {
    final rows = await (_db.select(_db.quizAttemptAnswers)
          ..where((a) => a.attemptId.equals(attemptId))
          ..orderBy([(a) => OrderingTerm.asc(a.answeredAt)]))
        .get();
    return rows.map(_mapAnswer).toList();
  }

  Future<QuizAttemptRecord?> getLatestResumableAttempt() async {
    final row = await (_db.select(_db.quizAttempts)
          ..where(
            (a) =>
                a.isLocked.equals(false) &
                a.status.isIn(
                  <String>[
                    QuizAttemptStatus.inProgress.wireName,
                    QuizAttemptStatus.notStarted.wireName,
                  ],
                ),
          )
          ..orderBy([(a) => OrderingTerm.desc(a.updatedAt)])
          ..limit(1))
        .getSingleOrNull();
    if (row == null) return null;
    return getAttemptById(row.id);
  }

  Future<List<QuizAttemptRecord>> listAttemptHistory({
    QuizAttemptStatus? statusFilter,
  }) async {
    final quizzes = await listQuizzes();
    final titleByQuizId = <String, String>{for (final q in quizzes) q.id: q.title};

    final query = _db.select(_db.quizAttempts)
      ..orderBy([(a) => OrderingTerm.desc(a.startedAt)]);
    if (statusFilter != null) {
      query.where((a) => a.status.equals(statusFilter.wireName));
    }
    final rows = await query.get();
    final out = <QuizAttemptRecord>[];
    for (final row in rows) {
      final saved = await getSavedAnswersForAttempt(row.id);
      out.add(
        _mapAttempt(
          row,
          quizTitle: titleByQuizId[row.quizId] ?? '',
          savedAnswers: saved,
        ),
      );
    }
    return out;
  }

  Future<QuizAttemptReviewData?> getAttemptReview(String attemptId) async {
    final attempt = await getAttemptById(attemptId);
    if (attempt == null) return null;
    final quiz = await getQuizById(attempt.quizId);
    if (quiz == null) return null;
    final questions = await getQuestions(quiz.id);
    final answers = await getSavedAnswersForAttempt(attemptId);
    final ansByQ = <String, QuizAttemptAnswerRecord>{
      for (final a in answers) a.questionId: a,
    };
    return QuizAttemptReviewData(
      quiz: quiz,
      attempt: attempt,
      items: <QuizReviewItem>[
        for (final q in questions) QuizReviewItem(question: q, answer: ansByQ[q.id]),
      ],
    );
  }

  /// Complete isolated Quiz Analytics strictly built from `quiz_attempts` &
  /// `quiz_attempt_answers` (NEVER touches `fsrs_states` or `review_logs`).
  Future<QuizAnalyticsSummary> getAnalyticsSummary() async {
    final allAttempts = await (_db.select(_db.quizAttempts)
          ..orderBy([(a) => OrderingTerm.asc(a.startedAt)]))
        .get();
    final completed = allAttempts
        .where((a) => a.status == QuizAttemptStatus.completed.wireName)
        .toList();
    final inProgressCount = allAttempts
        .where(
          (a) =>
              a.status == QuizAttemptStatus.inProgress.wireName ||
              a.status == QuizAttemptStatus.notStarted.wireName,
        )
        .length;

    if (completed.isEmpty) {
      return QuizAnalyticsSummary(
        completedCount: 0,
        inProgressCount: inProgressCount,
        averageScorePercent: 0.0,
        bestScorePercent: 0.0,
        totalCorrect: 0,
        totalIncorrect: 0,
        totalSkipped: 0,
        performanceByType: const <QuizQuestionType, QuizPerformanceBucket>{},
        performanceByTopic: const <String, QuizPerformanceBucket>{},
        timelineTrend: const <QuizTrendPoint>[],
      );
    }

    final quizzes = await listQuizzes();
    final titleByQuizId = <String, String>{for (final q in quizzes) q.id: q.title};

    var scoreSum = 0.0;
    var bestScore = 0.0;
    final trend = <QuizTrendPoint>[];
    final completedIds = <String>[];

    for (final a in completed) {
      completedIds.add(a.id);
      scoreSum += a.scorePercent;
      if (a.scorePercent > bestScore) bestScore = a.scorePercent;
      trend.add(
        QuizTrendPoint(
          attemptId: a.id,
          quizTitle: titleByQuizId[a.quizId] ?? 'Quiz',
          completedAt: a.completedAt ?? a.startedAt,
          scorePercent: a.scorePercent,
        ),
      );
    }

    final ansRows = await (_db.select(_db.quizAttemptAnswers)
          ..where((r) => r.attemptId.isIn(completedIds)))
        .get();

    var totalCorrect = 0;
    var totalIncorrect = 0;
    var totalSkipped = 0;
    final typeCounters = <QuizQuestionType, _MutableBucket>{};
    final topicCounters = <String, _MutableBucket>{};

    for (final ans in ansRows) {
      final qType = QuizQuestionType.parse(ans.questionType);
      final topic = ans.topic.trim().isEmpty ? 'General' : ans.topic.trim();
      final tBucket = typeCounters.putIfAbsent(qType, _MutableBucket.new);
      final topicBucket = topicCounters.putIfAbsent(topic, _MutableBucket.new);

      tBucket.total++;
      topicBucket.total++;
      if (ans.skipped) {
        totalSkipped++;
        tBucket.skipped++;
        topicBucket.skipped++;
      }
      if (ans.isCorrect) {
        totalCorrect++;
        tBucket.correct++;
        topicBucket.correct++;
      } else {
        totalIncorrect++;
        tBucket.incorrect++;
        topicBucket.incorrect++;
      }
    }

    return QuizAnalyticsSummary(
      completedCount: completed.length,
      inProgressCount: inProgressCount,
      averageScorePercent: scoreSum / completed.length,
      bestScorePercent: bestScore,
      totalCorrect: totalCorrect,
      totalIncorrect: totalIncorrect,
      totalSkipped: totalSkipped,
      performanceByType: <QuizQuestionType, QuizPerformanceBucket>{
        for (final e in typeCounters.entries) e.key: e.value.freeze(),
      },
      performanceByTopic: <String, QuizPerformanceBucket>{
        for (final e in topicCounters.entries) e.key: e.value.freeze(),
      },
      timelineTrend: trend,
    );
  }

  /// Read-only quiz analytics for AI Study Assistant recommendations (never modifies FSRS-5).
  Future<QuizWeaknessSummary> getWeaknessSummary() async {
    final rows = await (_db.select(_db.quizAttempts)
          ..where((a) => a.status.equals(QuizAttemptStatus.completed.wireName)))
        .get();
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
      final saved = await getSavedAnswersForAttempt(row.id);
      final a = _mapAttempt(row, savedAnswers: saved);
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

  Future<void> _upsertExposure({
    required QuizQuestionItem question,
    required bool isCorrect,
    required int seenAt,
  }) async {
    final fp = question.contentFingerprint.isNotEmpty
        ? question.contentFingerprint
        : _fingerprinter.computeFingerprint(
            questionType: question.questionType,
            coreConceptText: question.prompt,
            canonicalAnswer: question.correctAnswer,
            sourceItemId: question.sourceChunkId ?? question.sourceDocumentId,
          );
    final existing = await (_db.select(_db.quizQuestionExposures)
          ..where((e) => e.contentFingerprint.equals(fp)))
        .getSingleOrNull();
    if (existing == null) {
      await _db.into(_db.quizQuestionExposures).insert(
            QuizQuestionExposuresCompanion.insert(
              id: _uuid.v4(),
              canonicalKey: question.canonicalKey,
              contentFingerprint: fp,
              questionType: question.questionType.wireName,
              sourceId: Value(question.sourceDocumentId),
              topic: Value(question.topic),
              lastSeenAt: seenAt,
              seenCount: const Value(1),
              correctCount: Value(isCorrect ? 1 : 0),
              wrongCount: Value(isCorrect ? 0 : 1),
            ),
          );
    } else {
      await (_db.update(_db.quizQuestionExposures)
            ..where((e) => e.id.equals(existing.id)))
          .write(
        QuizQuestionExposuresCompanion(
          lastSeenAt: Value(seenAt),
          seenCount: Value(existing.seenCount + 1),
          correctCount: Value(existing.correctCount + (isCorrect ? 1 : 0)),
          wrongCount: Value(existing.wrongCount + (isCorrect ? 0 : 1)),
        ),
      );
    }
  }

  Future<String> _resolveSourceTitle(String? docId) async {
    if (docId == null || docId.isEmpty) return '';
    final d = await (_db.select(_db.documents)
          ..where((doc) => doc.id.equals(docId)))
        .getSingleOrNull();
    return d?.title ?? '';
  }

  InteractiveQuizItem _mapQuiz(InteractiveQuizze r) {
    var sourceIds = const <String>[];
    try {
      final decoded = jsonDecode(r.sourceIdsJson);
      if (decoded is List) {
        sourceIds = decoded.map((e) => e.toString()).toList();
      }
    } catch (_) {}
    return InteractiveQuizItem(
      id: r.id,
      title: r.title,
      sourceDocumentId: r.sourceDocumentId,
      sourceIds: sourceIds,
      config: QuizSetupConfig.fromJsonString(r.quizConfigJson),
      limitedSourceWarning: r.limitedSourceWarning,
      difficulty: r.difficulty,
      timerSeconds: r.timerSeconds,
      isRemediation: r.isRemediation,
      createdAt: r.createdAt,
    );
  }

  QuizQuestionItem _mapQuestion(QuizQuestion r) {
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
      canonicalKey: r.canonicalKey,
      contentFingerprint: r.contentFingerprint,
      topic: r.topic,
      sourceDocumentId: r.sourceDocumentId,
      sourceChunkId: r.sourceChunkId,
      sourceLocatorJson: r.sourceLocatorJson,
    );
  }

  QuizAttemptAnswerRecord _mapAnswer(QuizAttemptAnswer r) {
    Object? userAns;
    if (r.userAnswerJson != null) {
      try {
        userAns = jsonDecode(r.userAnswerJson!);
      } catch (_) {
        userAns = r.userAnswerJson;
      }
    }
    final correctAns = jsonDecode(r.correctAnswerJson) as Object;
    return QuizAttemptAnswerRecord(
      id: r.id,
      attemptId: r.attemptId,
      questionId: r.questionId,
      questionType: QuizQuestionType.parse(r.questionType),
      userAnswer: userAns,
      correctAnswer: correctAns,
      isCorrect: r.isCorrect,
      earnedScore: r.earnedScore,
      answeredAt: r.answeredAt,
      timeSpentSeconds: r.timeSpentSeconds,
      skipped: r.skipped,
      explanation: r.explanation,
      topic: r.topic,
      sourceTitle: r.sourceTitle,
      sourceLocatorJson: r.sourceLocatorJson,
    );
  }

  QuizAttemptRecord _mapAttempt(
    QuizAttempt row, {
    String quizTitle = '',
    List<QuizAttemptAnswerRecord> savedAnswers = const <QuizAttemptAnswerRecord>[],
  }) {
    final List<GradedQuestionResult> results;
    if (savedAnswers.isNotEmpty) {
      results = savedAnswers
          .map(
            (a) => GradedQuestionResult(
              questionId: a.questionId,
              questionType: a.questionType,
              userAnswer: a.userAnswer,
              correctAnswer: a.correctAnswer,
              isCorrect: a.isCorrect,
              explanation: a.explanation,
              earnedScore: a.earnedScore,
              answeredAt: a.answeredAt,
              timeSpentSeconds: a.timeSpentSeconds,
              skipped: a.skipped,
              topic: a.topic,
              sourceTitle: a.sourceTitle,
              sourceLocatorJson: a.sourceLocatorJson,
            ),
          )
          .toList();
    } else {
      final list = (jsonDecode(row.answersJson) as List<dynamic>)
          .cast<Map<String, dynamic>>();
      results = list.map(GradedQuestionResult.fromJson).toList();
    }
    return QuizAttemptRecord(
      id: row.id,
      quizId: row.quizId,
      startedAt: row.startedAt,
      completedAt: row.completedAt,
      durationSeconds: row.durationSeconds,
      totalQuestions: row.totalQuestions,
      correctCount: row.correctCount,
      scorePercent: row.scorePercent,
      results: results,
      isRemediation: row.isRemediation,
      status: QuizAttemptStatus.parse(row.status),
      currentQuestionIndex: row.currentQuestionIndex,
      config: QuizSetupConfig.fromJsonString(row.quizConfigJson),
      isLocked: row.isLocked,
      updatedAt: row.updatedAt,
      quizTitle: quizTitle,
    );
  }
}

class _MutableBucket {
  int total = 0;
  int correct = 0;
  int incorrect = 0;
  int skipped = 0;

  QuizPerformanceBucket freeze() => QuizPerformanceBucket(
        totalAnswered: total,
        correctCount: correct,
        incorrectCount: incorrect,
        skippedCount: skipped,
      );
}
