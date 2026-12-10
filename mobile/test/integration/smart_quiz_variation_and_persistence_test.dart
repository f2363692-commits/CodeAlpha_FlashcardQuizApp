import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:drift/native.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/ai_gateway/data/android_attestation_service.dart';
import 'package:flashcard_quiz_app/features/ai_gateway/data/secure_ai_gateway_client.dart';
import 'package:flashcard_quiz_app/features/extraction/data/unified_extraction_pipeline.dart';
import 'package:flashcard_quiz_app/features/flashcards/data/flashcard_repository.dart';
import 'package:flashcard_quiz_app/features/interactive_quiz/data/interactive_quiz_repository.dart';
import 'package:flashcard_quiz_app/features/interactive_quiz/domain/quiz_grader.dart';
import 'package:flashcard_quiz_app/features/interactive_quiz/domain/quiz_models.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_knowledge_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_storage_service.dart';
import 'package:flashcard_quiz_app/features/privacy/data/privacy_consent_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as raw_sqlite;

class _FakeBridge implements AndroidAttestationBridge {
  @override
  Future<DeviceKeyAttestationInfo> ensureKeyPair({String? alias}) async {
    return const DeviceKeyAttestationInfo(
      exists: true,
      alias: 'quiz-ai',
      algorithm: 'EC',
      keySize: 256,
      securityLevel: KeySecurityLevel.strongbox,
      isInsideSecureHardware: true,
      privateKeyExportable: false,
      androidApiLevel: 35,
      publicKeySpkiBase64: 'MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEFake==',
      publicKeySha256: 'abc123',
    );
  }

  @override
  Future<DeviceKeyAttestationInfo> getKeySecurityInfo({String? alias}) =>
      ensureKeyPair(alias: alias);

  @override
  Future<String> signPayload(String payload, {String? alias}) async =>
      base64Encode(utf8.encode('sig:${payload.length}'));

  @override
  Future<bool> verifySignatureLocal(
    String payload,
    String signatureBase64, {
    String? alias,
  }) async =>
      true;

  @override
  Future<PlayIntegrityTokenResult> requestPlayIntegrityToken({
    required String nonce,
    int? cloudProjectNumber,
  }) async =>
      PlayIntegrityTokenResult(ok: true, token: 'pi:$nonce');

  @override
  Future<bool> deleteKeyPair({String? alias}) async => true;
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('smart_quiz_suite_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Future<String> seedLargeDocument(DocumentKnowledgeRepository docRepo) async {
    final md = File(p.join(tempDir.path, 'algorithms_and_db.md'))
      ..writeAsStringSync(
        '# Relational Databases\n\n'
        'Primary Key uniquely identifies each table row without null values.\n\n'
        'Foreign Key enforces referential integrity across related database tables.\n\n'
        'Write-Ahead Logging records changes sequentially before checkpointing pages.\n\n'
        'Normalization eliminates redundant columns through first, second, and third forms.\n\n'
        'B-Tree Indexing accelerates range queries and equality lookups on disk.\n\n'
        '# Distributed Consensus\n\n'
        'Raft elects a single leader through randomized election timeouts and heartbeats.\n\n'
        'Snapshot Compaction truncates committed log entries safely across follower nodes.\n\n'
        'Quorum Replication guarantees linearizable reads when majority nodes acknowledge.\n\n'
        'Vector Clocks detect concurrent causal conflicts across decentralized replicas.\n\n'
        'Consistent Hashing minimizes key remapping when cluster nodes scale horizontally.\n',
      );
    final outcome = await docRepo.importAndExtractDocument(sourcePath: md.path);
    return outcome.documentId;
  }

