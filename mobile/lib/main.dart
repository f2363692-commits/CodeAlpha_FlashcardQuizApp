import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as raw_sqlite;

import 'app/app.dart';
import 'app/providers.dart';
import 'core/database/app_database.dart';
import 'features/ai_chat/data/ai_chat_repository.dart';
import 'features/extraction/data/unified_extraction_pipeline.dart';
import 'features/knowledge_base/data/document_knowledge_repository.dart';
import 'features/knowledge_base/data/document_storage_service.dart';
import 'features/privacy/data/privacy_consent_service.dart';
import 'features/rag/data/hybrid_rag_engine.dart';
import 'features/rag/data/local_vector_store_service.dart';
import 'features/rag/data/offline_study_responder.dart';
import 'features/search/data/adaptive_lexical_search_engine.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
    ],
  );

  if (kDebugMode) {
    _registerDebugSqliteRuntimeProbe(container);
    _registerDebugPhase3AndroidSecurityProbe(container);
    _registerDebugPostFixAcceptanceProbe(container);
  }

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const FlashcardQuizApp(),
    ),
  );
}

void _registerDebugSqliteRuntimeProbe(ProviderContainer container) {
  developer.registerExtension(
    'ext.flashcard.verifySqliteRuntime',
    (method, params) async {
      final db = container.read(appDatabaseProvider);
      final userVer = (await db.customSelect('PRAGMA user_version').getSingle())
          .read<int>('user_version');
      final appWal = (await db.customSelect('PRAGMA journal_mode').getSingle())
          .read<String>('journal_mode');
      final fkViolations =
          (await db.customSelect('PRAGMA foreign_key_check').get()).length;
      final activeDecks = (await db.select(db.decks).get())
          .where((d) => d.deletedAt == null)
          .length;
      final activeCards = (await db.select(db.flashcards).get())
          .where((c) => c.deletedAt == null)
          .length;

      // Isolated non-destructive FTS5 + BM25 + WAL probe on Android runtime.
      final mem = raw_sqlite.sqlite3.openInMemory();
      final fts5Opt = mem
          .select("SELECT sqlite_compileoption_used('ENABLE_FTS5') AS opt")
          .first['opt'] as int;
      mem.dispose();

      // Run real Android FTS5 vs DartBm25TableLexicalEngine parity probe
      // on an isolated temp AppDatabase (never touches user DB).
      final tmpDir = await getTemporaryDirectory();
      final probeDir = Directory(p.join(tmpDir.path, 'phase2_android_probe'));
      if (probeDir.existsSync()) probeDir.deleteSync(recursive: true);
      probeDir.createSync(recursive: true);

      final tmpDbFile = File(p.join(probeDir.path, 'probe_v4.sqlite'));
      final probeDb = AppDatabase(NativeDatabase(tmpDbFile));
      final probeStorage = DocumentStorageService(
        rootDirProvider: () async => probeDir,
      );
      final adaptive = AdaptiveLexicalSearchEngine(
        probeDb,
        dualIndexForParity: true,
      );
      final probeRepo = DocumentKnowledgeRepository(
        probeDb,
        probeStorage,
        const UnifiedExtractionPipeline(),
        searchEngine: adaptive,
      );

      final sampleMd = File(p.join(probeDir.path, 'bilingual.md'))
        ..writeAsStringSync(
          '# قَوَاعِدُ البَيَانَاتِ\n\n'
          'المفتاح الأساسي (Primary Key) يحدد كل صف بشكل فريد.\n\n'
          '# المفتاح الأجنبي\n\n'
          'المفتاح الأجنبي (Foreign Key) يضمن التكامل المرجعي.',
        );
      final imported =
          await probeRepo.importAndExtractDocument(sourcePath: sampleMd.path);
      final tempWal =
          (await probeDb.customSelect('PRAGMA journal_mode').getSingle())
              .read<String>('journal_mode');

      final arFts = await adaptive.fts5Engine.search('المفتاح الاساسي');
      final arBm25 = await adaptive.fallbackEngine.search('المفتاح الاساسي');
      final mixFts = await adaptive.fts5Engine.search('Foreign Key المرجعي');
      final mixBm25 =
          await adaptive.fallbackEngine.search('Foreign Key المرجعي');
      final parityMatch = arFts.isNotEmpty &&
          arBm25.isNotEmpty &&
          arFts.first.chunkId == arBm25.first.chunkId &&
          mixFts.isNotEmpty &&
          mixBm25.isNotEmpty &&
          mixFts.first.chunkId == mixBm25.first.chunkId;

      await probeDb.close();
      if (probeDir.existsSync()) probeDir.deleteSync(recursive: true);

      return developer.ServiceExtensionResponse.result(
        jsonEncode({
          'platform': Platform.operatingSystem,
          'sqlite_version': raw_sqlite.sqlite3.version.libVersion,
          'enable_fts5': fts5Opt,
          'fts5_ar_hits': arFts.length,
          'bm25_ar_hits': arBm25.length,
          'fts5_mix_hits': mixFts.length,
          'bm25_mix_hits': mixBm25.length,
          'fts5_bm25_parity_match': parityMatch,
          'fts5_top_locator': arFts.isEmpty ? null : arFts.first.sourceLocator,
          'bm25_top_locator': arBm25.isEmpty ? null : arBm25.first.sourceLocator,
          'imported_doc_id': imported.documentId,
          'temp_file_wal_mode': tempWal,
          'app_db_user_version': userVer,
          'app_db_journal_mode': appWal,
          'app_db_fk_violations': fkViolations,
          'app_db_active_decks': activeDecks,
          'app_db_active_cards': activeCards,
        }),
      );
    },
  );
}

