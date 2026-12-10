import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/ai_chat/data/ai_chat_repository.dart';
import 'package:flashcard_quiz_app/features/ai_gateway/data/android_attestation_service.dart';
import 'package:flashcard_quiz_app/features/ai_gateway/data/secure_ai_gateway_client.dart';
import 'package:flashcard_quiz_app/features/ai_generator/domain/ai_flashcard_models.dart';
import 'package:flashcard_quiz_app/features/extraction/data/unified_extraction_pipeline.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_knowledge_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_storage_service.dart';
import 'package:flashcard_quiz_app/features/privacy/data/privacy_consent_service.dart';
import 'package:flashcard_quiz_app/features/professor/data/professor_mode_service.dart';
import 'package:flashcard_quiz_app/features/professor/domain/professor_models.dart';
import 'package:flashcard_quiz_app/features/rag/data/hybrid_rag_engine.dart';
import 'package:flashcard_quiz_app/features/rag/data/local_vector_store_service.dart';
import 'package:flashcard_quiz_app/features/search/data/adaptive_lexical_search_engine.dart';
import 'package:flashcard_quiz_app/features/study_assistant/data/ai_study_assistant_service.dart';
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
      alias: 'prof-test',
      algorithm: 'EC',
      keySize: 256,
      securityLevel: KeySecurityLevel.strongbox,
      isInsideSecureHardware: true,
      privateKeyExportable: false,
      androidApiLevel: 35,
      publicKeySpkiBase64: 'MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEFake==',
      publicKeySha256: 'prof-sha',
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
    tempDir = await Directory.systemTemp.createTemp('professor_mode_test_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Future<void> grantCloudConsents(PrivacyConsentService consent) async {
    await consent.grantConsent(ConsentScope.aiProcessing);
    await consent.grantConsent(ConsentScope.externalProviderSharing);
    await consent.grantConsent(ConsentScope.googleAiStudioFreeTierDisclosure);
  }

  test(
    'Real SQLite/RAG + Mock Gateway: Professor Mode enforces strict source isolation, level/style rubrics, verified citations without fabricated pages, separation of file vs general note, off-mode parity, FREE_ONLY_MODE & FSRS-5/Quiz isolation',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final lexical = AdaptiveLexicalSearchEngine(db);
      final vectors = LocalVectorStoreService(db);
      final consent = PrivacyConsentService(db);
      await grantCloudConsents(consent);

      final capturedPrompts = <Map<String, dynamic>>[];

      http.Response utf8Json(Map<String, Object?> body, {int status = 200}) {
        return http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          status,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      }

      final mockClient = MockClient((req) async {
        if (req.url.path == '/v1/auth/challenge') {
          return utf8Json({'nonce': 'n-prof'});
        }
        if (req.url.path == '/v1/auth/attest') {
          return utf8Json({
            'access_token': 'jwt.prof.token',
            'expires_in': 900,
            'key_security_level': 'strongbox',
            'hardware_backed_key': true,
          });
        }
        if (req.url.path == '/v1/ai/complete') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          capturedPrompts.add(body);
          final msgs = (body['messages'] as List).cast<Map<String, dynamic>>();
          final userContent = msgs.last['content'] as String;
          final systemContent = msgs.first['content'] as String;

          // Verify strict bidirectional isolation between Conv A (Doc A) & Conv B (Doc B)
          if (userContent.contains('Raft elects') ||
              userContent.contains('Quorum size Formula')) {
            expect(userContent.contains('Quantum Cryptography Secrets'), isFalse);
          }
          if (userContent.contains('Quantum Cryptography Secrets')) {
            expect(userContent.contains('Raft elects'), isFalse);
          }

          // Simulate response referencing first valid chunk ID
          final chunkMatch = RegExp(r'\[CHUNK_ID=([^\s|]+)').firstMatch(userContent);
          if (chunkMatch != null) {
            final chunkId = chunkMatch.group(1)!;
            final isAcademic = systemContent.contains('LEVEL=Academic');
            final isFormula = systemContent.contains('STYLE=Formula/Algorithm');
            final payload = jsonEncode({
              'abstained': false,
              'answer':
                  '**[من الملف]** التضخم الكوني والتكامل الرقمي (${isAcademic ? "تحليل أكاديمي" : "شرح"}${isFormula ? " - تحليل معادلة" : ""}).\n\n'
                  '**[إضافة تفسيرية من المعرفة العامة (غير واردة في الملف)]**: هذا توضيح تعليمي إضافي لربط المفهوم نظريًا.',
              'citations': [
                {
                  'chunk_id': chunkId,
                  'source_quote': 'Raft elects a single leader through heartbeats.',
                },
                // Attempted fabricated chunk_id MUST be dropped by HybridRagEngine!
                {
                  'chunk_id': 'fabricated-nonexistent-chunk-999',
                  'source_quote': 'Fake page 999 claim',
                },
              ],
            });
            return utf8Json({
              'correlation_id': 'cid-prof',
              'provider_id': body['provider_id'],
              'model_id': body['model_id'],
              'policy_mode': 'FREE_ONLY_MODE',
              'failover_type': 'primary',
              'content': payload,
              'finish_reason': 'stop',
              'usage': {'inputTokens': 120, 'outputTokens': 90, 'totalTokens': 210},
            });
          }

          return utf8Json({
            'correlation_id': 'cid-prof-gen',
            'provider_id': body['provider_id'],
            'model_id': body['model_id'],
            'policy_mode': 'FREE_ONLY_MODE',
            'failover_type': 'primary',
            'content':
                '**[عدم كفاية الأدلة في الملف]**: المستند المرفق لا يحتوي على معلومات عن هذا الموضوع. **[إضافة تفسيرية من المعرفة العامة]**: إجابة تعليمية عامة.',
            'finish_reason': 'stop',
            'usage': {'inputTokens': 80, 'outputTokens': 50, 'totalTokens': 130},
          });
        }
        return utf8Json({'error': 'not found'}, status: 404);
      });

      final gateway = SecureAiGatewayClient(
        baseUrl: 'https://flashcardquiz.dpdns.org',
        installId: 'inst-prof-1',
        attestationBridge: _FakeBridge(),
        consentService: consent,
        httpClient: mockClient,
        requirePlayIntegrity: false,
      );

      final docRepo = DocumentKnowledgeRepository(
        db,
        DocumentStorageService(rootDirProvider: () async => tempDir),
        const UnifiedExtractionPipeline(),
        searchEngine: lexical,
      );

      // Doc A -> Attached to Conversation A only
      final fileA = File(p.join(tempDir.path, 'distributed_systems.md'))
        ..writeAsStringSync(
          '# Consensus Algorithms\n\n'
          'Raft elects a single leader through heartbeats.\n'
          'Quorum size Formula: Q = floor(N / 2) + 1 guarantees majority overlap.\n',
        );
      final docA = await docRepo.importAndExtractDocument(sourcePath: fileA.path);

      // Attach an unextracted diagram unit report on Doc A to test honest visual disclosure
      await db.into(db.documentUnitReports).insert(
            DocumentUnitReportsCompanion.insert(
              id: 'unextracted-fig-1',
              documentId: docA.documentId,
              unitIndex: 1,
              unitType: 'image_file',
              sourceLocatorJson: '{"page":2}',
              status: 'needs_ocr',
              warningCode: const Value('WARN_IMAGE_PENDING_OCR'),
              isRecoverable: const Value(true),
              createdAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );

      // Doc B -> Attached to Conversation B ONLY (MUST NEVER leak into Conversation A)
      final fileB = File(p.join(tempDir.path, 'quantum_crypto.md'))
        ..writeAsStringSync(
          '# Quantum Cryptography Secrets\n\n'
          'BB84 quantum key distribution uses polarized photons.\n',
        );
      final docB = await docRepo.importAndExtractDocument(sourcePath: fileB.path);

      // Seed FSRS-5 + Interactive Quiz state to assert zero cross-impact
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.into(db.flashcards).insert(
            FlashcardsCompanion.insert(
              id: 'card-prof-1',
              question: 'Q',
              answer: 'A',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.fsrsStates).insert(
            FsrsStatesCompanion.insert(
              cardId: 'card-prof-1',
              dueAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.interactiveQuizzes).insert(
            InteractiveQuizzesCompanion.insert(
              id: 'quiz-prof-check',
              title: 'Untouched Quiz',
              createdAt: now,
            ),
          );

      final rag = HybridRagEngine(
        db: db,
        lexicalEngine: lexical,
        vectorStore: vectors,
        gatewayClient: gateway,
      );
      final profSvc = ProfessorModeService(db, rag);
      final chatRepo = AiChatRepository(db, rag, professorService: profSvc);
      final assistantSvc = AiStudyAssistantService(db, rag, professorService: profSvc);

      // Conversation A with Doc A ONLY & Professor Mode ON (Academic + Formula Analysis)
      final convA = await chatRepo.createConversation(
        title: 'Distributed Systems Prof Session',
        selectedDocumentIds: <String>[docA.documentId],
        professorConfig: const ProfessorSessionConfig(
          enabled: true,
          teachingLevel: ProfessorTeachingLevel.academic,
          explanationStyle: ProfessorExplanationStyle.formulaAlgorithmAnalysis,
        ),
      );

      // Conversation B with Doc B ONLY & Professor Mode OFF (existing behavior check)
      final convB = await chatRepo.createConversation(
        title: 'Normal Chat B',
        selectedDocumentIds: <String>[docB.documentId],
      );

      // 1-6. Send grounded question on Conv A
      final replyA1 = await chatRepo.sendMessage(
        conversationId: convA,
        userText: 'Explain Raft leader election and Quorum formula',
        allowOpenEndedChat: true,
      );
      expect(replyA1.abstained, isFalse);
      expect(replyA1.content, contains('تحليل أكاديمي'));
      expect(replyA1.content, contains('تحليل معادلة'));
      expect(replyA1.content, contains('إضافة تفسيرية من المعرفة العامة'));
      // Fabricated citation MUST have been stripped; only Doc A citation survives!
      expect(replyA1.citations.length, equals(1));
      expect(replyA1.citations.first.documentId, equals(docA.documentId));

      // Verify prompt injected Academic Level, Formula style, unextracted visual warning, and Doc A profile ONLY
      final lastSys = (capturedPrompts.last['messages'] as List).first['content'] as String;
      expect(lastSys, contains('LEVEL=Academic'));
      expect(lastSys, contains('STYLE=Formula/Algorithm'));
      expect(lastSys, contains('UNEXTRACTED_UNITS'));

      // 7. Strict out-of-scope / absent evidence disclosure when general notes disabled
      await chatRepo.updateProfessorConfig(
        convA,
        const ProfessorSessionConfig(
          enabled: true,
          teachingLevel: ProfessorTeachingLevel.beginner,
          explanationStyle: ProfessorExplanationStyle.simplified,
          allowGeneralExplanatoryNotes: false,
        ),
      );
      final absentReply = await chatRepo.sendMessage(
        conversationId: convA,
        userText: 'Explain BB84 quantum key distribution',
        allowOpenEndedChat: true,
      );
      expect(absentReply.abstained, isTrue);
      expect(absentReply.citations, isEmpty);

      // 10. Normal mode (Professor Mode OFF on Conv B) still works identically
      final replyB = await chatRepo.sendMessage(
        conversationId: convB,
        userText: 'Explain BB84 quantum key distribution',
        allowOpenEndedChat: true,
      );
      expect(replyB.citations.length, equals(1));
      expect(replyB.citations.first.documentId, equals(docB.documentId));

      // Verify Conv B's memory stays clean & isolated from Conv A's memory!
      final loadedA = await chatRepo.getConversation(convA);
      final loadedB = await chatRepo.getConversation(convB);
      expect(loadedA!.learningMemory.recentQuestions, isNotEmpty);
      expect(loadedB!.learningMemory.isEmpty, isTrue);

      // Study Assistant Professor Session offline synthesis check (no gateway call)
      final offlineProf = await assistantSvc.askProfessorSession(
        query: 'اشرح خوارزمية Raft خطوة بخطوة',
        documentIds: <String>{docA.documentId},
        config: const ProfessorSessionConfig(
          enabled: true,
          teachingLevel: ProfessorTeachingLevel.beginner,
          explanationStyle: ProfessorExplanationStyle.stepByStep,
        ),
        memory: const ProfessorLearningMemory(),
        isArabicUi: true,
        offlineOnly: true,
      );
      expect(offlineProf.usedOfflineFallback, isTrue);
      expect(offlineProf.response.abstained, isFalse);
      expect(offlineProf.response.citations.first.documentId, equals(docA.documentId));
      expect(offlineProf.response.answer, contains('[من مصادر الملف]'));
      expect(offlineProf.response.answer, contains('WARN_IMAGE_PENDING_OCR'));

      // 12. FREE_ONLY_MODE enforcement: reject paid model cleanly
      await expectLater(
        () => profSvc.askProfessor(
          query: 'Test paid rejection',
          documentIds: <String>{docA.documentId},
          config: const ProfessorSessionConfig(enabled: true),
          memory: const ProfessorLearningMemory(),
          model: const ApprovedFreeModel(
            providerId: 'openai',
            modelId: 'gpt-4o',
            displayName: 'Paid GPT-4o',
            requiresGoogleFreeTierDisclosure: false,
          ),
        ),
        throwsStateError,
      );

      // 11. Zero impact on FSRS-5, ReviewLogs, Flashcards & InteractiveQuiz
      expect((await db.select(db.fsrsStates).get()).length, equals(1));
      expect((await db.select(db.reviewLogs).get()).length, equals(0));
      expect((await db.select(db.interactiveQuizzes).get()).length, equals(1));
    },
  );

  test(
    'Real SQLite Persistence & Migration v8 -> v9: persists Professor config & bounded learning memory across full DB restart and migrates v8 cleanly',
    () async {
      final dbFile = File(p.join(tempDir.path, 'prof_restart_v8.sqlite'));
      final raw = raw_sqlite.sqlite3.open(dbFile.path);
      raw.execute('PRAGMA foreign_keys = ON;');
      raw.execute('PRAGMA user_version = 8;');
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
        CREATE TABLE interactive_quizzes (id TEXT PRIMARY KEY, title TEXT NOT NULL, source_document_id TEXT, source_ids_json TEXT NOT NULL DEFAULT '[]', quiz_config_json TEXT NOT NULL DEFAULT '{}', limited_source_warning TEXT, difficulty TEXT NOT NULL DEFAULT 'medium', timer_seconds INTEGER, is_remediation INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
        CREATE TABLE quiz_questions (id TEXT PRIMARY KEY, quiz_id TEXT NOT NULL, order_index INTEGER NOT NULL, question_type TEXT NOT NULL, prompt TEXT NOT NULL, payload_json TEXT NOT NULL DEFAULT '{}', correct_answer_json TEXT NOT NULL, explanation TEXT NOT NULL, difficulty TEXT NOT NULL DEFAULT 'medium', canonical_key TEXT NOT NULL DEFAULT '', content_fingerprint TEXT NOT NULL DEFAULT '', topic TEXT NOT NULL DEFAULT 'General', source_document_id TEXT, source_chunk_id TEXT, source_locator_json TEXT);
        CREATE TABLE quiz_attempts (id TEXT PRIMARY KEY, quiz_id TEXT NOT NULL, started_at INTEGER NOT NULL, completed_at INTEGER, duration_seconds INTEGER NOT NULL DEFAULT 0, total_questions INTEGER NOT NULL, correct_count INTEGER NOT NULL, score_percent REAL NOT NULL, answers_json TEXT NOT NULL, is_remediation INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'completed', current_question_index INTEGER NOT NULL DEFAULT 0, quiz_config_json TEXT NOT NULL DEFAULT '{}', is_locked INTEGER NOT NULL DEFAULT 1, updated_at INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE quiz_attempt_answers (id TEXT PRIMARY KEY, attempt_id TEXT NOT NULL, question_id TEXT NOT NULL, question_type TEXT NOT NULL, user_answer_json TEXT, correct_answer_json TEXT NOT NULL, is_correct INTEGER NOT NULL DEFAULT 0, earned_score REAL NOT NULL DEFAULT 0.0, answered_at INTEGER NOT NULL, time_spent_seconds INTEGER NOT NULL DEFAULT 0, skipped INTEGER NOT NULL DEFAULT 0, explanation TEXT NOT NULL DEFAULT '', topic TEXT NOT NULL DEFAULT 'General', source_title TEXT NOT NULL DEFAULT '', source_locator_json TEXT);
        CREATE TABLE quiz_question_exposures (id TEXT PRIMARY KEY, canonical_key TEXT NOT NULL, content_fingerprint TEXT NOT NULL, question_type TEXT NOT NULL, source_id TEXT, topic TEXT NOT NULL DEFAULT 'General', last_seen_at INTEGER NOT NULL, seen_count INTEGER NOT NULL DEFAULT 1, correct_count INTEGER NOT NULL DEFAULT 0, wrong_count INTEGER NOT NULL DEFAULT 0);
      ''');
      raw.execute('''
        INSERT INTO chat_conversations (id, title, session_type, selected_document_ids_json, provider_id, model_id, created_at, updated_at)
        VALUES ('legacy-conv-1', 'Legacy Chat', 'chat', '[]', 'google_ai_studio', 'gemini-2.5-flash', 1000, 1000);
      ''');
      raw.dispose();

      // Open #1 (triggers v8 -> v9 migration)
      var db = AppDatabase(NativeDatabase(dbFile));
      final rag1 = HybridRagEngine(
        db: db,
        lexicalEngine: AdaptiveLexicalSearchEngine(db),
        vectorStore: LocalVectorStoreService(db),
      );
      final chatRepo1 = AiChatRepository(db, rag1);

      final migratedConv = await chatRepo1.getConversation('legacy-conv-1');
      expect(migratedConv, isNotNull);
      expect(migratedConv!.professorConfig.enabled, isFalse);

      await chatRepo1.updateProfessorConfig(
        'legacy-conv-1',
        const ProfessorSessionConfig(
          enabled: true,
          teachingLevel: ProfessorTeachingLevel.advanced,
          explanationStyle: ProfessorExplanationStyle.compareConcepts,
        ),
      );

      // Simulate bounded memory accumulation > limit (15 questions pushed, bounded at 6)
      var mem = const ProfessorLearningMemory();
      for (var i = 0; i < 15; i++) {
        mem = mem.updateFromTurn(
          userQuestion: 'Question #$i — explain concept_$i',
          assistantAnswer: 'Answer detail $i',
          citedChunks: const <RagRetrievedChunk>[],
          totalTurnsInConversation: i * 2,
        );
      }
      expect(mem.recentQuestions.length, equals(ProfessorLearningMemory.maxRecentQuestions));
      expect(mem.explainedConcepts.length, lessThanOrEqualTo(ProfessorLearningMemory.maxExplainedConcepts));
      expect(mem.rollingSummary.length, lessThanOrEqualTo(ProfessorLearningMemory.maxSummaryChars));

      await chatRepo1.updateLearningMemory('legacy-conv-1', mem);
      await db.close();

      // Open #2 (simulates full app restart) -> verify persisted state & PRAGMA integrity
      db = AppDatabase(NativeDatabase(dbFile));
      final chatRepo2 = AiChatRepository(
        db,
        HybridRagEngine(
          db: db,
          lexicalEngine: AdaptiveLexicalSearchEngine(db),
          vectorStore: LocalVectorStoreService(db),
        ),
      );
      final restartedConv = await chatRepo2.getConversation('legacy-conv-1');
      expect(restartedConv!.professorConfig.enabled, isTrue);
      expect(
        restartedConv.professorConfig.teachingLevel,
        equals(ProfessorTeachingLevel.advanced),
      );
      expect(
        restartedConv.professorConfig.explanationStyle,
        equals(ProfessorExplanationStyle.compareConcepts),
      );
      expect(restartedConv.learningMemory.recentQuestions.length, equals(6));

      final integrity = await db.customSelect('PRAGMA integrity_check').getSingle();
      expect(integrity.read<String>('integrity_check'), equals('ok'));
      final fkViolations = await db.customSelect('PRAGMA foreign_key_check').get();
      expect(fkViolations, isEmpty);
      await db.close();
    },
  );
}
