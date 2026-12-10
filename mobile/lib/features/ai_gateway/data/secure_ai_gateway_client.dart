import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../../privacy/data/privacy_consent_service.dart';
import 'android_attestation_service.dart';

class GatewayJwtSession {
  const GatewayJwtSession({
    required this.accessToken,
    required this.expiresAt,
    required this.keySecurityLevel,
    required this.hardwareBackedKey,
  });

  final String accessToken;
  final DateTime expiresAt;
  final KeySecurityLevel keySecurityLevel;
  final bool hardwareBackedKey;

  bool isExpired(DateTime now) =>
      !now.isBefore(expiresAt.subtract(const Duration(seconds: 30)));
}

class GatewayClientException implements Exception {
  const GatewayClientException({
    required this.statusCode,
    required this.code,
    required this.message,
    required this.retryable,
    this.correlationId,
  });

  final int statusCode;
  final String code;
  final String message;
  final bool retryable;
  final String? correlationId;

  @override
  String toString() =>
      'GatewayClientException($statusCode $code, retryable=$retryable, cid=$correlationId): $message';
}

class GatewayQuotaSnapshot {
  const GatewayQuotaSnapshot({
    required this.dayBucket,
    required this.requestsUsed,
    required this.requestsLimit,
    required this.tokensUsed,
    required this.tokensLimit,
    required this.minuteRequests,
    required this.minuteLimit,
  });

  final String dayBucket;
  final int requestsUsed;
  final int requestsLimit;
  final int tokensUsed;
  final int tokensLimit;
  final int minuteRequests;
  final int minuteLimit;

  factory GatewayQuotaSnapshot.fromJson(Map<String, dynamic> json) {
    return GatewayQuotaSnapshot(
      dayBucket: (json['dayBucket'] as String?) ?? '',
      requestsUsed: (json['requestsUsed'] as num?)?.toInt() ?? 0,
      requestsLimit: (json['requestsLimit'] as num?)?.toInt() ?? 0,
      tokensUsed: (json['tokensUsed'] as num?)?.toInt() ?? 0,
      tokensLimit: (json['tokensLimit'] as num?)?.toInt() ?? 0,
      minuteRequests: (json['minuteRequests'] as num?)?.toInt() ?? 0,
      minuteLimit: (json['minuteLimit'] as num?)?.toInt() ?? 0,
    );
  }
}

class GatewayCompletionResult {
  const GatewayCompletionResult({
    required this.correlationId,
    required this.providerId,
    required this.modelId,
    required this.policyMode,
    required this.failoverType,
    required this.content,
    required this.finishReason,
    required this.inputTokens,
    required this.outputTokens,
    required this.totalTokens,
    required this.quota,
  });

  final String correlationId;
  final String providerId;
  final String modelId;
  final String policyMode;
  final String failoverType;
  final String content;
  final String finishReason;
  final int inputTokens;
  final int outputTokens;
  final int totalTokens;
  final GatewayQuotaSnapshot? quota;
}

class GatewayEmbeddingResult {
  const GatewayEmbeddingResult({
    required this.correlationId,
    required this.providerId,
    required this.modelId,
    required this.observedDimensions,
    required this.observedL2Norms,
    required this.embeddings,
  });

  final String correlationId;
  final String providerId;
  final String modelId;
  final int observedDimensions;
  final List<double> observedL2Norms;
  final List<List<double>> embeddings;
}

/// Authenticated Flutter client for the Cloudflare Workers Secure AI Gateway.
///
/// Security & Privacy invariants:
/// - Zero provider API keys or private keys in Dart/APK.
/// - Enforces [PrivacyConsentService.assertConsentForTransmission] BEFORE any network call.
/// - Uses non-exportable AndroidKeyStore EC P-256 keypair + Play Integrity attestation.
/// - Signs every authenticated request with `SHA256withECDSA` Proof-of-Possession.
class SecureAiGatewayClient {
  SecureAiGatewayClient({
    required this.baseUrl,
    required this.installId,
    required AndroidAttestationBridge attestationBridge,
    required PrivacyConsentService consentService,
    http.Client? httpClient,
    DateTime Function()? nowProvider,
    Uuid? uuid,
    this.cloudProjectNumber,
    this.requirePlayIntegrity = true,
  })  : _attestation = attestationBridge,
        _consent = consentService,
        _http = httpClient ?? http.Client(),
        _now = nowProvider ?? DateTime.now,
        _uuid = uuid ?? const Uuid();

  final String baseUrl;
  final String installId;
  final int? cloudProjectNumber;
  final bool requirePlayIntegrity;