void _registerDebugPhase3AndroidSecurityProbe(ProviderContainer container) {
  developer.registerExtension(
    'ext.flashcard.verifyPhase3AndroidSecurity',
    (method, params) async {
      const probeAlias = 'phase3_runtime_probe_ec_p256';
      final bridge = container.read(androidAttestationBridgeProvider);

      await bridge.deleteKeyPair(alias: probeAlias);
      final keyInfo = await bridge.ensureKeyPair(alias: probeAlias);

      const testPayload = 'POST\n/v1/ai/complete\n1733470000\nprobe-nonce\nabc123';
      final signatureB64 =
          await bridge.signPayload(testPayload, alias: probeAlias);
      final signatureVerified = await bridge.verifySignatureLocal(
        testPayload,
        signatureB64,
        alias: probeAlias,
      );
      final tamperedVerified = await bridge.verifySignatureLocal(
        '$testPayload-tampered',
        signatureB64,
        alias: probeAlias,
      );

      final definedCloudProject = const int.fromEnvironment(
        'PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER',
        defaultValue: 0,
      );
      final paramProject = int.tryParse(params['cloudProjectNumber'] ?? '') ?? 0;
      final cloudProjectNumber =
          paramProject > 0 ? paramProject : (definedCloudProject > 0 ? definedCloudProject : null);

      final integrityRes = await bridge.requestPlayIntegrityToken(
        nonce: 'phase3-probe-nonce-0123456789abcdef',
        cloudProjectNumber: cloudProjectNumber,
      );

      await bridge.deleteKeyPair(alias: probeAlias);

      final probeDb = AppDatabase(NativeDatabase.memory());
      final consentSvc = PrivacyConsentService(probeDb);
      var blockedBeforeConsent = false;
      try {
        await consentSvc.assertConsentForTransmission(
          providerId: 'google_ai_studio',
          includesDocumentContent: true,
        );
      } on ConsentRequiredException {
        blockedBeforeConsent = true;
      }
      await consentSvc.grantConsent(ConsentScope.aiProcessing);
      await consentSvc.grantConsent(ConsentScope.externalProviderSharing);
      await consentSvc.grantConsent(ConsentScope.googleAiStudioFreeTierDisclosure);
      await consentSvc.assertConsentForTransmission(
        providerId: 'google_ai_studio',
        includesDocumentContent: true,
      );
      await consentSvc.revokeConsent(ConsentScope.externalProviderSharing);
      var blockedAfterRevoke = false;
      try {
        await consentSvc.assertConsentForTransmission(
          providerId: 'google_ai_studio',
          includesDocumentContent: true,
        );
      } on ConsentRequiredException {
        blockedAfterRevoke = true;
      }
      await probeDb.close();

      return developer.ServiceExtensionResponse.result(
        jsonEncode({
          'platform': Platform.operatingSystem,
          'keystore_info': keyInfo.toJson(),
          'ecdsa_signature_length': signatureB64.length,
          'ecdsa_signature_verified': signatureVerified,
          'ecdsa_tampered_rejected': !tamperedVerified,
          'play_integrity_invoked': true,
          'play_integrity_ok': integrityRes.ok,
          'play_integrity_error_code': integrityRes.errorCode,
          'play_integrity_error_message': integrityRes.errorMessage,
          'consent_blocked_before_grant': blockedBeforeConsent,
          'consent_allowed_after_grant': true,
          'consent_blocked_after_revoke': blockedAfterRevoke,
        }),
      );
    },
  );
}

