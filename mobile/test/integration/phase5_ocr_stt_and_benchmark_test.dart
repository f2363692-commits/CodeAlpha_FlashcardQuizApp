import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/ai_gateway/data/android_attestation_service.dart';
import 'package:flashcard_quiz_app/features/ai_gateway/data/secure_ai_gateway_client.dart';
import 'package:flashcard_quiz_app/features/ai_generator/data/ai_flashcard_generator_service.dart';
import 'package:flashcard_quiz_app/features/ai_generator/domain/ai_flashcard_models.dart';
import 'package:flashcard_quiz_app/features/ai_jobs/data/ai_job_manager.dart';
import 'package:flashcard_quiz_app/features/extraction/data/unified_extraction_pipeline.dart';
import 'package:flashcard_quiz_app/features/flashcards/data/flashcard_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_knowledge_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_storage_service.dart';
import 'package:flashcard_quiz_app/features/ocr_stt/data/hybrid_ocr_service.dart';
import 'package:flashcard_quiz_app/features/ocr_stt/data/hybrid_stt_service.dart';
import 'package:flashcard_quiz_app/features/ocr_stt/data/ocr_stt_ingestion_service.dart';
import 'package:flashcard_quiz_app/features/ocr_stt/domain/ocr_stt_benchmark.dart';
import 'package:flashcard_quiz_app/features/ocr_stt/domain/ocr_stt_models.dart';
import 'package:flashcard_quiz_app/features/privacy/data/privacy_consent_service.dart';
import 'package:flashcard_quiz_app/features/search/data/adaptive_lexical_search_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