  test(
    'Phase 2–7 Core: Variation, anti-repetition, option shuffling correctness, immediate persistence, Force-Stop recovery, immutability, history, review, analytics & FSRS-5 isolation',
    () async {
      final dbFile = File(p.join(tempDir.path, 'smart_quiz_real.sqlite'));
      var db = AppDatabase(NativeDatabase(dbFile));
      var flashcardRepo = FlashcardRepository(db);
      var docRepo = DocumentKnowledgeRepository(
        db,
        DocumentStorageService(rootDirProvider: () async => tempDir),
        const UnifiedExtractionPipeline(),
      );
      var quizRepo = InteractiveQuizRepository(db, random: math.Random(42));

      // Seed flashcard & snapshot FSRS state for strict isolation verification.
      final cardId = await flashcardRepo.createFlashcard(
        question: 'What is B-Tree?',
        answer: 'Self-balancing search tree used by databases',
      );
      final initialCardsCount = (await db.select(db.flashcards).get()).length;
      final initialFsrs = await (db.select(db.fsrsStates)
            ..where((s) => s.cardId.equals(cardId)))
          .getSingle();

      final docId = await seedLargeDocument(docRepo);

      // 1 & 2. Consecutive quizzes must vary & have ZERO duplicate questions internally.
      final cfg = QuizSetupConfig(
        selectionMode: QuizTypeSelectionMode.comprehensive,
        difficultyMode: QuizDifficultyMode.medium,
        questionCount: 5,
        sourceKind: QuizSourceKind.documents,
        documentIds: <String>[docId],
        excludeRecentlyUsed: true,
      );

      final outcome1 = await quizRepo.generateConfiguredQuiz(
        cfg,
        randomOverride: math.Random(1),
      );
      expect(outcome1.questions.length, equals(5));
      expect(
        outcome1.questions.map((q) => q.contentFingerprint).toSet().length,
        equals(5),
      );

      // Simulate user seeing/answering quiz 1 completely so exposure log records it.
      final attempt1Start = await quizRepo.startAttempt(
        outcome1.quizId,
        configOverride: cfg,
        initialStatus: QuizAttemptStatus.inProgress,
      );
      for (var i = 0; i < outcome1.questions.length; i++) {
        final q = outcome1.questions[i];
        await quizRepo.saveQuestionAnswer(
          attemptId: attempt1Start.id,
          questionId: q.id,
          userAnswer: i == 0 ? q.correctAnswer : 'wrong_answer_marker',
          timeSpentSeconds: 10 + i,
          currentQuestionIndex: i,
        );
      }

      // 5. Independent answers persisted immediately BEFORE completion
      final preCompleteAnswers =
          await quizRepo.getSavedAnswersForAttempt(attempt1Start.id);
      expect(preCompleteAnswers.length, equals(5));
      expect(preCompleteAnswers.first.timeSpentSeconds, equals(10));

      // 6. Real Force-Stop simulation: close SQLite DB before completing, then reopen!
      await db.close();
      db = AppDatabase(NativeDatabase(dbFile));
      quizRepo = InteractiveQuizRepository(db, random: math.Random(99));
      flashcardRepo = FlashcardRepository(db);

      final resumable = await quizRepo.getLatestResumableAttempt();
      expect(resumable, isNotNull);
      expect(resumable!.id, equals(attempt1Start.id));
      expect(resumable.status, equals(QuizAttemptStatus.inProgress));
      expect(resumable.currentQuestionIndex, equals(4));
      final restoredAnswers =
          await quizRepo.getSavedAnswersForAttempt(resumable.id);
      expect(restoredAnswers.length, equals(5));
      expect(restoredAnswers.first.isCorrect, isTrue);

      final completed1 = await quizRepo.completeAttempt(
        resumable.id,
        durationSeconds: 60,
      );
      expect(completed1.status, equals(QuizAttemptStatus.completed));
      expect(completed1.isLocked, isTrue);
      expect(completed1.correctCount, equals(1));
      expect(completed1.scorePercent, closeTo(20.0, 0.1));

      // 9. Prevent modifying completed attempt without creating a new attempt!
      await expectLater(
        () => quizRepo.saveQuestionAnswer(
          attemptId: completed1.id,
          questionId: outcome1.questions.last.id,
          userAnswer: outcome1.questions.last.correctAnswer,
        ),
        throwsA(isA<QuizAttemptLockedException>()),
      );
      await expectLater(
        () => quizRepo.completeAttempt(completed1.id),
        throwsA(isA<QuizAttemptLockedException>()),
      );

      // Consecutive Quiz 2 MUST select different fingerprints from unseen pool
      final outcome2 = await quizRepo.generateConfiguredQuiz(
        cfg,
        randomOverride: math.Random(2),
      );
      final fp1 = outcome1.questions.map((q) => q.contentFingerprint).toSet();
      final fp2 = outcome2.questions.map((q) => q.contentFingerprint).toSet();
      expect(fp2.length, equals(5));
      expect(fp2.difference(fp1), isNotEmpty);

      // Complete Attempt 2 with 100% correct to verify preservation of BOTH attempts & trend
      final att2 = await quizRepo.submitAttempt(
        quizId: outcome2.quizId,
        durationSeconds: 45,
        userAnswersByQuestionId: <String, Object?>{
          for (final q in outcome2.questions) q.id: q.correctAnswer,
        },
      );
      expect(att2.scorePercent, equals(100.0));

      // 7 & 8. Quiz History & Review preserve old + new attempts intact
      final history = await quizRepo.listAttemptHistory();
      expect(history.length, equals(2));
      final review1 = await quizRepo.getAttemptReview(completed1.id);
      expect(review1, isNotNull);
      expect(review1!.items.length, equals(5));
      expect(review1.items.first.answer!.isCorrect, isTrue);
      expect(review1.items.last.answer!.isCorrect, isFalse);
      expect(review1.items.first.question.explanation, isNotEmpty);

      // Analytics verify average, best, counts, types, topics, timeline
      final analytics = await quizRepo.getAnalyticsSummary();
      expect(analytics.completedCount, equals(2));
      expect(analytics.bestScorePercent, equals(100.0));
      expect(analytics.averageScorePercent, closeTo(60.0, 0.1));
      expect(analytics.totalCorrect, equals(6));
      expect(analytics.totalIncorrect, equals(4));
      expect(analytics.performanceByType, isNotEmpty);
      expect(analytics.performanceByTopic, isNotEmpty);
      expect(analytics.timelineTrend.length, equals(2));

      // 3 & 4. Option shuffling preserves exact grading accuracy
      const grader = QuizGrader();
      const mcq = QuizQuestionItem(
        id: 'm1',
        quizId: 'q1',
        orderIndex: 0,
        questionType: QuizQuestionType.mcq,
        prompt: 'What is WAL?',
        payload: {
          'options': ['Option C', 'Write-Ahead Logging', 'Option A'],
        },
        correctAnswer: 'Write-Ahead Logging',
        explanation: 'WAL preserves durability.',
      );
      expect(grader.grade(mcq, 'Write-Ahead Logging').isCorrect, isTrue);
      expect(grader.grade(mcq, 'Option C').isCorrect, isFalse);

      // 12. Strict FSRS-5, Flashcards & ReviewLogs isolation!
      expect((await db.select(db.reviewLogs).get()).length, equals(0));
      expect((await db.select(db.flashcards).get()).length, equals(initialCardsCount));
      final fsrsAfter = await (db.select(db.fsrsStates)
            ..where((s) => s.cardId.equals(cardId)))
          .getSingle();
      expect(fsrsAfter.reps, equals(initialFsrs.reps));
      expect(fsrsAfter.stability, equals(initialFsrs.stability));
      expect(fsrsAfter.dueAt, equals(initialFsrs.dueAt));

      await db.close();
    },
  );