  final AndroidAttestationBridge _attestation;
  final PrivacyConsentService _consent;
  final http.Client _http;
  final DateTime Function() _now;
  final Uuid _uuid;

  GatewayJwtSession? _session;

  GatewayJwtSession? get currentSession => _session;

  void clearSession() {
    _session = null;
  }

  /// Exposes the mandatory pre-transmission consent gate so callers can fail fast
  /// before creating background jobs or performing any network work.
  Future<void> assertConsentForTransmission({
    required String providerId,
    required bool includesDocumentContent,
  }) {
    return _consent.assertConsentForTransmission(
      providerId: providerId,
      includesDocumentContent: includesDocumentContent,
    );
  }

  /// Performs Play Integrity + AndroidKeyStore ECDSA challenge-response attestation
  /// to obtain a short-lived Gateway JWT.
  Future<GatewayJwtSession> attest() async {
    final keyInfo = await _attestation.ensureKeyPair();
    if (!keyInfo.exists || keyInfo.publicKeySpkiBase64.isEmpty) {
      throw const GatewayClientException(
        statusCode: 0,
        code: 'KEYSTORE_KEY_UNAVAILABLE',
        message: 'AndroidKeyStore EC P-256 keypair could not be initialized.',
        retryable: false,
      );
    }

    final cid = _uuid.v4();
    final challengeRes = await _http.post(
      Uri.parse('$baseUrl/v1/auth/challenge'),
      headers: <String, String>{
        'content-type': 'application/json',
        'x-correlation-id': cid,
      },
      body: jsonEncode(<String, Object?>{
        'install_id': installId,
        'public_key_spki_b64': keyInfo.publicKeySpkiBase64,
      }),
    );

    if (challengeRes.statusCode != 200) {
      throw _parseError(challengeRes, cid);
    }
    final challengeJson =
        jsonDecode(challengeRes.body) as Map<String, dynamic>;
    final nonce = challengeJson['nonce'] as String;

    final nonceSignature = await _attestation.signPayload(nonce);
    String? playIntegrityToken;
    if (requirePlayIntegrity) {
      final integrity = await _attestation.requestPlayIntegrityToken(
        nonce: nonce,
        cloudProjectNumber: cloudProjectNumber,
      );
      if (!integrity.ok || integrity.token == null || integrity.token!.isEmpty) {
        throw GatewayClientException(
          statusCode: 403,
          code: 'PLAY_INTEGRITY_CLIENT_ERROR',
          message: integrity.errorMessage ??
              'Play Integrity token could not be obtained (code=${integrity.errorCode}).',
          retryable: false,
          correlationId: cid,
        );
      }
      playIntegrityToken = integrity.token;
    }

    final attestRes = await _http.post(
      Uri.parse('$baseUrl/v1/auth/attest'),
      headers: <String, String>{
        'content-type': 'application/json',
        'x-correlation-id': cid,
      },
      body: jsonEncode(<String, Object?>{
        'install_id': installId,
        'public_key_spki_b64': keyInfo.publicKeySpkiBase64,
        'key_security_level': keyInfo.securityLevel.wireName,
        'nonce': nonce,
        'nonce_signature_b64': nonceSignature,
        'app_package': 'com.flashcardquiz.flashcard_quiz_app',
        'play_integrity_token': ?playIntegrityToken,
      }),
    );

    if (attestRes.statusCode != 200) {
      throw _parseError(attestRes, cid);
    }

    final attestJson = jsonDecode(attestRes.body) as Map<String, dynamic>;
    final expiresInSec = (attestJson['expires_in'] as num?)?.toInt() ?? 900;
    final session = GatewayJwtSession(
      accessToken: attestJson['access_token'] as String,
      expiresAt: _now().add(Duration(seconds: expiresInSec)),
      keySecurityLevel: KeySecurityLevel.parse(
        attestJson['key_security_level'] as String?,
      ),
      hardwareBackedKey: attestJson['hardware_backed_key'] == true,
    );
    _session = session;
    return session;
  }

  Future<GatewayJwtSession> _ensureValidSession() async {
    final existing = _session;
    if (existing != null && !existing.isExpired(_now())) {
      return existing;
    }
    return attest();
  }

