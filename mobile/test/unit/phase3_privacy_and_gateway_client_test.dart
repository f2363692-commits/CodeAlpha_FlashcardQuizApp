import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/ai_gateway/data/android_attestation_service.dart';
import 'package:flashcard_quiz_app/features/ai_gateway/data/secure_ai_gateway_client.dart';
import 'package:flashcard_quiz_app/features/privacy/data/privacy_consent_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _FakeAttestationBridge implements AndroidAttestationBridge {
  _FakeAttestationBridge({
    this.securityLevel = KeySecurityLevel.strongbox,
    this.playIntegrityOk = true,
  });

  final KeySecurityLevel securityLevel;
  final bool playIntegrityOk;
  final List<String> signedPayloads = <String>[];

  @override
  Future<DeviceKeyAttestationInfo> ensureKeyPair({String? alias}) async {
    return DeviceKeyAttestationInfo(
      exists: true,
      alias: alias ?? 'flashcard_gateway_install_ec_p256',
      algorithm: 'EC',
      keySize: 256,
      securityLevel: securityLevel,
      isInsideSecureHardware: securityLevel.isHardwareBacked,
      privateKeyExportable: false,
      androidApiLevel: 35,
      publicKeySpkiBase64: 'MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEFakePublicKey==',
      publicKeySha256: 'deadbeef0123456789',
    );
  }

  @override
  Future<DeviceKeyAttestationInfo> getKeySecurityInfo({String? alias}) =>
      ensureKeyPair(alias: alias);

  @override
  Future<String> signPayload(String payload, {String? alias}) async {
    signedPayloads.add(payload);
    return base64Encode(utf8.encode('sig:${payload.length}'));
  }

  @override
  Future<bool> verifySignatureLocal(
    String payload,
    String signatureBase64, {
    String? alias,
  }) async {
    return signatureBase64 == base64Encode(utf8.encode('sig:${payload.length}'));
  }

  @override
  Future<PlayIntegrityTokenResult> requestPlayIntegrityToken({
    required String nonce,
    int? cloudProjectNumber,
  }) async {
    if (!playIntegrityOk) {
      return const PlayIntegrityTokenResult(
        ok: false,
        errorCode: -9,
        errorMessage: 'PLAY_STORE_NOT_FOUND',
      );
    }
    return PlayIntegrityTokenResult(
      ok: true,
      token: 'mock-play-integrity-token:$nonce',
    );
  }

  @override
  Future<bool> deleteKeyPair({String? alias}) async => true;
}