  test(
    'Mandatory Type Control & Difficulty Calibration: Single Type, Multi Type, Comprehensive, Mixed Difficulty, Saved Config, and Shortage Handling without silent type substitution',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final docRepo = DocumentKnowledgeRepository(
        db,
        DocumentStorageService(rootDirProvider: () async => tempDir),
        const UnifiedExtractionPipeline(),
      );
      final quizRepo = InteractiveQuizRepository(db, random: math.Random(7));
      final docId = await seedLargeDocument(docRepo);

      // 1. Single Type Only (MCQ) -> ONLY MCQ generated, zero other types!
      final singleCfg = QuizSetupConfig(
        selectionMode: QuizTypeSelectionMode.singleType,
        selectedTypes: const <QuizQuestionType>[QuizQuestionType.mcq],
        difficultyMode: QuizDifficultyMode.hard,
        questionCount: 4,
        sourceKind: QuizSourceKind.documents,
        documentIds: <String>[docId],
      );
      final singleRes = await quizRepo.generateConfiguredQuiz(singleCfg);
      expect(singleRes.questions.length, equals(4));
      expect(
        singleRes.questions.every((q) => q.questionType == QuizQuestionType.mcq),
        isTrue,
      );
      expect(
        singleRes.questions.every((q) => q.difficulty == 'hard'),
        isTrue,
      );
      expect(
        singleRes.questions.every((q) => (q.payload['options'] as List).length >= 4),
        isTrue,
      );
      expect(singleRes.quiz.config.selectionMode, equals(QuizTypeSelectionMode.singleType));

      // 2. Multi-Type Subset (True/False + Fill Blank ONLY) -> zero unselected types!
      final multiCfg = QuizSetupConfig(
        selectionMode: QuizTypeSelectionMode.multiType,
        selectedTypes: const <QuizQuestionType>[
          QuizQuestionType.trueFalse,
          QuizQuestionType.fillBlank,
        ],
        difficultyMode: QuizDifficultyMode.mixed,
        questionCount: 6,
        sourceKind: QuizSourceKind.documents,
        documentIds: <String>[docId],
      );
      final multiRes = await quizRepo.generateConfiguredQuiz(multiCfg);
      final multiTypes = multiRes.questions.map((q) => q.questionType).toSet();
      expect(
        multiTypes.difference(<QuizQuestionType>{
          QuizQuestionType.trueFalse,
          QuizQuestionType.fillBlank,
        }),
        isEmpty,
      );
      expect(multiTypes.length, equals(2));
      // Mixed difficulty produces multiple difficulty levels
      expect(
        multiRes.questions.map((q) => q.difficulty).toSet().length,
        greaterThanOrEqualTo(2),
      );

      // 3. Comprehensive Mode -> covers all 6 types when source material suffices
      final compCfg = QuizSetupConfig(
        selectionMode: QuizTypeSelectionMode.comprehensive,
        difficultyMode: QuizDifficultyMode.easy,
        questionCount: 6,
        sourceKind: QuizSourceKind.documents,
        documentIds: <String>[docId],
      );
      final compRes = await quizRepo.generateConfiguredQuiz(compCfg);
      expect(compRes.questions.length, equals(6));
      expect(
        compRes.questions.map((q) => q.questionType).toSet(),
        equals(QuizQuestionType.values.toSet()),
      );

      // 4. Honest Shortage Handling: Request 8 True/False questions from a 1-sentence doc
      final tinyFile = File(p.join(tempDir.path, 'tiny.md'))
        ..writeAsStringSync('SQLite ACID transactions ensure atomic durability.');
      final tinyDoc =
          await docRepo.importAndExtractDocument(sourcePath: tinyFile.path);
      final limitedCfg = QuizSetupConfig(
        selectionMode: QuizTypeSelectionMode.singleType,
        selectedTypes: const <QuizQuestionType>[QuizQuestionType.trueFalse],
        difficultyMode: QuizDifficultyMode.easy,
        questionCount: 8,
        sourceKind: QuizSourceKind.documents,
        documentIds: <String>[tinyDoc.documentId],
      );
      final limitedRes = await quizRepo.generateConfiguredQuiz(limitedCfg);
      expect(limitedRes.questions.length, lessThan(8));
      expect(
        limitedRes.questions.every((q) => q.questionType == QuizQuestionType.trueFalse),
        isTrue,
      );
      expect(limitedRes.limitedMaterialNotice, isNotNull);
    },
  );

  test(
    'Database Migration v7 -> v8 preserves legacy quizzes/attempts, backfills quiz_attempt_answers & locks completed attempts cleanly with PRAGMA integrity',
    () async {
      final dbFile = File(p.join(tempDir.path, 'legacy_v7.sqlite'));
      final raw = raw_sqlite.sqlite3.open(dbFile.path);
      raw.execute('PRAGMA foreign_keys = ON;');
      raw.execute('PRAGMA user_version = 7;');
      raw.execute('''
        CREATE TABLE decks (id TEXT PRIMARY KEY, user_id TEXT, name TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', color_value INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, revision INTEGER NOT NULL DEFAULT 1, deleted_at INTEGER, sync_status TEXT NOT NULL DEFAULT 'local_only', conflict_payload TEXT);
        CREATE TABLE flashcards (id TEXT PRIMARY KEY, deck_id TEXT, user_id TEXT, question TEXT NOT NULL, answer TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, revision INTEGER NOT NULL DEFAULT 1, deleted_at INTEGER, sync_status TEXT NOT NULL DEFAULT 'local_only', conflict_payload TEXT);
        CREATE TABLE card_media (id TEXT PRIMARY KEY, card_id TEXT NOT NULL, media_type TEXT NOT NULL, local_path TEXT NOT NULL, original_name TEXT NOT NULL, remote_key TEXT, mime_type TEXT NOT NULL, size_bytes INTEGER NOT NULL, checksum_sha256 TEXT, upload_status TEXT NOT NULL DEFAULT 'local_only', created_at INTEGER NOT NULL, deleted_at INTEGER);
        CREATE TABLE fsrs_states (card_id TEXT PRIMARY KEY, state INTEGER NOT NULL DEFAULT 0, difficulty REAL NOT NULL DEFAULT 0.0, stability REAL NOT NULL DEFAULT 0.0, reps INTEGER NOT NULL DEFAULT 0, lapses INTEGER NOT NULL DEFAULT 0, step INTEGER NOT NULL DEFAULT 0, due_at INTEGER NOT NULL, last_review_at INTEGER, algorithm_version TEXT NOT NULL DEFAULT 'fsrs-5', parameters_version TEXT NOT NULL DEFAULT 'default-w19-v5', updated_at INTEGER NOT NULL);
        CREATE TABLE review_logs (id TEXT PRIMARY KEY, card_id TEXT NOT NULL, rating INTEGER NOT NULL, reviewed_at INTEGER NOT NULL, elapsed_days REAL NOT NULL DEFAULT 0.0, scheduled_days REAL NOT NULL DEFAULT 0.0, state_before INTEGER NOT NULL, state_after INTEGER NOT NULL, stability_before REAL NOT NULL, stability_after REAL NOT NULL, difficulty_before REAL NOT NULL, difficulty_after REAL NOT NULL, study_session_id TEXT, sync_status TEXT NOT NULL DEFAULT 'local_only');
        CREATE TABLE study_sessions (id TEXT PRIMARY KEY, deck_id TEXT, mode TEXT NOT NULL, started_at INTEGER NOT NULL, ended_at INTEGER, cards_reviewed INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE user_preferences (key TEXT PRIMARY KEY, value TEXT NOT NULL, updated_at INTEGER NOT NULL);
        CREATE TABLE sync_outbox (id TEXT PRIMARY KEY, entity_type TEXT NOT NULL, entity_id TEXT NOT NULL, operation TEXT NOT NULL, payload_json TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'pending', attempt_count INTEGER NOT NULL DEFAULT 0, next_retry_at INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
        CREATE TABLE sync_cursors (cursor_key TEXT PRIMARY KEY, cursor_value TEXT NOT NULL, updated_at INTEGER NOT NULL);
        CREATE TABLE backup_records (id TEXT PRIMARY KEY, format TEXT NOT NULL, destination TEXT NOT NULL, file_path TEXT, checksum_sha256 TEXT, card_count INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
        CREATE TABLE documents (id TEXT PRIMARY KEY, deck_id TEXT, title TEXT NOT NULL, original_name TEXT NOT NULL, file_ext TEXT NOT NULL, mime_type TEXT NOT NULL, size_bytes INTEGER NOT NULL, checksum_sha256 TEXT NOT NULL, local_path TEXT NOT NULL, extraction_status TEXT NOT NULL DEFAULT 'completed', total_units INTEGER NOT NULL DEFAULT 0, extracted_units INTEGER NOT NULL DEFAULT 0, warnings_json TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, deleted_at INTEGER);
        CREATE TABLE document_sections (id TEXT PRIMARY KEY, document_id TEXT NOT NULL, parent_section_id TEXT, heading TEXT NOT NULL, level INTEGER NOT NULL DEFAULT 1, order_index INTEGER NOT NULL DEFAULT 0, source_locator_json TEXT NOT NULL DEFAULT '{}');
        CREATE TABLE document_chunks (id TEXT PRIMARY KEY, document_id TEXT NOT NULL, section_id TEXT, chunk_index INTEGER NOT NULL, content_type TEXT NOT NULL DEFAULT 'text', raw_text TEXT NOT NULL, normalized_text TEXT NOT NULL, token_count_est INTEGER NOT NULL DEFAULT 0, source_locator_json TEXT NOT NULL DEFAULT '{}', extraction_confidence REAL NOT NULL DEFAULT 1.0, needs_visual_ai INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
        CREATE TABLE document_unit_reports (id TEXT PRIMARY KEY, document_id TEXT NOT NULL, unit_index INTEGER NOT NULL, unit_type TEXT NOT NULL, source_locator_json TEXT NOT NULL DEFAULT '{}', status TEXT NOT NULL, warning_code TEXT, error_detail TEXT, is_recoverable INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
        CREATE TABLE flashcard_metadata (card_id TEXT PRIMARY KEY, card_type TEXT NOT NULL DEFAULT 'qa', difficulty_level TEXT NOT NULL DEFAULT 'medium', tags_json TEXT NOT NULL DEFAULT '[]', is_ai_generated INTEGER NOT NULL DEFAULT 0, ai_provider TEXT, ai_model TEXT, generation_job_id TEXT, created_at INTEGER NOT NULL);
        CREATE TABLE card_source_links (id TEXT PRIMARY KEY, card_id TEXT NOT NULL, document_id TEXT, chunk_id TEXT, source_title_snapshot TEXT NOT NULL, source_locator_json TEXT NOT NULL DEFAULT '{}', source_quote TEXT NOT NULL DEFAULT '', verification_status TEXT NOT NULL DEFAULT 'unverified', created_at INTEGER NOT NULL);
        CREATE TABLE privacy_consents (id TEXT PRIMARY KEY, scope TEXT NOT NULL, granted_at INTEGER NOT NULL, policy_version TEXT NOT NULL DEFAULT '1.0', revoked_at INTEGER);
        CREATE TABLE ai_jobs (id TEXT PRIMARY KEY, job_type TEXT NOT NULL, idempotency_key TEXT NOT NULL UNIQUE, status TEXT NOT NULL DEFAULT 'pending', total_steps INTEGER NOT NULL DEFAULT 0, completed_steps INTEGER NOT NULL DEFAULT 0, payload_json TEXT NOT NULL DEFAULT '{}', error_message TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
        CREATE TABLE ai_job_items (id TEXT PRIMARY KEY, job_id TEXT NOT NULL, step_order INTEGER NOT NULL, idempotency_key TEXT NOT NULL UNIQUE, status TEXT NOT NULL DEFAULT 'pending', result_json TEXT, error_message TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
        CREATE TABLE lexical_terms (term_id INTEGER PRIMARY KEY AUTOINCREMENT, term TEXT NOT NULL UNIQUE, df INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE lexical_postings (term_id INTEGER NOT NULL, chunk_id TEXT NOT NULL, document_id TEXT NOT NULL, tf INTEGER NOT NULL, PRIMARY KEY (term_id, chunk_id));
        CREATE TABLE lexical_doc_lengths (chunk_id TEXT PRIMARY KEY, document_id TEXT NOT NULL, token_len INTEGER NOT NULL);
        CREATE TABLE embedding_spaces (id TEXT PRIMARY KEY, provider_id TEXT NOT NULL, model_id TEXT NOT NULL, dimensions INTEGER NOT NULL, is_l2_normalized INTEGER NOT NULL DEFAULT 1, status TEXT NOT NULL DEFAULT 'active', created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
        CREATE TABLE chunk_embeddings (id TEXT PRIMARY KEY, space_id TEXT NOT NULL, document_id TEXT NOT NULL, chunk_id TEXT NOT NULL, vector_blob BLOB NOT NULL, dimensions INTEGER NOT NULL, l2_norm REAL NOT NULL, created_at INTEGER NOT NULL);
        CREATE TABLE chat_conversations (id TEXT PRIMARY KEY, title TEXT NOT NULL, session_type TEXT NOT NULL DEFAULT 'chat', selected_document_ids_json TEXT NOT NULL DEFAULT '[]', provider_id TEXT NOT NULL, model_id TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, deleted_at INTEGER);
        CREATE TABLE conversation_documents (conversation_id TEXT NOT NULL, document_id TEXT NOT NULL, link_source TEXT NOT NULL DEFAULT 'uploaded', added_at INTEGER NOT NULL, PRIMARY KEY (conversation_id, document_id));
        CREATE TABLE chat_messages (id TEXT PRIMARY KEY, conversation_id TEXT NOT NULL, role TEXT NOT NULL, content TEXT NOT NULL, citations_json TEXT, abstained INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
        CREATE TABLE interactive_quizzes (id TEXT PRIMARY KEY, title TEXT NOT NULL, source_document_id TEXT, difficulty TEXT NOT NULL DEFAULT 'medium', timer_seconds INTEGER, is_remediation INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
        CREATE TABLE quiz_questions (id TEXT PRIMARY KEY, quiz_id TEXT NOT NULL, order_index INTEGER NOT NULL, question_type TEXT NOT NULL, prompt TEXT NOT NULL, payload_json TEXT NOT NULL DEFAULT '{}', correct_answer_json TEXT NOT NULL, explanation TEXT NOT NULL, difficulty TEXT NOT NULL DEFAULT 'medium', source_document_id TEXT, source_chunk_id TEXT, source_locator_json TEXT);
        CREATE TABLE quiz_attempts (id TEXT PRIMARY KEY, quiz_id TEXT NOT NULL, started_at INTEGER NOT NULL, completed_at INTEGER, duration_seconds INTEGER NOT NULL DEFAULT 0, total_questions INTEGER NOT NULL, correct_count INTEGER NOT NULL, score_percent REAL NOT NULL, answers_json TEXT NOT NULL, is_remediation INTEGER NOT NULL DEFAULT 0);
      ''');
      raw.execute(
        "INSERT INTO interactive_quizzes (id, title, difficulty, is_remediation, created_at) "
        "VALUES ('q-legacy', 'Legacy v7 Quiz', 'medium', 0, 1700000000000);",
      );
      raw.execute(
        "INSERT INTO quiz_questions (id, quiz_id, order_index, question_type, prompt, payload_json, correct_answer_json, explanation) "
        "VALUES ('qq-1', 'q-legacy', 0, 'mcq', 'What is WAL?', '{\"options\":[\"WAL\",\"BTree\"]}', '\"WAL\"', 'Write-Ahead Logging');",
      );
      raw.execute(
        "INSERT INTO quiz_attempts (id, quiz_id, started_at, completed_at, duration_seconds, total_questions, correct_count, score_percent, answers_json) "
        "VALUES ('att-legacy', 'q-legacy', 1700000001000, 1700000011000, 10, 1, 1, 100.0, '[{\"question_id\":\"qq-1\",\"question_type\":\"mcq\",\"user_answer\":\"WAL\",\"correct_answer\":\"WAL\",\"is_correct\":true,\"explanation\":\"Write-Ahead Logging\"}]');",
      );
      raw.dispose();

      final migratedDb = AppDatabase(NativeDatabase(dbFile));
      addTearDown(migratedDb.close);

      final fkErrors =
          await migratedDb.customSelect('PRAGMA foreign_key_check').get();
      expect(fkErrors, isEmpty);

      final repo = InteractiveQuizRepository(migratedDb);
      final history = await repo.listAttemptHistory();
      expect(history.length, equals(1));
      expect(history.single.status, equals(QuizAttemptStatus.completed));
      expect(history.single.isLocked, isTrue);

      final savedAnswers = await repo.getSavedAnswersForAttempt('att-legacy');
      expect(savedAnswers.length, equals(1));
      expect(savedAnswers.single.isCorrect, isTrue);
      expect(savedAnswers.single.userAnswer, equals('WAL'));
    },
  );

  test(
    'Grounded AI Quiz Generation enforces FREE_ONLY_MODE, consent, requested types, zero card writes, and zero FSRS-5 impact',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final consent = PrivacyConsentService(db);
      await consent.grantConsent(ConsentScope.aiProcessing);
      await consent.grantConsent(ConsentScope.externalProviderSharing);
      await consent.grantConsent(ConsentScope.googleAiStudioFreeTierDisclosure);

      final docRepo = DocumentKnowledgeRepository(
        db,
        DocumentStorageService(rootDirProvider: () async => tempDir),
        const UnifiedExtractionPipeline(),
      );
      final docId = await seedLargeDocument(docRepo);
      final chunks = await docRepo.getChunks(docId);

      http.Response jsonUtf8(Object data) => http.Response(
            jsonEncode(data),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );

      final mockHttp = MockClient((req) async {
        if (req.url.path.endsWith('/v1/auth/challenge')) {
          return jsonUtf8({'nonce': 'n-quiz-ai'});
        }
        if (req.url.path.endsWith('/v1/auth/attest')) {
          return jsonUtf8({
            'access_token': 'jwt-quiz',
            'expires_in': 900,
            'key_security_level': 'strongbox',
            'hardware_backed_key': true,
          });
        }
        if (req.url.path.endsWith('/v1/ai/complete')) {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          expect(body['mode'], equals('FREE_ONLY_MODE'));
          return jsonUtf8({
            'provider_id': body['provider_id'],
            'model_id': body['model_id'],
            'content': jsonEncode([
              {
                'chunk_id': chunks.first.id,
                'question_type': 'mcq',
                'difficulty': 'medium',
                'prompt': 'Which database key uniquely identifies rows without nulls?',
                'options': ['Foreign Key', 'Primary Key', 'Hash Key'],
                'correct_answer': 'Primary Key',
                'explanation': 'Primary Key uniquely identifies each table row.',
                'source_quote': 'Primary Key uniquely identifies each table row without null values.',
              },
              {
                // Intentionally emit an UNSELECTED type ('ordering') -> MUST be filtered out!
                'chunk_id': chunks.first.id,
                'question_type': 'ordering',
                'difficulty': 'medium',
                'prompt': 'Should be ignored because only MCQ was selected',
                'items': ['A', 'B', 'C'],
                'correct_answer': ['A', 'B', 'C'],
                'explanation': 'Ignored type',
                'source_quote': 'Primary Key',
              },
            ]),
          });
        }
        return http.Response('Not Found', 404);
      });

      final gateway = SecureAiGatewayClient(
        baseUrl: 'https://flashcardquiz.dpdns.org',
        installId: 'install-quiz-ai',
        attestationBridge: _FakeBridge(),
        consentService: consent,
        httpClient: mockHttp,
      );

      final repo = InteractiveQuizRepository(db, gatewayClient: gateway);
      final outcome = await repo.generateConfiguredQuiz(
        QuizSetupConfig(
          selectionMode: QuizTypeSelectionMode.singleType,
          selectedTypes: const <QuizQuestionType>[QuizQuestionType.mcq],
          difficultyMode: QuizDifficultyMode.medium,
          questionCount: 4,
          sourceKind: QuizSourceKind.documents,
          documentIds: <String>[docId],
          useAiGeneration: true,
        ),
      );

      expect(outcome.usedAi, isTrue);
      expect(
        outcome.questions.every((q) => q.questionType == QuizQuestionType.mcq),
        isTrue,
      );
      expect((await db.select(db.flashcards).get()).length, equals(0));
      expect((await db.select(db.reviewLogs).get()).length, equals(0));
    },
  );
}