  Future<Map<String, String>> _buildSignedHeaders({
    required String method,
    required String path,
    required String bodyText,
    required String correlationId,
    required GatewayJwtSession session,
    bool includeConsentHeader = false,
  }) async {
    final tsSec = (_now().millisecondsSinceEpoch ~/ 1000).toString();
    final nonce = _uuid.v4();
    final bodyHash = sha256.convert(utf8.encode(bodyText)).toString();
    final canonical = [
      method.toUpperCase(),
      path,
      tsSec,
      nonce,
      bodyHash,
    ].join('\n');
    final sig = await _attestation.signPayload(canonical);

    return <String, String>{
      'authorization': 'Bearer ${session.accessToken}',
      'x-pop-signature': sig,
      'x-pop-timestamp': tsSec,
      'x-pop-nonce': nonce,
      'x-correlation-id': correlationId,
      if (method.toUpperCase() != 'GET') 'content-type': 'application/json',
      if (includeConsentHeader) 'x-user-ai-consent': 'granted',
    };
  }

  Future<GatewayQuotaSnapshot> fetchQuota() async {
    final session = await _ensureValidSession();
    final cid = _uuid.v4();
    const path = '/v1/quota';
    final headers = await _buildSignedHeaders(
      method: 'GET',
      path: path,
      bodyText: '',
      correlationId: cid,
      session: session,
    );

    final res = await _http.get(Uri.parse('$baseUrl$path'), headers: headers);
    if (res.statusCode != 200) {
      throw _parseError(res, cid);
    }
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    return GatewayQuotaSnapshot.fromJson(
      (json['quota'] as Map<String, dynamic>?) ?? const <String, dynamic>{},
    );
  }