void main() {
  group('Phase 3 PrivacyConsentService', () {
    late AppDatabase db;
    late PrivacyConsentService consentService;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      consentService = PrivacyConsentService(db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'blocks external document transmission until all mandatory consents are explicitly granted, and blocks again immediately upon revocation',
      () async {
        // 1. Initially blocked for google_ai_studio with document content
        await expectLater(
          () => consentService.assertConsentForTransmission(
            providerId: 'google_ai_studio',
            includesDocumentContent: true,
          ),
          throwsA(
            isA<ConsentRequiredException>().having(
              (e) => e.missingScopes,
              'missingScopes',
              containsAll(<ConsentScope>[
                ConsentScope.aiProcessing,
                ConsentScope.externalProviderSharing,
                ConsentScope.googleAiStudioFreeTierDisclosure,
              ]),
            ),
          ),
        );

        // 2. Grant AI processing + external sharing -> openrouter passes, google still requires Free Tier disclosure
        await consentService.grantConsent(ConsentScope.aiProcessing);
        await consentService.grantConsent(ConsentScope.externalProviderSharing);

        await consentService.assertConsentForTransmission(
          providerId: 'openrouter',
          includesDocumentContent: true,
        );

        await expectLater(
          () => consentService.assertConsentForTransmission(
            providerId: 'google_ai_studio',
            includesDocumentContent: true,
          ),
          throwsA(
            isA<ConsentRequiredException>().having(
              (e) => e.missingScopes,
              'missingScopes',
              equals(<ConsentScope>[
                ConsentScope.googleAiStudioFreeTierDisclosure,
              ]),
            ),
          ),
        );

        // 3. Grant Google Free Tier disclosure -> google passes
        await consentService.grantConsent(
          ConsentScope.googleAiStudioFreeTierDisclosure,
        );
        await consentService.assertConsentForTransmission(
          providerId: 'google_ai_studio',
          includesDocumentContent: true,
        );

        // 4. Revoke external provider sharing -> immediately blocks future transmissions
        final effect = await consentService.revokeConsent(
          ConsentScope.externalProviderSharing,
        );
        expect(effect.blocksFutureTransmissions, isTrue);
        expect(effect.preservesOfflineData, isTrue);
        expect(effect.deletesPreviouslySentExternalData, isFalse);

        await expectLater(
          () => consentService.assertConsentForTransmission(
            providerId: 'google_ai_studio',
            includesDocumentContent: true,
          ),
          throwsA(isA<ConsentRequiredException>()),
        );
      },
    );
  });

  group('Phase 3 SecureAiGatewayClient', () {
    late AppDatabase db;
    late PrivacyConsentService consentService;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      consentService = PrivacyConsentService(db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'ZERO unauthorized document transmission: makes 0 HTTP requests when consent is not granted',
      () async {
        var httpCalls = 0;
        final mockHttp = MockClient((req) async {
          httpCalls += 1;
          return http.Response('{}', 200);
        });

        final client = SecureAiGatewayClient(
          baseUrl: 'https://staging-gateway.example.workers.dev',
          installId: 'install-test-001',
          attestationBridge: _FakeAttestationBridge(),
          consentService: consentService,
          httpClient: mockHttp,
        );

        await expectLater(
          () => client.complete(
            providerId: 'google_ai_studio',
            modelId: 'gemini-2.5-flash',
            includesDocumentContent: true,
            messages: const <Map<String, String>>[
              <String, String>{
                'role': 'user',
                'content': 'Confidential student lecture notes',
              },
            ],
          ),
          throwsA(isA<ConsentRequiredException>()),
        );

        expect(httpCalls, equals(0));
      },
    );

    test(
      'executes challenge -> Play Integrity + ECDSA PoP -> short-lived JWT -> signed completion & quota fetch',
      () async {
        await consentService.grantConsent(ConsentScope.aiProcessing);
        await consentService.grantConsent(ConsentScope.externalProviderSharing);
        await consentService.grantConsent(
          ConsentScope.googleAiStudioFreeTierDisclosure,
        );

        final bridge = _FakeAttestationBridge(
          securityLevel: KeySecurityLevel.strongbox,
        );
        final seenPaths = <String>[];

        final mockHttp = MockClient((req) async {
          seenPaths.add('${req.method} ${req.url.path}');
          if (req.url.path == '/v1/auth/challenge') {
            return http.Response(
              jsonEncode(<String, Object?>{
                'nonce': 'server-nonce-12345',
                'expires_at_ms': DateTime.now().millisecondsSinceEpoch + 120000,
              }),
              200,
            );
          }
          if (req.url.path == '/v1/auth/attest') {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            expect(body['key_security_level'], equals('strongbox'));
            expect(
              body['play_integrity_token'],
              equals('mock-play-integrity-token:server-nonce-12345'),
            );
            return http.Response(
              jsonEncode(<String, Object?>{
                'access_token': 'header.payload.sig',
                'expires_in': 900,
                'key_security_level': 'strongbox',
                'hardware_backed_key': true,
              }),
              200,
            );
          }
          if (req.url.path == '/v1/ai/complete') {
            expect(req.headers['authorization'], equals('Bearer header.payload.sig'));
            expect(req.headers['x-pop-signature'], isNotEmpty);
            expect(req.headers['x-pop-timestamp'], isNotEmpty);
            expect(req.headers['x-pop-nonce'], isNotEmpty);
            expect(req.headers['x-user-ai-consent'], equals('granted'));
            return http.Response(
              jsonEncode(<String, Object?>{
                'correlation_id': 'cid-001',
                'provider_id': 'google_ai_studio',
                'model_id': 'gemini-2.5-flash',
                'policy_mode': 'STRICT_FREE',
                'failover_type': 'primary',
                'content': 'Verified response',
                'finish_reason': 'STOP',
                'usage': <String, int>{
                  'inputTokens': 12,
                  'outputTokens': 8,
                  'totalTokens': 20,
                },
                'quota': <String, Object?>{
                  'dayBucket': '2026-12-06',
                  'requestsUsed': 1,
                  'requestsLimit': 200,
                  'tokensUsed': 20,
                  'tokensLimit': 250000,
                  'minuteRequests': 1,
                  'minuteLimit': 20,
                },
              }),
              200,
            );
          }
          return http.Response('Not Found', 404);
        });

        final client = SecureAiGatewayClient(
          baseUrl: 'https://staging-gateway.example.workers.dev',
          installId: 'install-test-002',
          attestationBridge: bridge,
          consentService: consentService,
          httpClient: mockHttp,
        );

        final res = await client.complete(
          providerId: 'google_ai_studio',
          modelId: 'gemini-2.5-flash',
          includesDocumentContent: true,
          messages: const <Map<String, String>>[
            <String, String>{'role': 'user', 'content': 'Summarize chapter 1'},
          ],
        );

        expect(res.content, equals('Verified response'));
        expect(res.policyMode, equals('STRICT_FREE'));
        expect(res.quota?.requestsUsed, equals(1));
        expect(
          seenPaths,
          equals(<String>[
            'POST /v1/auth/challenge',
            'POST /v1/auth/attest',
            'POST /v1/ai/complete',
          ]),
        );
        expect(bridge.signedPayloads.length, equals(2));
      },
    );

    test('rejects attestation cleanly when Play Integrity client fails', () async {
      final mockHttp = MockClient((req) async {
        if (req.url.path == '/v1/auth/challenge') {
          return http.Response(
            jsonEncode(<String, Object?>{'nonce': 'nonce-fail'}),
            200,
          );
        }
        return http.Response('{}', 200);
      });

      final client = SecureAiGatewayClient(
        baseUrl: 'https://staging-gateway.example.workers.dev',
        installId: 'install-test-003',
        attestationBridge: _FakeAttestationBridge(playIntegrityOk: false),
        consentService: consentService,
        httpClient: mockHttp,
      );

      await expectLater(
        () => client.attest(),
        throwsA(
          isA<GatewayClientException>().having(
            (e) => e.code,
            'code',
            equals('PLAY_INTEGRITY_CLIENT_ERROR'),
          ),
        ),
      );
    });
  });

  group('Phase 3 Static Secret-Leakage Audit', () {
    test('zero provider API keys or private keys exist in mobile/lib or mobile/android/app/src', () {
      final secretPatterns = <RegExp>[
        RegExp(r'AIza[0-9A-Za-z\-_]{30,}'),
        RegExp(r'gsk_[0-9A-Za-z]{20,}'),
        RegExp(r'sk-or-v1-[0-9A-Za-z]{20,}'),
        RegExp(r'-----BEGIN (EC |RSA )?PRIVATE KEY-----'),
      ];

      final dirsToScan = <Directory>[
        Directory('lib'),
        Directory('android/app/src'),
      ];

      final findings = <String>[];
      for (final dir in dirsToScan) {
        if (!dir.existsSync()) continue;
        for (final entity in dir.listSync(recursive: true)) {
          if (entity is! File) continue;
          if (!entity.path.endsWith('.dart') &&
              !entity.path.endsWith('.kt') &&
              !entity.path.endsWith('.xml') &&
              !entity.path.endsWith('.json')) {
            continue;
          }
          final content = entity.readAsStringSync();
          for (final pattern in secretPatterns) {
            if (pattern.hasMatch(content)) {
              findings.add('${entity.path}: matched ${pattern.pattern}');
            }
          }
        }
      }

      expect(findings, isEmpty, reason: 'Found potential secret leakage: $findings');
    });
  });
}
