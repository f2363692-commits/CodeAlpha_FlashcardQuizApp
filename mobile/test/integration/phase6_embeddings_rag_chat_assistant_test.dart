import 'dart:convert';
import 'dart:io';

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
import 'package:flashcard_quiz_app/features/rag/data/hybrid_rag_engine.dart';
import 'package:flashcard_quiz_app/features/rag/data/local_vector_store_service.dart';
import 'package:flashcard_quiz_app/features/search/data/adaptive_lexical_search_engine.dart';
import 'package:flashcard_quiz_app/features/study_assistant/data/ai_study_assistant_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

class _FakeBridge implements AndroidAttestationBridge {
  @override
  Future<DeviceKeyAttestationInfo> ensureKeyPair({String? alias}) async {
    return const DeviceKeyAttestationInfo(
      exists: true,
      alias: 'p6',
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

http.Response _utf8Json(Map<String, Object?> body, {int status = 200}) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: const <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}

void main() {
  group('Phase 6 Embeddings, Float32 BLOB, Zero-Downtime Reindexing & Policy', () {
    late Directory tempDir;
    late AppDatabase db;
    late DocumentKnowledgeRepository docRepo;
    late PrivacyConsentService consentSvc;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('phase6_emb_');
      db = AppDatabase(NativeDatabase.memory());
      docRepo = DocumentKnowledgeRepository(
        db,
        DocumentStorageService(rootDirProvider: () async => tempDir),
        const UnifiedExtractionPipeline(),
      );
      consentSvc = PrivacyConsentService(db);
    });

    tearDown(() async {
      await db.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test(
      'measures empirical L2 norm, enforces consent & FREE_ONLY_MODE, stores Float32 BLOBs offline, and supports Zero-Downtime Reindexing',
      () async {
        // 1. Verify empirical L2 norm check (never assumes unit norm!)
        final nonUnit = Float32VectorCodec.normalizeIfNeeded(<double>[3.0, 4.0]);
        expect(nonUnit.wasAlreadyUnit, isFalse);
        expect(nonUnit.observedNorm, closeTo(5.0, 1e-5));
        expect(Float32VectorCodec.computeL2Norm(nonUnit.normalized), closeTo(1.0, 1e-5));

        final md = File(p.join(tempDir.path, 'bilingual_db.md'))
          ..writeAsStringSync(
            'المفتاح الأساسي Primary Key يحدد كل صف بشكل فريد.\n',
          );
        final imported = await docRepo.importAndExtractDocument(sourcePath: md.path);

        var httpCalls = 0;
        final mockHttp = MockClient((req) async {
          httpCalls += 1;
          if (req.url.path == '/v1/auth/challenge') {
            return _utf8Json({'nonce': 'n-emb'});
          }
          if (req.url.path == '/v1/auth/attest') {
            return _utf8Json({
              'access_token': 'jwt.emb.token',
              'expires_in': 900,
              'key_security_level': 'strongbox',
              'hardware_backed_key': true,
            });
          }
          if (req.url.path == '/v1/ai/embed') {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            expect(body['mode'], equals('FREE_ONLY_MODE'));
            final dim = (body['output_dimensionality'] as int?) ?? 4;
            final vec = List<double>.generate(dim, (i) => i == 0 ? 3.0 : 4.0 / dim);
            return _utf8Json({
              'correlation_id': 'cid-emb',
              'provider_id': 'google_ai_studio',
              'model_id': 'gemini-embedding-001',
              'observed_dimensions': dim,
              'observed_l2_norms': [Float32VectorCodec.computeL2Norm(vec)],
              'embeddings': [vec],
            });
          }
          return http.Response('Not Found', 404);
        });

        final gateway = SecureAiGatewayClient(
          baseUrl: 'https://staging.example.workers.dev',
          installId: 'install-p6-emb',
          attestationBridge: _FakeBridge(),
          consentService: consentSvc,
          httpClient: mockHttp,
        );
        final vectorStore = LocalVectorStoreService(db, gatewayClient: gateway);

        // 2. Reject paid embedding model with 0 HTTP calls
        await expectLater(
          () => vectorStore.indexDocumentWithGateway(
            documentId: imported.documentId,
            model: const ApprovedEmbeddingModel(
              providerId: 'openrouter',
              modelId: 'openai/text-embedding-3-large',
            ),
          ),
          throwsA(isA<EmbeddingPolicyException>()),
        );
        expect(httpCalls, equals(0));

        // 3. Reject without explicit consent (0 HTTP calls)
        await expectLater(
          () => vectorStore.indexDocumentWithGateway(
            documentId: imported.documentId,
          ),
          throwsA(isA<ConsentRequiredException>()),
        );
        expect(httpCalls, equals(0));

        // 4. Grant consent -> index in space 1 (4-dim)
        await consentSvc.grantConsent(ConsentScope.aiProcessing);
        await consentSvc.grantConsent(ConsentScope.externalProviderSharing);
        await consentSvc.grantConsent(ConsentScope.googleAiStudioFreeTierDisclosure);

        final space1 = await vectorStore.indexDocumentWithGateway(
          documentId: imported.documentId,
          outputDimensionality: 4,
        );
        expect((await vectorStore.getActiveSpace())!.id, equals(space1));

        // Offline semantic search works with 0 additional HTTP calls
        final callsBeforeOffline = httpCalls;
        final hits1 = await vectorStore.semanticSearch(
          queryVector: <double>[3.0, 1.0, 1.0, 1.0],
        );
        expect(httpCalls, equals(callsBeforeOffline));
        expect(hits1.length, equals(1));
        expect(hits1.first.cosineScore, greaterThan(0.95));

        // 5. Zero-Downtime Reindexing to a new 8-dim space
        final space2 = await vectorStore.indexDocumentWithGateway(
          documentId: imported.documentId,
          outputDimensionality: 8,
          zeroDowntimeRebuild: true,
        );
        expect(space2, isNot(equals(space1)));
        final active = await vectorStore.getActiveSpace();
        expect(active!.id, equals(space2));
        expect(active.dimensions, equals(8));
      },
    );
  });

  group('Phase 6 Hybrid RAG, AI Chat Persistence, Study Assistant & Abstention', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('phase6_rag_chat_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test(
      'Hybrid RAG Recall@5/MRR@10, abstention & hallucination blocking, multi-conversation AI Chat restart persistence, and AI Study Assistant 5 modes',
      () async {
        final dbFile = File(p.join(tempDir.path, 'phase6_v5.sqlite'));
        var db = AppDatabase(NativeDatabase(dbFile));
        var searchEngine = AdaptiveLexicalSearchEngine(db);
        var docRepo = DocumentKnowledgeRepository(
          db,
          DocumentStorageService(rootDirProvider: () async => tempDir),
          const UnifiedExtractionPipeline(),
          searchEngine: searchEngine,
        );
        var consentSvc = PrivacyConsentService(db);
        await consentSvc.grantConsent(ConsentScope.aiProcessing);
        await consentSvc.grantConsent(ConsentScope.externalProviderSharing);

        // Import 2 separate documents: Doc A (Biology) & Doc B (Databases)
        final bioFile = File(p.join(tempDir.path, 'biology.md'))
          ..writeAsStringSync(
            '# Photosynthesis\n\n'
            'Photosynthesis converts sunlight, water, and carbon dioxide into glucose and oxygen inside chloroplasts.\n',
          );
        final dbNotesFile = File(p.join(tempDir.path, 'databases.md'))
          ..writeAsStringSync(
            '# Keys and Integrity\n\n'
            'A Primary Key uniquely identifies each row, whereas a Foreign Key enforces referential integrity between tables.\n'
            'المفتاح الأساسي يحدد كل صف بشكل فريد بينما المفتاح الأجنبي يضمن التكامل المرجعي.\n',
          );

        final bioDoc = await docRepo.importAndExtractDocument(sourcePath: bioFile.path);
        final dbDoc = await docRepo.importAndExtractDocument(sourcePath: dbNotesFile.path);

        final bioChunks = await docRepo.getChunks(bioDoc.documentId);
        final dbChunks = await docRepo.getChunks(dbDoc.documentId);
        final dbSections = await docRepo.getSections(dbDoc.documentId);

        // Index semantic vectors locally (completely offline!)
        var vectorStore = LocalVectorStoreService(db);
        final spaceId = await vectorStore.createSpace(
          providerId: 'google_ai_studio',
          modelId: 'gemini-embedding-001',
          observedDimensions: 3,
          isL2Normalized: true,
        );
        for (final c in bioChunks) {
          await vectorStore.upsertChunkVector(
            spaceId: spaceId,
            documentId: bioDoc.documentId,
            chunkId: c.id,
            rawVector: <double>[1.0, 0.0, 0.0], // Biology direction
          );
        }
        for (final c in dbChunks) {
          await vectorStore.upsertChunkVector(
            spaceId: spaceId,
            documentId: dbDoc.documentId,
            chunkId: c.id,
            rawVector: <double>[0.0, 1.0, 0.0], // Databases direction
          );
        }

        var llmCalls = 0;
        var returnFabricatedCitation = false;
        final mockHttp = MockClient((req) async {
          if (req.url.path == '/v1/auth/challenge') {
            return _utf8Json({'nonce': 'n-rag'});
          }
          if (req.url.path == '/v1/auth/attest') {
            return _utf8Json({
              'access_token': 'jwt.rag.token',
              'expires_in': 900,
              'key_security_level': 'strongbox',
              'hardware_backed_key': true,
            });
          }
          if (req.url.path == '/v1/ai/complete') {
            llmCalls += 1;
            final reqBody = jsonDecode(req.body) as Map<String, dynamic>;
            expect(reqBody['mode'], equals('FREE_ONLY_MODE'));
            final userMsg =
                ((reqBody['messages'] as List).last as Map)['content'] as String;

            if (returnFabricatedCitation) {
              return _utf8Json({
                'correlation_id': 'cid-fab',
                'provider_id': reqBody['provider_id'],
                'model_id': reqBody['model_id'],
                'policy_mode': 'FREE_ONLY_MODE',
                'failover_type': 'primary',
                'content': jsonEncode({
                  'abstained': false,
                  'answer': 'Fabricated claim from non-existent source.',
                  'citations': [
                    {
                      'chunk_id': 'non-existent-chunk-999',
                      'source_quote': 'Invented quote',
                    },
                  ],
                }),
                'finish_reason': 'stop',
                'usage': {'inputTokens': 20, 'outputTokens': 20, 'totalTokens': 40},
              });
            }

            // Extract first valid CHUNK_ID from SOURCE_CHUNKS prompt
            final match = RegExp(r'\[CHUNK_ID=([^\s|]+)').firstMatch(userMsg);
            final validChunkId = match?.group(1) ?? '';
            return _utf8Json({
              'correlation_id': 'cid-rag-ok',
              'provider_id': reqBody['provider_id'],
              'model_id': reqBody['model_id'],
              'policy_mode': 'FREE_ONLY_MODE',
              'failover_type': 'primary',
              'content': jsonEncode({
                'abstained': false,
                'answer': 'Grounded explanation directly supported by the selected source.',
                'citations': [
                  {
                    'chunk_id': validChunkId,
                    'source_quote': 'Verified excerpt from source document.',
                  },
                ],
              }),
              'finish_reason': 'stop',
              'usage': {'inputTokens': 40, 'outputTokens': 30, 'totalTokens': 70},
            });
          }
          return http.Response('Not Found', 404);
        });

        final gateway = SecureAiGatewayClient(
          baseUrl: 'https://staging.example.workers.dev',
          installId: 'install-p6-rag',
          attestationBridge: _FakeBridge(),
          consentService: consentSvc,
          httpClient: mockHttp,
        );

        var ragEngine = HybridRagEngine(
          db: db,
          lexicalEngine: searchEngine,
          vectorStore: vectorStore,
          gatewayClient: gateway,
        );

        // 1. Hybrid Retrieval Quality: Recall@5 & MRR@10 on Arabic + English queries
        final arRetrieved = await ragEngine.retrieve(
          query: 'المفتاح الأساسي التكامل المرجعي',
          queryVector: <double>[0.0, 1.0, 0.0],
        );
        expect(arRetrieved, isNotEmpty);
        expect(arRetrieved.first.documentId, equals(dbDoc.documentId));
        final recall5 = RetrievalQualityEvaluator.recallAtK(
          retrievedChunkIds: arRetrieved.map((c) => c.chunkId).toList(),
          relevantChunkIds: dbChunks.map((c) => c.id).toSet(),
          k: 5,
        );
        final mrr10 = RetrievalQualityEvaluator.mrrAtK(
          retrievedChunkIds: arRetrieved.map((c) => c.chunkId).toList(),
          relevantChunkIds: dbChunks.map((c) => c.id).toSet(),
          k: 10,
        );
        expect(recall5, greaterThan(0.0));
        expect(mrr10, equals(1.0));

        // 2. Abstention Test A: Unsupported topic abstains with 0 LLM calls!
        final unoModel = ApprovedFreeModelCatalog.models
            .firstWhere((m) => m.providerId == 'unorouter');
        final abstainRes = await ragEngine.answerGrounded(
          query: 'Quantum rocket propulsion on Mars',
          model: unoModel,
          documentIds: <String>{bioDoc.documentId},
          queryVector: <double>[0.0, 0.0, 1.0],
        );
        expect(abstainRes.abstained, isTrue);
        expect(abstainRes.citations, isEmpty);
        expect(llmCalls, equals(0));

        // 3. Abstention Test B: Fabricated citation from LLM is rejected & converted to abstention!
        returnFabricatedCitation = true;
        final fabRes = await ragEngine.answerGrounded(
          query: 'Photosynthesis chloroplasts glucose',
          model: unoModel,
          documentIds: <String>{bioDoc.documentId},
          queryVector: <double>[1.0, 0.0, 0.0],
        );
        expect(fabRes.abstained, isTrue);
        expect(fabRes.citations, isEmpty);
        expect(fabRes.abstentionReason, equals('REJECTED_MISSING_OR_FABRICATED_CITATIONS'));
        returnFabricatedCitation = false;

        // 4. AI Chat: 2 independent document-scoped conversations + restart persistence across DB reopen!
        var chatRepo = AiChatRepository(db, ragEngine);
        final convBioId = await chatRepo.createConversation(
          title: 'Biology Chat',
          selectedDocumentIds: <String>[bioDoc.documentId],
          model: unoModel,
        );
        final convDbId = await chatRepo.createConversation(
          title: 'Databases Chat',
          selectedDocumentIds: <String>[dbDoc.documentId],
          model: unoModel,
        );

        final bioReply = await chatRepo.sendMessage(
          conversationId: convBioId,
          userText: 'Explain photosynthesis in chloroplasts',
          queryVector: <double>[1.0, 0.0, 0.0],
        );
        expect(bioReply.abstained, isFalse);
        expect(bioReply.citations.single.documentId, equals(bioDoc.documentId));

        // Asking about Databases inside Biology-scoped chat MUST abstain (zero cross-doc leak!)
        final crossDocReply = await chatRepo.sendMessage(
          conversationId: convBioId,
          userText: 'المفتاح الأجنبي Foreign Key',
          queryVector: <double>[0.0, 1.0, 0.0],
        );
        expect(crossDocReply.abstained, isTrue);

        // Close & reopen SQLite DB to verify 100% restart persistence!
        await db.close();
        db = AppDatabase(NativeDatabase(dbFile));
        addTearDown(db.close);
        searchEngine = AdaptiveLexicalSearchEngine(db);
        vectorStore = LocalVectorStoreService(db);
        consentSvc = PrivacyConsentService(db);
        final reopenedGateway = SecureAiGatewayClient(
          baseUrl: 'https://staging.example.workers.dev',
          installId: 'install-p6-rag',
          attestationBridge: _FakeBridge(),
          consentService: consentSvc,
          httpClient: mockHttp,
        );
        ragEngine = HybridRagEngine(
          db: db,
          lexicalEngine: searchEngine,
          vectorStore: vectorStore,
          gatewayClient: reopenedGateway,
        );
        chatRepo = AiChatRepository(db, ragEngine);

        final restoredConvs = await chatRepo.listConversations();
        expect(restoredConvs.length, equals(2));
        final restoredMsgs = await chatRepo.getMessages(convBioId);
        expect(restoredMsgs.length, equals(4)); // 2 user + 2 assistant
        expect(restoredMsgs[1].citations.single.documentId, equals(bioDoc.documentId));

        // Manage & delete Conversation 2 cleanly
        await chatRepo.renameConversation(convDbId, 'SQL Keys Chat');
        expect((await chatRepo.getConversation(convDbId))!.title, equals('SQL Keys Chat'));
        await chatRepo.deleteConversation(convDbId);
        expect((await chatRepo.listConversations()).length, equals(1));

        // 5. AI Study Assistant — all 5 grounded modes + read-only FSRS insights
        final assistant = AiStudyAssistantService(db, ragEngine);
        final explainRes = await assistant.explainTopic(
          topic: 'Photosynthesis',
          documentIds: <String>{bioDoc.documentId},
          model: unoModel,
          queryVector: <double>[1.0, 0.0, 0.0],
        );
        expect(explainRes.abstained, isFalse);

        final simplifyRes = await assistant.simplifyConcept(
          concept: 'Primary Key',
          documentIds: <String>{dbDoc.documentId},
          model: unoModel,
          queryVector: <double>[0.0, 1.0, 0.0],
        );
        expect(simplifyRes.abstained, isFalse);

        final qaRes = await assistant.answerFromMaterial(
          question: 'What does a Foreign Key enforce?',
          documentIds: <String>{dbDoc.documentId},
          model: unoModel,
          queryVector: <double>[0.0, 1.0, 0.0],
        );
        expect(qaRes.abstained, isFalse);

        final compareRes = await assistant.compareConcepts(
          conceptA: 'Primary Key',
          conceptB: 'Foreign Key',
          documentIds: <String>{dbDoc.documentId},
          model: unoModel,
          queryVector: <double>[0.0, 1.0, 0.0],
        );
        expect(compareRes.abstained, isFalse);

        final sumRes = await assistant.summarizeSection(
          documentId: dbDoc.documentId,
          sectionId: dbSections.first.id,
          model: unoModel,
        );
        expect(sumRes.abstained, isFalse);

        final insights = await assistant.getStudyInsights();
        expect(insights.totalReviewedEvents, equals(0));

        await db.close();
      },
    );
  });
}
