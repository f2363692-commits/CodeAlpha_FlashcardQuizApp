import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/ai_chat/data/ai_chat_repository.dart';
import 'package:flashcard_quiz_app/features/ai_gateway/data/android_attestation_service.dart';
import 'package:flashcard_quiz_app/features/ai_gateway/data/secure_ai_gateway_client.dart';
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

class _FakeAttestationBridge implements AndroidAttestationBridge {
  @override
  Future<DeviceKeyAttestationInfo> ensureKeyPair({String? alias}) async {
    return const DeviceKeyAttestationInfo(
      exists: true,
      alias: 'final-test',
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
  test(
    'Scenarios A–E: Open-ended Arabic/English cloud routing, pasted text, grounded RAG, general fallback with zero invented citations, and multi-turn follow-ups',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final tmpDir = await Directory.systemTemp.createTemp('open_ended_ai_');
      addTearDown(() async {
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      });

      final consent = PrivacyConsentService(db);
      await consent.grantConsent(ConsentScope.aiProcessing);
      await consent.grantConsent(ConsentScope.externalProviderSharing);
      await consent.grantConsent(ConsentScope.googleAiStudioFreeTierDisclosure);

      final capturedRequests = <Map<String, dynamic>>[];

      http.Response jsonUtf8(Map<String, dynamic> data) => http.Response(
            jsonEncode(data),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );

      final mockHttp = MockClient((req) async {
        if (req.url.path.endsWith('/v1/auth/challenge')) {
          return jsonUtf8({'nonce': 'n-1', 'expires_in_seconds': 120});
        }
        if (req.url.path.endsWith('/v1/auth/attest')) {
          return jsonUtf8({
            'access_token': 'jwt-test',
            'expires_in': 900,
            'key_security_level': 'strongbox',
            'hardware_backed_key': true,
          });
        }
        if (req.url.path.endsWith('/v1/ai/complete')) {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          capturedRequests.add(body);
          final msgs = (body['messages'] as List).cast<Map<String, dynamic>>();
          final sys = msgs.first['content'] as String;
          final user = msgs.last['content'] as String;

          if (user.contains('SOURCE_CHUNKS:')) {
            final match = RegExp(r'\[CHUNK_ID=([^\s|]+)').firstMatch(user);
            final cid = match?.group(1) ?? 'missing';
            return jsonUtf8({
              'provider_id': body['provider_id'],
              'model_id': body['model_id'],
              'content': jsonEncode({
                'abstained': false,
                'answer':
                    'يشرح المستند أن التمثيل الضوئي يحدث في البلاستيدات الخضراء لإنتاج الجلوكوز والأكسجين.',
                'citations': [
                  {
                    'chunk_id': cid,
                    'source_quote':
                        'التمثيل الضوئي عملية حيوية تحدث في البلاستيدات الخضراء',
                  },
                ],
              }),
            });
          }

          if (sys.contains('does not contain sufficient information')) {
            return jsonUtf8({
              'provider_id': body['provider_id'],
              'model_id': body['model_id'],
              'content':
                  'لا يحتوي المستند المرفوع على معلومات كافية حول هذا الموضوع. ومن المعرفة العامة: عاصمة اليابان هي طوكيو.',
            });
          }

          if (user.contains('AES') && user.contains('RSA')) {
            return jsonUtf8({
              'provider_id': body['provider_id'],
              'model_id': body['model_id'],
              'content':
                  'AES هو تشفير متماثل (Symmetric) سريع جدًا يستخدم نفس المفتاح، بينما RSA هو تشفير غير متماثل (Asymmetric) يستخدم مفتاحًا عامًا ومفتاحًا خاصًا.',
            });
          }

          return jsonUtf8({
            'provider_id': body['provider_id'],
            'model_id': body['model_id'],
            'content':
                'الذكاء الاصطناعي (AI) هو مجال في علوم الحاسب يمكّن الأنظمة من التعلم والاستدلال وحل المشكلات.',
          });
        }
        return http.Response('Not Found', 404);
      });

      final gateway = SecureAiGatewayClient(
        baseUrl: 'https://gateway.example.test',
        installId: 'install-test-1',
        attestationBridge: _FakeAttestationBridge(),
        consentService: consent,
        httpClient: mockHttp,
      );

      final lexical = AdaptiveLexicalSearchEngine(db);
      final vectorStore = LocalVectorStoreService(db, gatewayClient: gateway);
      final rag = HybridRagEngine(
        db: db,
        lexicalEngine: lexical,
        vectorStore: vectorStore,
        gatewayClient: gateway,
      );
      final chatRepo = AiChatRepository(db, rag);
      final assistant = AiStudyAssistantService(db, rag);

      // Scenario A: General Arabic question with NO uploaded document
      final convId = await chatRepo.createConversation(
        title: 'نقاش عام',
        selectedDocumentIds: const <String>[],
      );
      final replyA = await chatRepo.sendMessage(
        conversationId: convId,
        userText: 'ما هو الذكاء الاصطناعي؟',
        allowOpenEndedChat: true,
      );
      expect(replyA.abstained, isFalse);
      expect(replyA.content, contains('الذكاء الاصطناعي'));
      expect(replyA.citations, isEmpty);
      expect(
        (capturedRequests.last['messages'] as List).first['content'],
        contains('LANGUAGE REQUIREMENT: The user wrote in Arabic'),
      );

      // Scenario E: Follow-up question preserves multi-turn conversation history
      final replyE = await chatRepo.sendMessage(
        conversationId: convId,
        userText: 'ما الفرق بين AES و RSA؟',
        allowOpenEndedChat: true,
      );
      expect(replyE.content, contains('AES'));
      expect(replyE.content, contains('RSA'));
      final sentMsgsE = (capturedRequests.last['messages'] as List);
      expect(sentMsgsE.length, greaterThanOrEqualTo(4));

      // Scenario B: Pasted text in Study Assistant without uploading a document
      final replyB = await assistant.explainTopic(
        topic: 'اشرح هذا النص: الشبكات العصبية تتكون من طبقات متصلة تتعلم الأوزان.',
        documentIds: const <String>{},
        allowOpenEnded: true,
      );
      expect(replyB.abstained, isFalse);
      expect(replyB.answer, isNotEmpty);

      // Upload Arabic document for Scenarios C & D
      final docRepo = DocumentKnowledgeRepository(
        db,
        DocumentStorageService(rootDirProvider: () async => tmpDir),
        const UnifiedExtractionPipeline(),
        searchEngine: lexical,
      );
      final bioFile = File(p.join(tmpDir.path, 'bio.md'))
        ..writeAsStringSync(
          '# الأحياء\n\nالتمثيل الضوئي عملية حيوية تحدث في البلاستيدات الخضراء لإنتاج الجلوكوز.\n',
        );
      final doc = await docRepo.importAndExtractDocument(sourcePath: bioFile.path);
      await chatRepo.updateSelectedDocuments(convId, <String>[doc.documentId]);

      // Scenario C: Uploaded document exists & relevant chunk retrieved
      final replyC = await chatRepo.sendMessage(
        conversationId: convId,
        userText: 'اشرح لي التمثيل الضوئي',
        allowOpenEndedChat: true,
      );
      expect(replyC.abstained, isFalse);
      expect(replyC.citations, isNotEmpty);
      expect(replyC.content, contains('البلاستيدات الخضراء'));

      // Scenario D: Uploaded document exists, NO relevant passage -> discloses absence & answers from general knowledge with 0 invented citations
      final replyD = await chatRepo.sendMessage(
        conversationId: convId,
        userText: 'ما هي عاصمة اليابان؟',
        allowOpenEndedChat: true,
      );
      expect(replyD.abstained, isFalse);
      expect(replyD.citations, isEmpty);
      expect(replyD.content, contains('لا يحتوي المستند المرفوع'));

      // Scenario F (Live Device Regression): Arabic overview/quiz/source-count prompts
      // ("كم في مصادر", "اشرح لي النص", "سوي لي منه اختبار") over multiple ENGLISH
      // PDF + MP3/STT sources (including garbled cover header in chunk 0).
      final multiConvId = await chatRepo.createConversation(
        title: 'اشرح لي النص',
        selectedDocumentIds: const <String>[],
      );
      final enPdf = File(p.join(tmpDir.path, 'Entrepreneurship_IT.md'))
        ..writeAsStringSync(
          'Entrepreneurship for Information Technology\n'
          'لΎمϋلأ\u038d ةدΎϳر تΎموϠόمϟ\u038d\n\n'
          'Chapter 1: Innovation & Venture Creation\n'
          'Technology entrepreneurship combines opportunity recognition, MVP validation, and scalable software architecture to build sustainable ventures.\n',
        );
      final mp3Intro = File(p.join(tmpDir.path, '01_copyright.txt'))
        ..writeAsStringSync(
          'Welcome to the audio program for The Complete Guide to the TOEFL Test.',
        );
      final mp3Listening = File(p.join(tmpDir.path, '02_listening_preview_test.txt'))
        ..writeAsStringSync(
          'Listening preview test. Section 1 tests comprehension of academic lectures on ecosystem balance and photosynthesis.',
        );
      final d1 = await docRepo.importAndExtractDocument(sourcePath: mp3Intro.path);
      final d2 = await docRepo.importAndExtractDocument(sourcePath: mp3Listening.path);
      final d3 = await docRepo.importAndExtractDocument(sourcePath: enPdf.path);
      await chatRepo.updateSelectedDocuments(
        multiConvId,
        <String>[d1.documentId, d2.documentId, d3.documentId],
      );

      for (final arPrompt in const <String>[
        'كم في مصادر',
        'اشرح لي النص',
        'سوي لي منه اختبار',
      ]) {
        final reply = await chatRepo.sendMessage(
          conversationId: multiConvId,
          userText: arPrompt,
          allowOpenEndedChat: true,
        );
        final lastMsgs = capturedRequests.last['messages'] as List;
        final userPayload = lastMsgs.last['content'] as String;
        expect(userPayload, contains('ATTACHED_SOURCES (3):'));
        expect(userPayload, contains('SOURCE_CHUNKS:'));
        expect(userPayload, contains('01_copyright'));
        expect(userPayload, contains('02_listening_preview_test'));
        expect(userPayload, contains('Entrepreneurship_IT'));
        expect(reply.abstained, isFalse);
        expect(reply.citations, isNotEmpty);
      }
    },
  );
}
