import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/ai_gateway/data/android_attestation_service.dart';
import 'package:flashcard_quiz_app/features/ai_gateway/data/secure_ai_gateway_client.dart';
import 'package:flashcard_quiz_app/features/ai_generator/data/ai_flashcard_generator_service.dart';
import 'package:flashcard_quiz_app/features/ai_generator/domain/ai_flashcard_models.dart';
import 'package:flashcard_quiz_app/features/ai_generator/presentation/ai_draft_review_screen.dart';
import 'package:flashcard_quiz_app/features/ai_jobs/data/ai_job_manager.dart';
import 'package:flashcard_quiz_app/features/extraction/data/unified_extraction_pipeline.dart';
import 'package:flashcard_quiz_app/features/flashcards/data/flashcard_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_knowledge_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_storage_service.dart';
import 'package:flashcard_quiz_app/features/privacy/data/privacy_consent_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

class _FakeBridge implements AndroidAttestationBridge {
  @override
  Future<DeviceKeyAttestationInfo> ensureKeyPair({String? alias}) async {
    return const DeviceKeyAttestationInfo(
      exists: true,
      alias: 'test',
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
  group('Phase 4 AI Flashcard Generator E2E Integration', () {
    late Directory tempDir;
    late AppDatabase db;
    late DocumentKnowledgeRepository docRepo;
    late FlashcardRepository flashcardRepo;
    late PrivacyConsentService consentSvc;
    late AiJobManager jobManager;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('phase4_e2e_');
      db = AppDatabase(NativeDatabase.memory());
      docRepo = DocumentKnowledgeRepository(
        db,
        DocumentStorageService(rootDirProvider: () async => tempDir),
        const UnifiedExtractionPipeline(),
      );
      flashcardRepo = FlashcardRepository(db);
      consentSvc = PrivacyConsentService(db);
      jobManager = AiJobManager(db);
    });

    tearDown(() async {
      await db.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test(
      'enforces FREE_ONLY_MODE allowlist + consent gate, filters hallucinations via QA, saves via FlashcardRepository (FSRS-5 intact), and preserves cards & citations after deleting source document',
      () async {
        // 1. Import local document into Knowledge Base (single paragraph chunk)
        final mdFile = File(p.join(tempDir.path, 'biology_notes.md'))
          ..writeAsStringSync(
            'Photosynthesis converts sunlight, water, and carbon dioxide into glucose and oxygen inside chloroplasts.\n',
          );
        final imported =
            await docRepo.importAndExtractDocument(sourcePath: mdFile.path);
        final chunks = await (db.select(db.documentChunks)
              ..where((c) => c.documentId.equals(imported.documentId)))
            .get();
        expect(chunks, isNotEmpty);
        final targetChunkId = chunks.first.id;

        var httpCalls = 0;
        String? observedMode;
        final mockHttp = MockClient((req) async {
          httpCalls += 1;
          if (req.url.path == '/v1/auth/challenge') {
            return http.Response(jsonEncode({'nonce': 'n-123'}), 200);
          }
          if (req.url.path == '/v1/auth/attest') {
            return http.Response(
              jsonEncode({
                'access_token': 'jwt.test.token',
                'expires_in': 900,
                'key_security_level': 'strongbox',
                'hardware_backed_key': true,
              }),
              200,
            );
          }
          if (req.url.path == '/v1/ai/complete') {
            final reqBody = jsonDecode(req.body) as Map<String, dynamic>;
            observedMode = reqBody['mode'] as String?;
            expect(req.headers['x-user-ai-consent'], equals('granted'));

            // Return 1 grounded card + 1 hallucinated card to verify QA filtering
            final modelJson = jsonEncode({
              'cards': [
                {
                  'card_type': 'qa',
                  'question': 'What does photosynthesis produce inside chloroplasts?',
                  'answer': 'Glucose and oxygen from sunlight, water, and carbon dioxide.',
                  'explanation': 'Chloroplasts convert light energy into chemical energy stored in glucose.',
                  'difficulty': 'easy',
                  'language': 'en',
                  'source_chunk_id': targetChunkId,
                  'source_quote':
                      'Photosynthesis converts sunlight, water, and carbon dioxide into glucose and oxygen inside chloroplasts.',
                },
                {
                  'card_type': 'qa',
                  'question': 'Which metal powers chloroplasts?',
                  'answer': 'Liquid titanium isotopes in mitochondria.',
                  'explanation': 'Hallucination that must be rejected.',
                  'difficulty': 'hard',
                  'language': 'en',
                  'source_chunk_id': targetChunkId,
                  'source_quote': 'Liquid titanium isotopes power chloroplasts.',
                },
              ],
            });

            return http.Response(
              jsonEncode({
                'correlation_id': 'cid-p4-1',
                'provider_id': reqBody['provider_id'],
                'model_id': reqBody['model_id'],
                'policy_mode': 'FREE_ONLY_MODE',
                'failover_type': 'primary',
                'content': modelJson,
                'finish_reason': 'stop',
                'usage': {'inputTokens': 40, 'outputTokens': 80, 'totalTokens': 120},
              }),
              200,
            );
          }
          return http.Response('Not Found', 404);
        });

        final gatewayClient = SecureAiGatewayClient(
          baseUrl: 'https://staging.example.workers.dev',
          installId: 'install-p4-001',
          attestationBridge: _FakeBridge(),
          consentService: consentSvc,
          httpClient: mockHttp,
        );

        final generator = AiFlashcardGeneratorService(
          db: db,
          gatewayClient: gatewayClient,
          flashcardRepository: flashcardRepo,
          jobManager: jobManager,
        );

        // 2. Reject unapproved/paid model BEFORE any network call
        await expectLater(
          () => generator.generateFromDocument(
            documentId: imported.documentId,
            model: const ApprovedFreeModel(
              providerId: 'groq',
              modelId: 'qwen/qwen3.8-27b',
              displayName: 'Paid Groq',
              requiresGoogleFreeTierDisclosure: false,
            ),
          ),
          throwsA(isA<UnsupportedModelException>()),
        );
        expect(httpCalls, equals(0));

        // 3. Reject document transmission BEFORE user consent is granted
        final unoModel = ApprovedFreeModelCatalog.models
            .firstWhere((m) => m.providerId == 'unorouter');
        await expectLater(
          () => generator.generateFromDocument(
            documentId: imported.documentId,
            model: unoModel,
          ),
          throwsA(isA<ConsentRequiredException>()),
        );
        expect(httpCalls, equals(0));

        // 4. Grant required consents -> generate through Gateway (FREE_ONLY_MODE)
        await consentSvc.grantConsent(ConsentScope.aiProcessing);
        await consentSvc.grantConsent(ConsentScope.externalProviderSharing);

        final batch = await generator.generateFromDocument(
          documentId: imported.documentId,
          model: unoModel,
        );
        expect(observedMode, equals('FREE_ONLY_MODE'));
        expect(batch.totalCandidates, equals(2));
        expect(batch.acceptedDrafts.length, equals(1));
        expect(batch.rejections.length, equals(1));
        expect(batch.rejections.single.gate, equals(AiQaGate.grounding));

        // 5. Edit explanation & approve-save via existing FlashcardRepository
        final editedDraft = batch.acceptedDrafts.single.copyWith(
          explanation: 'Updated explanation verified by user.',
          status: AiDraftStatus.edited,
        );
        final savedIds = await generator.approveAndSaveDrafts(
          drafts: <AiFlashcardDraft>[editedDraft],
        );
        expect(savedIds.length, equals(1));
        final savedCardId = savedIds.single;

        // Verify FlashcardRepository + FSRS-5 state initialized untouched
        final storedCards = await flashcardRepo.watchFlashcards().first;
        final storedCard = storedCards.firstWhere((c) => c.id == savedCardId);
        expect(storedCard.fsrsState.algorithmVersion, equals('fsrs-5'));

        // 6. CRITICAL GATE: Delete the source document and verify approved card + metadata + citation snapshot survive!
        await docRepo.deleteDocument(imported.documentId);

        final cardsAfterDelete = await flashcardRepo.watchFlashcards().first;
        final cardAfterDelete =
            cardsAfterDelete.firstWhere((c) => c.id == savedCardId);
        expect(cardAfterDelete.question, equals(editedDraft.question));

        final provenance = await generator.getCardMetadataAndSources(savedCardId);
        expect(provenance.metadata, isNotNull);
        expect(provenance.metadata!.cardType, equals('qa'));
        expect(
          provenance.metadata!.explanation,
          equals('Updated explanation verified by user.'),
        );
        expect(provenance.sourceLinks.length, equals(1));
        final link = provenance.sourceLinks.single;
        expect(link.documentId, isNull); // ON DELETE SET NULL
        expect(link.chunkId, isNull); // ON DELETE SET NULL
        expect(link.documentTitleSnapshot, equals('biology_notes'));
        expect(link.documentSha256Snapshot, isNotEmpty);
        expect(
          link.sourceQuote,
          contains('Photosynthesis converts sunlight'),
        );
      },
    );

    testWidgets(
      'AiDraftReviewScreen allows editing explanation and saving approved drafts',
      (tester) async {
        List<AiFlashcardDraft>? savedDrafts;
        const draft = AiFlashcardDraft(
          draftId: 'd-1',
          cardType: AiCardType.qa,
          question: 'What is photosynthesis?',
          answer: 'Conversion of sunlight into glucose and oxygen.',
          explanation: 'Initial explanation',
          options: <String>[],
          difficulty: 'easy',
          language: 'en',
          documentId: 'doc-1',
          chunkId: 'chunk-1',
          documentTitleSnapshot: 'biology_notes',
          documentSha256Snapshot: 'sha',
          sourceLocatorJson: '{"page":1}',
          sourceQuote: 'Photosynthesis converts sunlight...',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: AiDraftReviewScreen(
              initialDrafts: const <AiFlashcardDraft>[draft],
              qaRejections: const <AiQaRejection>[],
              modelDisplayName: 'MiMo v2.6 Flash (UnoRouter Free)',
              onApproveAndSave: (approved) async {
                savedDrafts = approved;
                return <String>['card-1'];
              },
            ),
          ),
        );

        expect(find.text('What is photosynthesis?'), findsOneWidget);
        expect(find.text('Explanation: Initial explanation'), findsOneWidget);

        // Open edit dialog and update explanation
        await tester.tap(find.byTooltip('Edit'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Explanation'),
          'Refined user explanation',
        );
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();

        expect(
          find.text('Explanation: Refined user explanation'),
          findsOneWidget,
        );

        // Save approved draft
        await tester.tap(find.text('Save (1)'));
        await tester.pumpAndSettle();

        expect(savedDrafts, isNotNull);
        expect(savedDrafts!.single.explanation, equals('Refined user explanation'));
        expect(savedDrafts!.single.status, equals(AiDraftStatus.edited));
      },
    );
  });
}