  /// Sends a completion request ONLY after verifying explicit local privacy consent.
  Future<GatewayCompletionResult> complete({
    required String providerId,
    required String modelId,
    required List<Map<String, String>> messages,
    required bool includesDocumentContent,
    double? temperature,
    int? maxTokens,
  }) async {
    // MANDATORY PRIVACY GATE: must execute BEFORE any attestation or network call!
    await _consent.assertConsentForTransmission(
      providerId: providerId,
      includesDocumentContent: includesDocumentContent,
    );

    final session = await _ensureValidSession();
    final cid = _uuid.v4();
    const path = '/v1/ai/complete';
    final bodyText = jsonEncode(<String, Object?>{
      'mode': 'FREE_ONLY_MODE',
      'provider_id': providerId,
      'model_id': modelId,
      'messages': messages,
      'stream': false,
      'temperature': ?temperature,
      'max_tokens': ?maxTokens,
    });

    final headers = await _buildSignedHeaders(
      method: 'POST',
      path: path,
      bodyText: bodyText,
      correlationId: cid,
      session: session,
      includeConsentHeader: true,
    );

    final res = await _http
        .post(
          Uri.parse('$baseUrl$path'),
          headers: headers,
          body: bodyText,
        )
        .timeout(const Duration(seconds: 45));
    if (res.statusCode != 200) {
      throw _parseError(res, cid);
    }

    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final usage =
        (json['usage'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    final quotaMap = json['quota'] as Map<String, dynamic>?;

    return GatewayCompletionResult(
      correlationId: (json['correlation_id'] as String?) ?? cid,
      providerId: (json['provider_id'] as String?) ?? providerId,
      modelId: (json['model_id'] as String?) ?? modelId,
      policyMode: (json['policy_mode'] as String?) ?? 'STRICT_FREE',
      failoverType: (json['failover_type'] as String?) ?? 'primary',
      content: (json['content'] as String?) ?? '',
      finishReason: (json['finish_reason'] as String?) ?? 'stop',
      inputTokens: (usage['inputTokens'] as num?)?.toInt() ?? 0,
      outputTokens: (usage['outputTokens'] as num?)?.toInt() ?? 0,
      totalTokens: (usage['totalTokens'] as num?)?.toInt() ?? 0,
      quota: quotaMap != null ? GatewayQuotaSnapshot.fromJson(quotaMap) : null,
    );
  }

  /// Sends an image (OCR) or audio (STT) payload ONLY after verifying explicit
  /// multimodal privacy consent and enforcing `FREE_ONLY_MODE`.
  Future<GatewayCompletionResult> processMultimodal({
    required String modality, // 'image' | 'audio'
    required String providerId,
    required String modelId,
    required String mimeType,
    required String dataBase64,
    String? prompt,
    int? maxTokens,
  }) async {
    await _consent.assertConsentForMultimodal(
      providerId: providerId,
      modality: modality,
    );

    final session = await _ensureValidSession();
    final cid = _uuid.v4();
    const path = '/v1/ai/multimodal';
    final bodyText = jsonEncode(<String, Object?>{
      'mode': 'FREE_ONLY_MODE',
      'modality': modality,
      'provider_id': providerId,
      'model_id': modelId,
      'mime_type': mimeType,
      'data_base64': dataBase64,
      'prompt': ?prompt,
      'max_tokens': ?maxTokens,
    });

    final headers = await _buildSignedHeaders(
      method: 'POST',
      path: path,
      bodyText: bodyText,
      correlationId: cid,
      session: session,
      includeConsentHeader: true,
    );

    final res = await _http
        .post(
          Uri.parse('$baseUrl$path'),
          headers: headers,
          body: bodyText,
        )
        .timeout(const Duration(seconds: 45));
    if (res.statusCode != 200) {
      throw _parseError(res, cid);
    }

    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final usage =
        (json['usage'] as Map<String, dynamic>?) ?? const <String, dynamic>{};

    return GatewayCompletionResult(
      correlationId: (json['correlation_id'] as String?) ?? cid,
      providerId: (json['provider_id'] as String?) ?? providerId,
      modelId: (json['model_id'] as String?) ?? modelId,
      policyMode: (json['policy_mode'] as String?) ?? 'FREE_ONLY_MODE',
      failoverType: 'primary',
      content: (json['content'] as String?) ?? '',
      finishReason: 'STOP',
      inputTokens: (usage['inputTokens'] as num?)?.toInt() ?? 0,
      outputTokens: (usage['outputTokens'] as num?)?.toInt() ?? 0,
      totalTokens: (usage['totalTokens'] as num?)?.toInt() ?? 0,
      quota: null,
    );
  }

  /// Generates vector embeddings via Gateway `POST /v1/ai/embed` (`FREE_ONLY_MODE`),
  /// enforcing explicit user consent BEFORE any network call and returning the
  /// exact observed dimensions and L2 norms from the upstream response.
  Future<GatewayEmbeddingResult> embedTexts({
    required String providerId,
    required String modelId,
    required List<String> texts,
    int? outputDimensionality,
  }) async {
    await _consent.assertConsentForTransmission(
      providerId: providerId,
      includesDocumentContent: true,
    );

    final session = await _ensureValidSession();
    final cid = _uuid.v4();
    const path = '/v1/ai/embed';
    final bodyText = jsonEncode(<String, Object?>{
      'mode': 'FREE_ONLY_MODE',
      'provider_id': providerId,
      'model_id': modelId,
      'texts': texts,
      'output_dimensionality': ?outputDimensionality,
    });

    final headers = await _buildSignedHeaders(
      method: 'POST',
      path: path,
      bodyText: bodyText,
      correlationId: cid,
      session: session,
      includeConsentHeader: true,
    );

    final res = await _http
        .post(
          Uri.parse('$baseUrl$path'),
          headers: headers,
          body: bodyText,
        )
        .timeout(const Duration(seconds: 45));
    if (res.statusCode != 200) {
      throw _parseError(res, cid);
    }

    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final rawVectors = (json['embeddings'] as List<dynamic>? ?? const <dynamic>[])
        .map(
          (row) => (row as List<dynamic>)
              .map((v) => (v as num).toDouble())
              .toList(),
        )
        .toList();
    final norms = (json['observed_l2_norms'] as List<dynamic>? ?? const <dynamic>[])
        .map((v) => (v as num).toDouble())
        .toList();

    return GatewayEmbeddingResult(
      correlationId: (json['correlation_id'] as String?) ?? cid,
      providerId: (json['provider_id'] as String?) ?? providerId,
      modelId: (json['model_id'] as String?) ?? modelId,
      observedDimensions: (json['observed_dimensions'] as num?)?.toInt() ??
          (rawVectors.isNotEmpty ? rawVectors.first.length : 0),
      observedL2Norms: norms,
      embeddings: rawVectors,
    );
  }

  GatewayClientException _parseError(http.Response res, String fallbackCid) {
    try {
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final err = json['error'] as Map<String, dynamic>?;
      if (err != null) {
        return GatewayClientException(
          statusCode: res.statusCode,
          code: (err['code'] as String?) ?? 'HTTP_${res.statusCode}',
          message: (err['message'] as String?) ?? 'Gateway request failed.',
          retryable: err['retryable'] == true,
          correlationId: (err['correlation_id'] as String?) ?? fallbackCid,
        );
      }
    } catch (_) {}
    return GatewayClientException(
      statusCode: res.statusCode,
      code: 'HTTP_${res.statusCode}',
      message: 'Gateway request failed with HTTP ${res.statusCode}.',
      retryable: res.statusCode >= 500 || res.statusCode == 429,
      correlationId: fallbackCid,
    );
  }
}