class _FakeBridge implements AndroidAttestationBridge {
  @override
  Future<DeviceKeyAttestationInfo> ensureKeyPair({String? alias}) async {
    return const DeviceKeyAttestationInfo(
      exists: true,
      alias: 'p5',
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

class _StubLocalOcrEngine implements LocalOcrEngine {
  _StubLocalOcrEngine({required this.handler});

  @override
  String get engineId => 'tesseract_offline';
  @override
  bool get supportsArabic => true;
  @override
  bool get supportsEnglish => true;

  final Future<OcrEngineOutput> Function(OcrPageInput page) handler;

  @override
  Future<OcrEngineOutput> recognize(OcrPageInput page) => handler(page);
}

class _StubLocalSttEngine implements LocalSttEngine {
  _StubLocalSttEngine({required this.handler});

  @override
  String get engineId => 'local_offline_stt';
  @override
  bool get supportsArabic => true;
  @override
  bool get supportsEnglish => true;

  final Future<SttEngineOutput> Function(AudioSegmentInput seg) handler;

  @override
  Future<SttEngineOutput> transcribe(AudioSegmentInput segment) =>
      handler(segment);
}

void main() {
  group('Phase 5 OCR — Bilingual AR/EN, Low-Quality/Skewed, Multi-Page Scanned PDF & Policy', () {
    late AppDatabase db;
    late PrivacyConsentService consentSvc;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      consentSvc = PrivacyConsentService(db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'handles offline EN/AR OCR, low-quality skewed escalation with consent, multi-page scanned PDF Zero Silent Drop, and rejects paid models',
      () async {
        var httpCalls = 0;
        final mockHttp = MockClient((req) async {
          httpCalls += 1;
          if (req.url.path == '/v1/auth/challenge') {
            return http.Response(jsonEncode({'nonce': 'n-ocr'}), 200);
          }
          if (req.url.path == '/v1/auth/attest') {
            return http.Response(
              jsonEncode({
                'access_token': 'jwt.ocr.token',
                'expires_in': 900,
                'key_security_level': 'strongbox',
                'hardware_backed_key': true,
              }),
              200,
            );
          }
          if (req.url.path == '/v1/ai/multimodal') {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            expect(body['mode'], equals('FREE_ONLY_MODE'));
            expect(body['modality'], equals('image'));
            // Simulate page 2 Arabic skewed image recovered by Gemini Vision Free Tier; page 3 unreadable empty
            final b64 = body['data_base64'] as String;
            if (b64 == base64Encode(<int>[2, 2, 2])) {
              return http.Response.bytes(
                utf8.encode(
                  jsonEncode({
                    'correlation_id': 'cid-ocr-2',
                    'provider_id': 'google_ai_studio',
                    'model_id': 'gemini-3.5-flash-lite',
                    'policy_mode': 'FREE_ONLY_MODE',
                    'modality': 'image',
                    'content': 'المفتاح الأجنبي يضمن التكامل المرجعي بين الجداول.',
                    'usage': {'inputTokens': 20, 'outputTokens': 12, 'totalTokens': 32},
                  }),
                ),
                200,
                headers: const <String, String>{
                  'content-type': 'application/json; charset=utf-8',
                },
              );
            }
            return http.Response(
              jsonEncode({
                'correlation_id': 'cid-ocr-3',
                'provider_id': 'google_ai_studio',
                'model_id': 'gemini-3.5-flash-lite',
                'policy_mode': 'FREE_ONLY_MODE',
                'modality': 'image',
                'content': '',
                'usage': {'inputTokens': 10, 'outputTokens': 0, 'totalTokens': 10},
              }),
              200,
            );
          }
          return http.Response('Not Found', 404);
        });

        final gateway = SecureAiGatewayClient(
          baseUrl: 'https://staging.example.workers.dev',
          installId: 'install-p5-ocr',
          attestationBridge: _FakeBridge(),
          consentService: consentSvc,
          httpClient: mockHttp,
        );

        final localEngine = _StubLocalOcrEngine(
          handler: (page) async {
            if (page.unitIndex == 0) {
              return const OcrEngineOutput(
                text: 'Relational databases store data in structured tables.',
                confidence: 0.95,
                engineId: 'tesseract_offline',
                boundingBox: OcrBoundingBox(x: 10, y: 20, width: 400, height: 80),
                detectedLanguage: 'en',
              );
            }
            if (page.unitIndex == 1) {
              // Low confidence on skewed Arabic page -> triggers escalation when consent granted
              return const OcrEngineOutput(
                text: '???',
                confidence: 0.30,
                engineId: 'tesseract_offline',
                detectedLanguage: 'ar',
              );
            }
            throw StateError('Corrupt raster page 3');
          },
        );

        final ocrService = HybridOcrService(
          localEngine: localEngine,
          gatewayClient: gateway,
        );

        final pages = <OcrPageInput>[
          OcrPageInput(
            unitIndex: 0,
            pageNumber: 1,
            imageBytes: Uint8List.fromList(<int>[1, 1, 1]),
            mimeType: 'image/png',
          ),
          OcrPageInput(
            unitIndex: 1,
            pageNumber: 2,
            imageBytes: Uint8List.fromList(<int>[2, 2, 2]),
            mimeType: 'image/png',
            isLowQuality: true,
            skewDegrees: 11.5,
            expectedArabic: true,
          ),
          OcrPageInput(
            unitIndex: 2,
            pageNumber: 3,
            imageBytes: Uint8List.fromList(<int>[3, 3, 3]),
            mimeType: 'image/png',
          ),
        ];

        // 1. Paid/unapproved OCR model rejected immediately with 0 HTTP calls
        await expectLater(
          () => ocrService.processPages(
            pages: pages,
            allowCloudEscalation: true,
            cloudProviderId: 'google_ai_studio',
            cloudModelId: 'gemini-2.5-pro-paid',
          ),
          throwsA(isA<MultimodalPolicyViolationException>()),
        );
        expect(httpCalls, equals(0));

        // 2. Without consent: 0 HTTP calls, page 1 succeeds offline, page 2 logs WARN_OCR_CONSENT_REQUIRED
        final noConsentRes = await ocrService.processPages(
          pages: pages,
          allowCloudEscalation: true,
        );
        expect(httpCalls, equals(0));
        expect(noConsentRes.units[0].succeeded, isTrue);
        expect(noConsentRes.units[0].escalatedToCloud, isFalse);
        expect(noConsentRes.units[1].warnings, contains('WARN_OCR_CONSENT_REQUIRED'));
        expect(noConsentRes.units[1].warnings, contains('WARN_OCR_LOW_QUALITY_IMAGE'));
        expect(noConsentRes.units[1].warnings, contains('WARN_OCR_SKEWED_IMAGE'));
        expect(noConsentRes.units[2].succeeded, isFalse);
        expect(noConsentRes.units[2].warnings, contains('WARN_OCR_UNIT_UNRECOVERED'));

        // 3. Grant explicit multimodal OCR consents -> page 2 recovers via verified free Gemini Vision; page 3 recorded as failed (Zero Silent Drop!)
        await consentSvc.grantConsent(ConsentScope.aiProcessing);
        await consentSvc.grantConsent(ConsentScope.externalProviderSharing);
        await consentSvc.grantConsent(ConsentScope.cloudOcrProcessing);
        await consentSvc.grantConsent(ConsentScope.googleAiStudioFreeTierDisclosure);

        final consentedRes = await ocrService.processPages(
          pages: pages,
          allowCloudEscalation: true,
        );
        expect(consentedRes.totalUnits, equals(3));
        expect(consentedRes.extractedUnits, equals(2));
        expect(consentedRes.failedUnits, equals(1));
        expect(consentedRes.units[1].succeeded, isTrue);
        expect(consentedRes.units[1].escalatedToCloud, isTrue);
        expect(consentedRes.units[1].text, contains('التكامل المرجعي'));
        final loc2 = jsonDecode(consentedRes.units[1].sourceLocatorJson)
            as Map<String, dynamic>;
        expect(loc2['page'], equals(2));
        expect(loc2['skew_degrees'], equals(11.5));
      },
    );
  });

  group('Phase 5 STT — Chunked Long Audio, Noise Handling, Paid Rejection & E2E AI Generator Integration', () {
    late Directory tempDir;
    late AppDatabase db;
    late DocumentKnowledgeRepository docRepo;
    late FlashcardRepository flashcardRepo;
    late PrivacyConsentService consentSvc;
    late AdaptiveLexicalSearchEngine searchEngine;
    late OcrSttIngestionService ingestionSvc;
    late AiJobManager jobManager;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('phase5_stt_');
      db = AppDatabase(NativeDatabase.memory());
      searchEngine = AdaptiveLexicalSearchEngine(db);
      docRepo = DocumentKnowledgeRepository(
        db,
        DocumentStorageService(rootDirProvider: () async => tempDir),
        const UnifiedExtractionPipeline(),
        searchEngine: searchEngine,
      );
      flashcardRepo = FlashcardRepository(db);
      consentSvc = PrivacyConsentService(db);
      ingestionSvc = OcrSttIngestionService(db, searchEngine: searchEngine);
      jobManager = AiJobManager(db);
    });

    tearDown(() async {
      await db.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test(
      'chunks long .aac audio with timestamps, flags noisy audio, rejects Groq Whisper, ingests into KB + Search, and generates grounded flashcards via Phase 4 AI Generator',
      () async {
        // 1. Split a 3-minute (180,000ms) .aac audio stream into overlapping 60s chunks
        const splitter = AudioSegmentSplitter(chunkDurationMs: 60000, overlapMs: 2000);
        final rawAudio = Uint8List.fromList(List<int>.generate(1800, (i) => i % 256));
        final segments = splitter.splitBytes(
          audioBytes: rawAudio,
          totalDurationMs: 180000,
          audioFormat: 'aac',
          mimeType: 'audio/aac',
          estimatedSnrDb: 6.5, // noisy recording (< 10 dB)
        );
        expect(segments.length, greaterThanOrEqualTo(3));
        expect(segments.first.startMs, equals(0));
        expect(segments.last.endMs, equals(180000));

        final localStt = _StubLocalSttEngine(
          handler: (seg) async {
            if (seg.segmentIndex == 0) {
              return const SttEngineOutput(
                transcript:
                    'SQLite WAL mode allows concurrent readers while a writer commits transactions safely.',
                confidence: 0.88,
                engineId: 'local_offline_stt',
                detectedLanguage: 'en',
              );
            }
            if (seg.segmentIndex == 1) {
              return const SttEngineOutput(
                transcript: 'وضع الكتابة المسبقة WAL يسمح بالقراءة المتزامنة بأمان.',
                confidence: 0.84,
                engineId: 'local_offline_stt',
                detectedLanguage: 'ar',
              );
            }
            // Segment 2+ fails locally to test Zero Silent Drop on partial audio failure
            throw StateError('Heavy background static in segment ${seg.segmentIndex}');
          },
        );

        final sttService = HybridSttService(localEngine: localStt);

        // 2. Reject Groq Whisper paid audio model in FREE_ONLY_MODE
        await expectLater(
          () => sttService.transcribeSegments(
            segments: segments,
            allowCloudEscalation: true,
            cloudProviderId: 'groq',
            cloudModelId: 'whisper-large-v3',
          ),
          throwsA(isA<MultimodalPolicyViolationException>()),
        );

        // 3. Offline transcription works with 0 network calls, flags WARN_AUDIO_HIGH_NOISE, and records failed chunks explicitly
        final sttRes = await sttService.transcribeSegments(
          segments: segments,
          allowCloudEscalation: false,
        );
        expect(sttRes.extractedSegments, equals(2));
        expect(sttRes.failedSegments, equals(segments.length - 2));
        expect(sttRes.warnings, contains('WARN_AUDIO_HIGH_NOISE'));
        expect(sttRes.warnings, contains('WARN_STT_CHUNK_FAILED_RECOVERABLE'));

        // 4. Import .aac placeholder document & ingest STT transcript chunks into Knowledge Base + Lexical Search
        final aacFile = File(p.join(tempDir.path, 'lecture_wal.aac'))
          ..writeAsBytesSync(rawAudio);
        final imported =
            await docRepo.importAndExtractDocument(sourcePath: aacFile.path);
        await ingestionSvc.ingestSttBatch(
          documentId: imported.documentId,
          batch: sttRes,
        );

        // Verify Zero Silent Drop in document_unit_reports & searchability via LexicalSearchEngine
        final reports = await docRepo.getUnitReports(imported.documentId);
        expect(reports.where((r) => r.unitType == 'audio_segment').length, equals(segments.length));

        final arHits = await searchEngine.search('القراءة المتزامنة');
        expect(arHits, isNotEmpty);
        final enHits = await searchEngine.search('SQLite WAL concurrent');
        expect(enHits, isNotEmpty);

        // 5. E2E Integration with Phase 4 AI Flashcard Generator -> saves via FlashcardRepository & preserves audio timestamp after document deletion!
        final chunks = await docRepo.getChunks(imported.documentId);
        final firstSttChunk = chunks.firstWhere(
          (c) => c.contentType == 'stt_transcript_segment',
        );

        final mockHttp = MockClient((req) async {
          if (req.url.path == '/v1/auth/challenge') {
            return http.Response(jsonEncode({'nonce': 'n-p5'}), 200);
          }
          if (req.url.path == '/v1/auth/attest') {
            return http.Response(
              jsonEncode({
                'access_token': 'jwt.p5.token',
                'expires_in': 900,
                'key_security_level': 'strongbox',
                'hardware_backed_key': true,
              }),
              200,
            );
          }
          if (req.url.path == '/v1/ai/complete') {
            return http.Response(
              jsonEncode({
                'correlation_id': 'cid-p5-gen',
                'provider_id': 'unorouter',
                'model_id': 'mimo-v2.6-flash:free',
                'policy_mode': 'FREE_ONLY_MODE',
                'failover_type': 'primary',
                'content': jsonEncode({
                  'cards': [
                    {
                      'card_type': 'qa',
                      'question': 'What does SQLite WAL mode allow during writes?',
                      'answer': 'Concurrent readers while a writer commits transactions safely.',
                      'explanation': 'WAL separates readers from the write-ahead log.',
                      'difficulty': 'easy',
                      'language': 'en',
                      'source_chunk_id': firstSttChunk.id,
                      'source_quote':
                          'SQLite WAL mode allows concurrent readers while a writer commits transactions safely.',
                    },
                  ],
                }),
                'finish_reason': 'stop',
                'usage': {'inputTokens': 30, 'outputTokens': 40, 'totalTokens': 70},
              }),
              200,
            );
          }
          return http.Response('Not Found', 404);
        });

        await consentSvc.grantConsent(ConsentScope.aiProcessing);
        await consentSvc.grantConsent(ConsentScope.externalProviderSharing);

        final gateway = SecureAiGatewayClient(
          baseUrl: 'https://staging.example.workers.dev',
          installId: 'install-p5-e2e',
          attestationBridge: _FakeBridge(),
          consentService: consentSvc,
          httpClient: mockHttp,
        );

        final generator = AiFlashcardGeneratorService(
          db: db,
          gatewayClient: gateway,
          flashcardRepository: flashcardRepo,
          jobManager: jobManager,
        );

        final unoModel = ApprovedFreeModelCatalog.models
            .firstWhere((m) => m.providerId == 'unorouter');
        final batch = await generator.generateFromDocument(
          documentId: imported.documentId,
          model: unoModel,
          maxChunks: 1,
        );
        expect(batch.acceptedDrafts.length, equals(1));

        final savedIds = await generator.approveAndSaveDrafts(
          drafts: batch.acceptedDrafts,
        );
        expect(savedIds.length, equals(1));

        // Delete the source audio document -> verify approved card + audio timestamp locator survive!
        await docRepo.deleteDocument(imported.documentId);
        final provenance = await generator.getCardMetadataAndSources(savedIds.single);
        expect(provenance.sourceLinks.length, equals(1));
        final locator = jsonDecode(provenance.sourceLinks.single.sourceLocatorJson)
            as Map<String, dynamic>;
        expect(locator['start_ms'], equals(0));
        expect(locator['end_ms'], equals(60000));
        expect(locator['audio_format'], equals('aac'));
      },
    );
  });

  group('Phase 5 CER / WER Benchmark Metrics', () {
    test('computes exact Arabic, English, and Mixed CER and WER accurately', () {
      const metrics = OcrSttBenchmarkMetrics();

      // Exact match after Arabic diacritic/Alef normalization -> CER=0, WER=0
      expect(
        metrics.computeCer('قَوَاعِدُ الْبَيَانَاتِ', 'قواعد البيانات'),
        equals(0.0),
      );
      expect(
        metrics.computeWer('المفتاح الأساسي Primary Key', 'المفتاح الاساسي primary key'),
        equals(0.0),
      );

      // Single word substitution in 4-word English sentence -> WER = 0.25
      expect(
        metrics.computeWer(
          'primary key identifies rows',
          'primary key locates rows',
        ),
        closeTo(0.25, 0.0001),
      );

      final summary = metrics.summarize(
        engineId: 'hybrid_ocr_free_only',
        modality: 'ocr',
        offlineCapable: true,
        supportsArabic: true,
        zeroCostVerified: true,
        scores: const <BenchmarkSampleScore>[
          BenchmarkSampleScore(
            sampleId: 'ar-clean-1',
            language: 'ar',
            condition: 'clean',
            cer: 0.02,
            wer: 0.05,
            latencyMs: 320,
          ),
          BenchmarkSampleScore(
            sampleId: 'en-clean-1',
            language: 'en',
            condition: 'clean',
            cer: 0.01,
            wer: 0.02,
            latencyMs: 210,
          ),
        ],
      );
      expect(summary.avgCer, closeTo(0.015, 0.0001));
      expect(summary.avgWer, closeTo(0.035, 0.0001));
      expect(summary.avgLatencyMs, closeTo(265.0, 0.1));
    });
  });
}
