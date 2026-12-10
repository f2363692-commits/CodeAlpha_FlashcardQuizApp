import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/ai_chat/presentation/widgets/rich_markdown_message.dart';
import 'package:flashcard_quiz_app/features/ai_gateway/data/android_attestation_service.dart';
import 'package:flashcard_quiz_app/features/ai_gateway/data/secure_ai_gateway_client.dart';
import 'package:flashcard_quiz_app/features/ai_generator/domain/ai_flashcard_models.dart';
import 'package:flashcard_quiz_app/features/privacy/data/privacy_consent_service.dart';
import 'package:flashcard_quiz_app/features/professor/domain/professor_models.dart';
import 'package:flashcard_quiz_app/features/professor/presentation/professor_mode_controls.dart';
import 'package:flashcard_quiz_app/features/rag/data/hybrid_rag_engine.dart';
import 'package:flashcard_quiz_app/features/rag/data/local_vector_store_service.dart';
import 'package:flashcard_quiz_app/features/search/data/adaptive_lexical_search_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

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
  group('Phase 4 RichMarkdownMessage BiDi, Selection, Math & Table Rendering', () {
    testWidgets(
      'Renders dynamic per-paragraph RTL/LTR, nested lists, bold+code, links, equations, and tall tables on 360x780 without overflow in Dark & Light themes',
      (tester) async {
        const complexMd = r'''
# تحليل الخوارزميات Algorithm Analysis

تعمل خوارزمية البحث باستخدام **`binary_search_tree`** مع تعقيد زمني `$O(n \log n)$` وتحتفظ بالمعرف `snake_case_identifier` دون تشويه.

This English paragraph explains **nested bold `AES-256`** and ~~deprecated~~ patterns with [Spec Link](https://example.org/spec).

---

- المستوى الأول في القائمة
  - عنصر فرعي متداخل مع `inline_key`
  1. خطوة مرقمة متداخلة

$$
\frac{a + b}{c} = \sum_{i=1}^{n} x_i^2 \approx \Omega(n)
$$

| المفهوم Concept | الشرح التفصيلي والممتد عبر عدة أسطر |
| --- | --- |
| **FSRS-5** | يعتمد على الاستقرار والجهد مع معاملات متعددة `R(t, S)` ويتطلب تغليف النص داخل خلية الجدول دون اقتصاص الارتفاع حتى مع النصوص الطويلة باللغتين العربية والإنجليزية. |

```python
def search(items, target):
    # unclosed streaming fence intentionally omitted
    return target in items
''';

        for (final brightness in [Brightness.light, Brightness.dark]) {
          tester.view.physicalSize = const Size(360, 780);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(
                useMaterial3: true,
                brightness: brightness,
              ),
              locale: const Locale('en'),
              supportedLocales: const [Locale('en'), Locale('ar')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: const Scaffold(
                body: SingleChildScrollView(
                  padding: EdgeInsets.all(12),
                  child: RichMarkdownMessage(markdown: complexMd),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Continuous SelectionArea wraps the whole message (no WidgetSpan inside RichText!)
          expect(find.byType(SelectionArea), findsOneWidget);
          expect(find.byType(Divider), findsOneWidget);
          expect(find.byType(DataTable), findsOneWidget);

          // Ensure no WidgetSpan placeholder breaks copy/selection
          final richTexts = tester.widgetList<RichText>(find.byType(RichText));
          for (final rt in richTexts) {
            expect(
              rt.text.visitChildren((span) => span is! WidgetSpan),
              isTrue,
            );
          }

          // Equation converted offline to readable Unicode without raw \frac/\sum
          expect(find.textContaining('∑'), findsOneWidget);
          expect(find.textContaining('Ω(n)'), findsOneWidget);

          // Unclosed streaming code fence still rendered cleanly with Copy button
          expect(find.text('python'), findsOneWidget);
          expect(find.text('Copy'), findsOneWidget);

          // Underscore identifier preserved without italic corruption
          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is Text &&
                  (w.textSpan?.toPlainText() ?? '').contains('snake_case_identifier'),
            ),
            findsOneWidget,
          );

          expect(tester.takeException(), isNull);
        }
      },
    );

    test('detectTextDirection separates Arabic, English, and mixed sentences accurately', () {
      expect(
        RichMarkdownMessage.detectTextDirection('مقدمة في تشفير البيانات باستخدام AES-256'),
        equals(TextDirection.rtl),
      );
      expect(
        RichMarkdownMessage.detectTextDirection('Using FSRS-5 algorithm for spaced repetition'),
        equals(TextDirection.ltr),
      );
    });

    test('latexToReadableUnicode converts fractions, roots, sums, and super/subscripts', () {
      final res = RichMarkdownMessage.latexToReadableUnicode(
        r'\frac{E}{c^2} = \sqrt{m_0^2 c^2 + p^2} \leq \sum_{i=1}^{n} x_i',
      );
      expect(res, contains('E/c²'));
      expect(res, contains('√('));
      expect(res, contains('≤'));
      expect(res, contains('∑'));
      expect(res, contains('xᵢ'));
    });

    testWidgets(
      'ProfessorVerifiedCitationsBlock renders BiDi-isolated mixed filenames and Arabic/English quotes cleanly',
      (tester) async {
        const cits = <RagCitation>[
          RagCitation(
            documentId: 'd1',
            chunkId: 'c1',
            documentTitle: 'Hybrid_RAG_Architecture_v2.pdf',
            sourceLocatorJson: '{"page":4,"section":"RRF Ranking"}',
            sourceQuote: 'يدمج البحث المعجمي والدلالي عبر خوارزمية RRF.',
            relevanceScore: 0.92,
          ),
        ];

        final line = ProfessorSourceFormatter.formatCitationLine(cits.first, true);
        expect(line, contains('\u2068Hybrid_RAG_Architecture_v2.pdf\u2069'));
        expect(line, contains('ص 4'));

        await tester.pumpWidget(
          const MaterialApp(
            locale: Locale('ar'),
            supportedLocales: [Locale('en'), Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: Padding(
                  padding: EdgeInsets.all(12),
                  child: ProfessorVerifiedCitationsBlock(citations: cits),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('المصادر الموثّقة:'), findsOneWidget);
        expect(find.byType(SelectableText), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Phase 4 Truncated JSON Recovery in HybridRagEngine', () {
    test('Recovers partial answer and completed citations when LLM JSON truncates mid-stream', () async {
      final db = AppDatabase.forTesting();
      final tempDir = await Directory.systemTemp.createTemp('phase4_rag_json_');
      try {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await db.into(db.documents).insert(
              DocumentsCompanion.insert(
                id: 'doc-1',
                title: 'Encryption Guide',
                originalName: 'enc.txt',
                fileExt: '.txt',
                mimeType: 'text/plain',
                sizeBytes: 200,
                checksumSha256: 'sha-doc-1',
                localPath: '${tempDir.path}/enc.txt',
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db.into(db.documentChunks).insert(
              DocumentChunksCompanion.insert(
                id: 'chunk-real-1',
                documentId: 'doc-1',
                chunkIndex: 0,
                contentType: 'text',
                rawText:
                    'AES-256 uses a 256-bit key for symmetric encryption across modern systems.',
                normalizedText:
                    'aes 256 uses a 256 bit key for symmetric encryption across modern systems',
                tokenCountEst: const Value(14),
                sourceLocatorJson: '{"page":1}',
                extractionConfidence: const Value(1.0),
                createdAt: now,
              ),
            );

        final searchEngine = AdaptiveLexicalSearchEngine(db);
        await searchEngine.indexDocument('doc-1');
        final consent = PrivacyConsentService(db);
        await consent.grantConsent(ConsentScope.aiProcessing);
        await consent.grantConsent(ConsentScope.externalProviderSharing);
        await consent.grantConsent(
          ConsentScope.googleAiStudioFreeTierDisclosure,
        );

        // Simulated truncated JSON response (cut off inside second citation object)
        const truncatedPayload =
            '{"answer": "يستخدم معيار AES-256 مفتاحًا بطول 256 بت للتشفير المتماثل.", '
            '"abstained": false, '
            '"citations": [{"chunk_id": "chunk-real-1", "source_quote": "AES-256 uses a 256-bit key"}, '
            '{"chunk_id": "chunk-truncated-';

        final mockClient = MockClient((req) async {
          if (req.url.path == '/v1/auth/challenge') {
            return http.Response(jsonEncode({'nonce': 'n-test'}), 200);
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
          return http.Response(
            jsonEncode(<String, Object?>{
              'provider_id': 'google_ai_studio',
              'model_id': ApprovedFreeModelCatalog.defaultModel.modelId,
              'content': truncatedPayload,
            }),
            200,
            headers: const {'content-type': 'application/json'},
          );
        });

        final gateway = SecureAiGatewayClient(
          baseUrl: 'https://gateway.invalid',
          installId: 'inst-1',
          attestationBridge: _FakeBridge(),
          consentService: consent,
          httpClient: mockClient,
          requirePlayIntegrity: false,
        );

        final engine = HybridRagEngine(
          db: db,
          lexicalEngine: searchEngine,
          vectorStore: LocalVectorStoreService(db),
          gatewayClient: gateway,
        );

        final res = await engine.answerGrounded(
          query: 'ما هو طول مفتاح AES-256؟',
          model: ApprovedFreeModelCatalog.defaultModel,
          documentIds: const <String>{'doc-1'},
        );

        expect(res.abstained, isFalse);
        expect(res.answer, contains('AES-256'));
        expect(res.citations.length, equals(1));
        expect(res.citations.first.chunkId, equals('chunk-real-1'));
      } finally {
        await db.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });
  });
}