void _registerDebugPostFixAcceptanceProbe(ProviderContainer container) {
  developer.registerExtension(
    'ext.flashcard.verifyPostFixAcceptance',
    (method, params) async {
      // 1. Inspect live user database non-destructively
      final liveDb = container.read(appDatabaseProvider);
      final liveUserVersion =
          (await liveDb.customSelect('PRAGMA user_version').getSingle())
              .read<int>('user_version');
      final liveWal =
          (await liveDb.customSelect('PRAGMA journal_mode').getSingle())
              .read<String>('journal_mode');
      final liveFkViolations =
          (await liveDb.customSelect('PRAGMA foreign_key_check').get()).length;
      final liveReviewLogsBefore =
          (await liveDb.select(liveDb.reviewLogs).get()).length;

      // 2. Run isolated real-SQLite on-device acceptance suite (Tests A, B, C, D)
      final tmpDir = await getTemporaryDirectory();
      final probeDir = Directory(p.join(tmpDir.path, 'postfix_acceptance_probe'));
      if (probeDir.existsSync()) probeDir.deleteSync(recursive: true);
      probeDir.createSync(recursive: true);

      final dbFile = File(p.join(probeDir.path, 'postfix_v6.sqlite'));
      var probeDb = AppDatabase(NativeDatabase(dbFile));
      final probeStorage = DocumentStorageService(
        rootDirProvider: () async => probeDir,
      );
      var lexical = AdaptiveLexicalSearchEngine(probeDb);
      var docRepo = DocumentKnowledgeRepository(
        probeDb,
        probeStorage,
        const UnifiedExtractionPipeline(),
        searchEngine: lexical,
      );
      var vectorStore = LocalVectorStoreService(probeDb);
      var rag = HybridRagEngine(
        db: probeDb,
        lexicalEngine: lexical,
        vectorStore: vectorStore,
        gatewayClient: null, // strictly offline: zero network calls possible
      );
      var chatRepo = AiChatRepository(probeDb, rag);

      // D1: Create conversation BEFORE uploading any document
      final convId = await chatRepo.createConversation(
        title: 'اختبار النقاش العربي',
        selectedDocumentIds: const <String>[],
      );
      final convBeforeUpload = await chatRepo.getConversation(convId);

      // Upload real Arabic study document 1 (Biology)
      final bioFile = File(p.join(probeDir.path, 'biology_arabic.md'))
        ..writeAsStringSync(
          '# الأحياء الخلوية\n\n'
          'التمثيل الضوئي عملية حيوية تحدث في البلاستيدات الخضراء لتحويل الطاقة الضوئية إلى جلوكوز وأكسجين.\n\n'
          '# إنتاج الطاقة والوراثة\n\n'
          'الميتوكوندريا هي مصنع الطاقة في الخلية وتنتج جزيئات ATP اللازمة للعمليات الحيوية.\n\n'
          'الأحماض النووية (DNA و RNA) تخزن المعلومات الوراثية وتنقل الصفات بين الأجيال.\n',
        );
      final doc1 = await docRepo.importAndExtractDocument(
        sourcePath: bioFile.path,
        titleOverride: 'الأحياء الخلوية',
      );

      // D2: Auto-link doc1 to existing conversation created before upload
      final activeDocs1 = await docRepo.listActiveDocuments();
      await chatRepo.updateSelectedDocuments(
        convId,
        activeDocs1.map((d) => d.id).toList(),
      );
      final convAfterUpload = await chatRepo.getConversation(convId);

      // Test A: Arabic Retrieval (definite article, prefixes/suffixes, hamza, negative)
      Future<Map<String, Object?>> runQuery(
        String id,
        String query,
        Set<String> scopeDocIds,
      ) async {
        final chunks = await rag.retrieve(
          query: query,
          documentIds: scopeDocIds,
          topK: 3,
        );
        final reply = OfflineStudyResponder.buildReply(
          query: query,
          chunks: chunks,
          isArabicUi: true,
          mode: 'answer',
        );
        return <String, Object?>{
          'test_id': id,
          'query': query,
          'retrieved_count': chunks.length,
          'abstained': reply.response.abstained,
          'top_doc_title': chunks.isEmpty ? null : chunks.first.documentTitle,
          'top_excerpt': chunks.isEmpty
              ? null
              : (chunks.first.rawText.trim().length > 140
                  ? chunks.first.rawText.trim().substring(0, 140)
                  : chunks.first.rawText.trim()),
          'citations_count': reply.response.citations.length,
          'follow_ups_count': reply.followUpPrompts.length,
          'key_terms': reply.keyTerms,
        };
      }

      final doc1Scope = <String>{doc1.documentId};
      final testA1 = await runQuery('A1_definite_article', 'ما هو تمثيل ضوئي؟', doc1Scope);
      final testA2 = await runQuery('A2_prefix_suffix', 'ماذا يحدث بالبلاستيدات لإنتاج الجلوكوز؟', doc1Scope);
      final testA3 = await runQuery('A3_hamza_tamarbuta', 'احماض نوويه ومعلومات وراثيه', doc1Scope);
      final testA4 = await runQuery('A4_negative_absent', 'ما هي عاصمة البرازيل في أمريكا الجنوبية؟', doc1Scope);

      // Test B: General Document Intents
      final testB1 = await runQuery('B1_summarize', 'لخص المستند', doc1Scope);
      final testB2 = await runQuery('B2_explain_file', 'اشرح لي الملف', doc1Scope);
      final testB3 = await runQuery('B3_key_points', 'ما أهم النقاط؟', doc1Scope);
      final testB4 = await runQuery('B4_key_concepts', 'استخرج أهم المفاهيم', doc1Scope);

      // Test C: Offline Chat persistence across DB close & reopen
      const offlineUserQuestion = 'اشرح لي دور البلاستيدات الخضراء في التمثيل الضوئي';
      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      await probeDb.into(probeDb.chatMessages).insert(
            ChatMessagesCompanion.insert(
              id: 'offline-user-msg-1',
              conversationId: convId,
              role: 'user',
              content: offlineUserQuestion,
              createdAt: nowMs,
            ),
          );
      final offlineChunks = await rag.retrieve(
        query: offlineUserQuestion,
        documentIds: doc1Scope,
        topK: 3,
      );
      final offlineReply = OfflineStudyResponder.buildReply(
        query: offlineUserQuestion,
        chunks: offlineChunks,
        isArabicUi: true,
        mode: 'chat',
      );
      await chatRepo.saveOfflineAssistantReply(
        conversationId: convId,
        response: offlineReply.response,
      );

      // Close SQLite DB completely and reopen from disk
      await probeDb.close();
      probeDb = AppDatabase(NativeDatabase(dbFile));
      lexical = AdaptiveLexicalSearchEngine(probeDb);
      docRepo = DocumentKnowledgeRepository(
        probeDb,
        probeStorage,
        const UnifiedExtractionPipeline(),
        searchEngine: lexical,
      );
      vectorStore = LocalVectorStoreService(probeDb);
      rag = HybridRagEngine(
        db: probeDb,
        lexicalEngine: lexical,
        vectorStore: vectorStore,
        gatewayClient: null,
      );
      chatRepo = AiChatRepository(probeDb, rag);

      final persistedMessages = await chatRepo.getMessages(convId);

      // Test D3/D4: Multi-document & strict document scoping
      final histFile = File(p.join(probeDir.path, 'history_arabic.md'))
        ..writeAsStringSync(
          '# الحضارة الأندلسية\n\n'
          'كانت قرطبة عاصمة الخلافة الأموية في الأندلس واشتهرت بجامع قرطبة الكبير ومكتباتها العلمية.\n',
        );
      final doc2 = await docRepo.importAndExtractDocument(
        sourcePath: histFile.path,
        titleOverride: 'الحضارة الأندلسية',
      );
      final testD3 = await runQuery(
        'D3_scoped_doc2_hit',
        'قرطبة الأندلسية ومكتباتها',
        <String>{doc2.documentId},
      );
      final testD4 = await runQuery(
        'D4_scoped_doc2_excludes_doc1',
        'البلاستيدات الخضراء ATP',
        <String>{doc2.documentId},
      );

      final probeReviewLogs = (await probeDb.select(probeDb.reviewLogs).get()).length;
      await probeDb.close();

      final liveReviewLogsAfter =
          (await liveDb.select(liveDb.reviewLogs).get()).length;

      return developer.ServiceExtensionResponse.result(
        jsonEncode(<String, Object?>{
          'platform': Platform.operatingSystem,
          'live_db': <String, Object?>{
            'user_version': liveUserVersion,
            'journal_mode': liveWal,
            'fk_violations': liveFkViolations,
            'review_logs_before': liveReviewLogsBefore,
            'review_logs_after': liveReviewLogsAfter,
          },
          'test_a_arabic_retrieval': <Object?>[testA1, testA2, testA3, testA4],
          'test_b_general_intents': <Object?>[testB1, testB2, testB3, testB4],
          'test_c_offline_chat_persistence': <String, Object?>{
            'conversation_id': convId,
            'persisted_messages_count': persistedMessages.length,
            'roles': persistedMessages.map((m) => m.role).toList(),
            'user_message_preserved': persistedMessages.any(
              (m) => m.role == 'user' && m.content == offlineUserQuestion,
            ),
            'assistant_reply_preserved': persistedMessages.any(
              (m) =>
                  m.role == 'assistant' &&
                  !m.abstained &&
                  m.citations.isNotEmpty,
            ),
            'assistant_citations_count': persistedMessages
                .where((m) => m.role == 'assistant')
                .fold<int>(0, (sum, m) => sum + m.citations.length),
          },
          'test_d_document_linking_and_scoping': <String, Object?>{
            'linked_docs_before_upload':
                convBeforeUpload?.selectedDocumentIds.length ?? -1,
            'linked_docs_after_auto_link':
                convAfterUpload?.selectedDocumentIds.length ?? -1,
            'doc1_id': doc1.documentId,
            'doc2_id': doc2.documentId,
            'scoped_doc2_hit': testD3,
            'scoped_doc2_excludes_doc1': testD4,
          },
          'probe_review_logs_count': probeReviewLogs,
        }),
      );
    },
  );
}
