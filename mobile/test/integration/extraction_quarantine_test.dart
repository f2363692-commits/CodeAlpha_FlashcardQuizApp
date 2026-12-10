import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/ai_gateway/data/android_attestation_service.dart';
import 'package:flashcard_quiz_app/features/ai_gateway/data/secure_ai_gateway_client.dart';
import 'package:flashcard_quiz_app/features/ai_generator/data/ai_flashcard_generator_service.dart';
import 'package:flashcard_quiz_app/features/ai_generator/domain/ai_flashcard_models.dart';
import 'package:flashcard_quiz_app/features/ai_jobs/data/ai_job_manager.dart';
import 'package:flashcard_quiz_app/features/extraction/data/extraction_quality_evaluator.dart';
import 'package:flashcard_quiz_app/features/extraction/data/unified_extraction_pipeline.dart';
import 'package:flashcard_quiz_app/features/flashcards/data/flashcard_repository.dart';
import 'package:flashcard_quiz_app/features/interactive_quiz/data/interactive_quiz_repository.dart';
import 'package:flashcard_quiz_app/features/interactive_quiz/data/quiz_generation_service.dart';
import 'package:flashcard_quiz_app/features/interactive_quiz/domain/quiz_models.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/content_coverage_analyzer.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_knowledge_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_storage_service.dart';
import 'package:flashcard_quiz_app/features/nlp/domain/structure_aware_chunker.dart';
import 'package:flashcard_quiz_app/features/nlp/domain/text_preprocessor.dart';
import 'package:flashcard_quiz_app/features/privacy/data/privacy_consent_service.dart';
import 'package:flashcard_quiz_app/features/professor/data/professor_mode_service.dart';
import 'package:flashcard_quiz_app/features/rag/data/hybrid_rag_engine.dart';
import 'package:flashcard_quiz_app/features/rag/data/local_vector_store_service.dart';
import 'package:flashcard_quiz_app/features/search/data/adaptive_lexical_search_engine.dart';
import 'package:flutter_test/flutter_test.dart';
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
  late Directory tempDir;
  late AppDatabase db;
  late DocumentStorageService docStorage;
  late AdaptiveLexicalSearchEngine searchEngine;
  late DocumentKnowledgeRepository docRepo;
  late ContentCoverageAnalyzer coverageAnalyzer;
  late HybridRagEngine ragEngine;
  late ProfessorModeService professorService;
  late QuizGenerationService quizService;
  late InteractiveQuizRepository quizRepo;
  late PrivacyConsentService consentService;
  late AiFlashcardGeneratorService flashcardGenerator;

  String fixturePath(String name) {
    final direct = p.join('test', 'fixtures', 'extraction_benchmark', name);
    if (File(direct).existsSync()) return direct;
    return p.join('mobile', 'test', 'fixtures', 'extraction_benchmark', name);
  }

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phase2_quarantine_');
    db = AppDatabase.forTesting();
    docStorage = DocumentStorageService(rootDirProvider: () async => tempDir);
    searchEngine = AdaptiveLexicalSearchEngine(db, dualIndexForParity: true);
    docRepo = DocumentKnowledgeRepository(
      db,
      docStorage,
      const UnifiedExtractionPipeline(),
      searchEngine: searchEngine,
      chunker: const StructureAwareChunker(),
    );
    coverageAnalyzer = ContentCoverageAnalyzer(db);
    final vectorStore = LocalVectorStoreService(db);
    ragEngine = HybridRagEngine(
      db: db,
      lexicalEngine: searchEngine,
      vectorStore: vectorStore,
    );
    professorService = ProfessorModeService(db, ragEngine);
    quizService = QuizGenerationService(db);
    quizRepo = InteractiveQuizRepository(db);
    consentService = PrivacyConsentService(db);
    final gateway = SecureAiGatewayClient(
      baseUrl: 'https://gateway.invalid',
      installId: 'test-install',
      attestationBridge: _FakeBridge(),
      consentService: consentService,
      requirePlayIntegrity: false,
    );
    flashcardGenerator = AiFlashcardGeneratorService(
      db: db,
      gatewayClient: gateway,
      flashcardRepository: FlashcardRepository(db),
      jobManager: AiJobManager(db),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('ExtractionQualityEvaluator & Arabic Presentation Forms', () {
    const evaluator = ExtractionQualityEvaluator();
    const preprocessor = TextPreprocessor();

    test('passes clean Arabic, English, and mixed technical text', () {
      final res = evaluator.evaluate(
        'خوارزمية البحث الثنائي (Binary Search) تعمل بزمن O(log n) على المصفوفات المرتبة.',
      );
      expect(res.isQuarantined, isFalse);
      expect(res.qualityScore, greaterThanOrEqualTo(0.75));
      expect(res.warningCodes, isEmpty);
    });

    test('quarantines PUA/replacement chars >= 3%', () {
      final res = evaluator.evaluate(
        'Network protocol \uE012\uE013\uFFFD packet header frame payload control data.',
      );
      expect(res.isQuarantined, isTrue);
      expect(res.warningCodes, contains('WARN_LOW_CHAR_VALIDITY'));
    });

    test('quarantines UTF-8/Latin-1 mojibake', () {
      final res = evaluator.evaluate(
        'Ø§Ù„Ø°ÙƒØ§Ø¡ Ø§Ù„Ø§ØµØ·Ù†Ø§Ø¹ÙŠ ÙŠØ¹ØªÙ…Ø¯ Ø¹Ù„Ù‰ Ø§Ù„Ø¨ÙŠØ§Ù†Ø§Øª.',
      );
      expect(res.isQuarantined, isTrue);
      expect(res.warningCodes, contains('WARN_ENCODING_MOJIBAKE'));
    });

    test('quarantines detached Arabic glyph runs and reversed medial ة', () {
      final detached = evaluator.evaluate(
        'ا ل ذ ك ا ء ا ل ا ص ط ن ا ع ي ي ت ع ل م م ن ا ل ب ي ا ن ا ت',
      );
      expect(detached.isQuarantined, isTrue);
      expect(detached.warningCodes, contains('WARN_DETACHED_ARABIC_GLYPHS'));

      final reversed = evaluator.evaluate(
        'ةساردلا ةيبرعلا ةعباتملا ةيمقرلا في ملعلا',
      );
      expect(reversed.isQuarantined, isTrue);
      expect(reversed.warningCodes, contains('WARN_REVERSED_ARABIC_ORDER'));
    });

    test(
        'canonicalizes Arabic Presentation Forms in search normalization without mutating rawText',
        () {
      const pres = '\uFE8D\uFEDF\uFEAC\uFEDB\uFE8E\uFE80';
      final normalized = preprocessor.normalizeForSearch(pres);
      expect(normalized, equals('الذكاء'));
      final assessment = evaluator.evaluate(pres);
      expect(
        assessment.warningCodes,
        contains('WARN_ARABIC_PRESENTATION_FORMS'),
      );
    });
  });

  group('End-to-End Per-Unit Extraction Quarantine', () {
    test(
        '04_custom_font_garbled.pdf is NOT falsely marked extracted and produces 0 leaked chunks',
        () async {
      final outcome = await docRepo.importAndExtractDocument(
        sourcePath: fixturePath('04_custom_font_garbled.pdf'),
      );
      final res = outcome.extractionResult!;

      expect(res.extractionStatus, isNot('extracted'));
      expect(res.extractedUnits, equals(0));
      expect(
        res.warnings.join(' '),
        anyOf(
          contains('WARN_ARABIC_FONT_GARBLE'),
          contains('WARN_QUARANTINED_UNIT'),
        ),
      );

      final hits = await searchEngine.search('protocol network');
      expect(hits, isEmpty);

      final ragHits = await ragEngine.retrieve(
        query: 'protocol',
        documentIds: <String>{outcome.documentId},
      );
      expect(ragHits, isEmpty);

      await expectLater(
        () => quizRepo.generateOfflineQuizFromDocument(
          documentId: outcome.documentId,
        ),
        throwsStateError,
      );

      await consentService.grantConsent(ConsentScope.aiProcessing);
      await consentService.grantConsent(ConsentScope.externalProviderSharing);
      await consentService.grantConsent(
        ConsentScope.googleAiStudioFreeTierDisclosure,
      );
      await expectLater(
        () => flashcardGenerator.generateFromDocument(
          documentId: outcome.documentId,
          model: ApprovedFreeModelCatalog.defaultModel,
          requestedTypes: const <AiCardType>[AiCardType.qa],
        ),
        throwsStateError,
      );
    });

    test(
        '04b_arabic_presentation_forms.pdf preserves rawText while indexing canonical Arabic for search',
        () async {
      final outcome = await docRepo.importAndExtractDocument(
        sourcePath: fixturePath('04b_arabic_presentation_forms.pdf'),
      );
      final chunks = await docRepo.getChunks(outcome.documentId);
      expect(chunks, isNotEmpty);

      // rawText retains original PDF glyphs; normalizedText is canonical Arabic
      expect(chunks.first.normalizedText, contains('قواعد البيانات'));
      final hits = await searchEngine.search('قواعد البيانات');
      expect(hits, isNotEmpty);
      expect(hits.first.documentId, equals(outcome.documentId));
    });

    test(
        'Per-unit quarantine blocks garbled chunk while keeping healthy chunk in the same file',
        () async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      const docId = 'mixed-quarantine-doc';
      await db.into(db.documents).insert(
            DocumentsCompanion.insert(
              id: docId,
              title: 'Mixed Page Quality Doc',
              originalName: 'mixed.pdf',
              fileExt: '.pdf',
              mimeType: 'application/pdf',
              sizeBytes: 1024,
              checksumSha256: 'mixed-sha256-001',
              localPath: p.join(tempDir.path, 'mixed.pdf'),
              extractionStatus: const Value('partial'),
              totalUnits: const Value(2),
              extractedUnits: const Value(1),
              createdAt: now,
              updatedAt: now,
            ),
          );

      const healthyChunkId = 'chunk-healthy-1';
      const garbledChunkId = 'chunk-garbled-2';

      await db.into(db.documentChunks).insert(
            DocumentChunksCompanion.insert(
              id: healthyChunkId,
              documentId: docId,
              chunkIndex: 0,
              contentType: 'text',
              rawText:
                  'Relational database normalization eliminates redundant storage through third normal form (3NF).',
              normalizedText:
                  'relational database normalization eliminates redundant storage through third normal form 3nf',
              tokenCountEst: const Value(12),
              sourceLocatorJson: '{"page":1}',
              extractionConfidence: const Value(0.98),
              createdAt: now,
            ),
          );

      await db.into(db.documentChunks).insert(
            DocumentChunksCompanion.insert(
              id: garbledChunkId,
              documentId: docId,
              chunkIndex: 1,
              contentType: 'text',
              rawText:
                  'Xyzqwegarble \uE001\uE002\uFFFD\uE003\uE004\uFFFD corrupted glyph stream text token.',
              normalizedText: 'xyzqwegarble corrupted glyph stream text token',
              tokenCountEst: const Value(9),
              sourceLocatorJson: '{"page":2}',
              extractionConfidence: const Value(0.15),
              needsVisualAi: const Value(true),
              createdAt: now,
            ),
          );

      await searchEngine.indexDocument(docId);

      // 1. ContentCoverageAnalyzer detects garbled chunk explicitly
      final coverage = await coverageAnalyzer.analyzeDocument(docId);
      expect(coverage.garbledChunkIds, contains(garbledChunkId));
      expect(coverage.garbledChunkIds, isNot(contains(healthyChunkId)));

      // 2. Lexical search returns healthy chunk, NEVER garbled chunk
      final healthyHits = await searchEngine.search('normalization redundant');
      expect(healthyHits.map((h) => h.chunkId), contains(healthyChunkId));

      final garbledHits = await searchEngine.search('xyzqwegarble');
      expect(garbledHits, isEmpty);

      // 3. HybridRagEngine retrieves ONLY healthy chunk
      final ragHealthy = await ragEngine.retrieve(
        query: 'database normalization',
        documentIds: const <String>{docId},
      );
      expect(ragHealthy.map((r) => r.chunkId), contains(healthyChunkId));
      expect(ragHealthy.map((r) => r.chunkId), isNot(contains(garbledChunkId)));

      final ragGarbled = await ragEngine.retrieve(
        query: 'xyzqwegarble',
        documentIds: const <String>{docId},
      );
      expect(ragGarbled, isEmpty);

      // 4. ProfessorModeService excludes garbled content & reports warning
      final profile = await professorService.buildScopedProfile(
        const <String>{docId},
      );
      expect(
        profile.unextractedWarnings.join(' '),
        contains('WARN_QUARANTINED_UNIT'),
      );
      expect(profile.keyConcepts.join(' '), isNot(contains('xyzqwegarble')));

      // 5. QuizGenerationService builds questions from healthy unit only
      final quizBundle = await quizService.generateBundle(
        const QuizSetupConfig(
          selectionMode: QuizTypeSelectionMode.singleType,
          selectedTypes: <QuizQuestionType>[QuizQuestionType.trueFalse],
          difficultyMode: QuizDifficultyMode.medium,
          questionCount: 2,
          sourceKind: QuizSourceKind.documents,
          documentIds: <String>[docId],
        ),
      );
      expect(quizBundle.questions, isNotEmpty);
      for (final q in quizBundle.questions) {
        expect(q.prompt, isNot(contains('xyzqwegarble')));
        expect(q.prompt, isNot(contains('\uE001')));
      }
    });
  });
}
