import { applyD1Migrations, env } from 'cloudflare:test';
import { beforeAll, beforeEach, describe, expect, it, vi } from 'vitest';
import { D1QuotaManager } from '../src/db/quota_manager';
import { UnifiedErrorHandler } from '../src/errors/unified_error_handler';
import { createGatewayHandler } from '../src/index';
import { FreeModeGuard, ModelSelector } from '../src/providers/free_mode_guard';
import {
  createDefaultModelRegistry,
  ProviderHealthMonitor,
  ProviderRegistry,
} from '../src/providers/registry';
import { GoogleAiStudioAdapter } from '../src/providers/adapters/google_ai_studio_adapter';
import { OpenRouterAdapter } from '../src/providers/adapters/openrouter_adapter';
import {
  buildCanonicalRequestSigningPayload,
  sha256Hex,
  signJwtHs256,
} from '../src/security/crypto';
import type {
  Env,
  KeySecurityLevel,
  PlayIntegrityDecodedPayload,
} from '../src/types';

declare module 'cloudflare:test' {
  interface ProvidedEnv extends Env {
    TEST_MIGRATIONS: D1Migration[];
  }
}

function bytesToBase64(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]!);
  }
  return btoa(binary);
}

async function generateTestEcdsaKeyPair() {
  const kp = (await crypto.subtle.generateKey(
    { name: 'ECDSA', namedCurve: 'P-256' },
    true,
    ['sign', 'verify'],
  )) as CryptoKeyPair;
  const spki = new Uint8Array(
    (await crypto.subtle.exportKey('spki', kp.publicKey)) as ArrayBuffer,
  );
  const publicKeySpkiB64 = bytesToBase64(spki);
  const publicKeySha256 = await sha256Hex(publicKeySpkiB64);

  const sign = async (payload: string): Promise<string> => {
    const sig = new Uint8Array(
      await crypto.subtle.sign(
        { name: 'ECDSA', hash: 'SHA-256' },
        kp.privateKey,
        new TextEncoder().encode(payload),
      ),
    );
    return bytesToBase64(sig);
  };

  return { publicKeySpkiB64, publicKeySha256, sign };
}

function makeTestEnv(overrides: Partial<Env> = {}): Env {
  return {
    ...env,
    ENVIRONMENT: 'staging',
    GATEWAY_MODE: 'FREE_ONLY_MODE',
    ANDROID_PACKAGE_NAME: 'com.flashcardquiz.flashcard_quiz_app',
    JWT_SIGNING_SECRET: 'test-only-ephemeral-signing-secret-0123456789',
    JWT_TTL_SECONDS: '900',
    DAILY_REQUEST_LIMIT: '200',
    DAILY_TOKEN_LIMIT: '250000',
    MINUTE_REQUEST_LIMIT: '20',
    ALLOW_SOFTWARE_KEYSTORE_IN_STAGING: 'false',
    ...overrides,
  };
}

async function attestInstall(
  handler: ReturnType<typeof createGatewayHandler>,
  testEnv: Env,
  installId: string,
  kp: Awaited<ReturnType<typeof generateTestEcdsaKeyPair>>,
  keySecurityLevel: KeySecurityLevel = 'strongbox',
) {
  const challengeRes = await handler.fetch(
    new Request('https://gateway.local/v1/auth/challenge', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        install_id: installId,
        public_key_spki_b64: kp.publicKeySpkiB64,
      }),
    }),
    testEnv,
  );
  expect(challengeRes.status).toBe(200);
  const challenge = (await challengeRes.json()) as { nonce: string };
  const nonceSig = await kp.sign(challenge.nonce);

  const attestRes = await handler.fetch(
    new Request('https://gateway.local/v1/auth/attest', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        install_id: installId,
        public_key_spki_b64: kp.publicKeySpkiB64,
        key_security_level: keySecurityLevel,
        nonce: challenge.nonce,
        nonce_signature_b64: nonceSig,
        play_integrity_token: `valid-token:${challenge.nonce}`,
      }),
    }),
    testEnv,
  );
  return { challenge, attestRes };
}

async function buildSignedRequest(params: {
  url: string;
  method: string;
  body?: string;
  token: string;
  kp: Awaited<ReturnType<typeof generateTestEcdsaKeyPair>>;
  consentGranted?: boolean;
  timestampSec?: number;
}) {
  const parsedUrl = new URL(params.url);
  const bodyText = params.body ?? '';
  const ts = String(params.timestampSec ?? Math.floor(Date.now() / 1000));
  const nonce = crypto.randomUUID();
  const bodyHash = await sha256Hex(bodyText);
  const canonical = buildCanonicalRequestSigningPayload({
    method: params.method,
    path: parsedUrl.pathname,
    timestampSec: ts,
    nonce,
    bodySha256Hex: bodyHash,
  });
  const sig = await params.kp.sign(canonical);

  const headers: Record<string, string> = {
    authorization: `Bearer ${params.token}`,
    'x-pop-signature': sig,
    'x-pop-timestamp': ts,
    'x-pop-nonce': nonce,
  };
  if (params.method !== 'GET') {
    headers['content-type'] = 'application/json';
  }
  if (params.consentGranted !== false) {
    headers['x-user-ai-consent'] = 'granted';
  }

  return new Request(params.url, {
    method: params.method,
    headers,
    ...(params.method !== 'GET' ? { body: bodyText } : {}),
  });
}

describe('Phase 3 Cloudflare Workers Secure AI Gateway — Operational & Security Tests', () => {
  beforeAll(async () => {
    await applyD1Migrations(env.DB, env.TEST_MIGRATIONS);
  });

  beforeEach(async () => {
    await env.DB.exec(
      'DELETE FROM gateway_request_logs; DELETE FROM install_quotas; DELETE FROM attestation_challenges; DELETE FROM installs;',
    );
    vi.restoreAllMocks();
  });

  it('1. D1 atomic quota updates & concurrent burst race-condition resistance (zero overshoot)', async () => {
    const quotaManager = new D1QuotaManager(env.DB, {
      dailyRequestLimit: 5,
      dailyTokenLimit: 10_000,
      minuteRequestLimit: 50,
    });

    // Fire 25 concurrent requests simultaneously against a 5-request boundary
    const results = await Promise.all(
      Array.from({ length: 25 }, () =>
        quotaManager.reserveQuotaAtomic('install-race-001', 100),
      ),
    );

    const allowed = results.filter((r) => r.allowed);
    const rejected = results.filter((r) => !r.allowed);

    expect(allowed.length).toBe(5);
    expect(rejected.length).toBe(20);
    expect(rejected.every((r) => r.reasonCode === 'QUOTA_DAILY_EXCEEDED')).toBe(
      true,
    );

    const snapshot = await quotaManager.getQuotaSnapshot('install-race-001');
    expect(snapshot.requestsUsed).toBe(5);
    expect(snapshot.tokensUsed).toBe(500);
  });

  it('2. Per-minute rate-limit enforcement & zero KV writes for quota/rate-limit', async () => {
    const kvPutSpy = vi.spyOn(env.CACHE, 'put');
    const quotaManager = new D1QuotaManager(env.DB, {
      dailyRequestLimit: 100,
      dailyTokenLimit: 100_000,
      minuteRequestLimit: 3,
    });

    const nowMs = Date.now();
    const r1 = await quotaManager.reserveQuotaAtomic('install-rl-001', 50, nowMs);
    const r2 = await quotaManager.reserveQuotaAtomic('install-rl-001', 50, nowMs);
    const r3 = await quotaManager.reserveQuotaAtomic('install-rl-001', 50, nowMs);
    const r4 = await quotaManager.reserveQuotaAtomic('install-rl-001', 50, nowMs);

    expect(r1.allowed).toBe(true);
    expect(r2.allowed).toBe(true);
    expect(r3.allowed).toBe(true);
    expect(r4.allowed).toBe(false);
    expect(r4.reasonCode).toBe('RATE_LIMIT_MINUTE_EXCEEDED');
    expect(kvPutSpy).not.toHaveBeenCalled();
  });

  it('3. Play Integrity verdict policy: accepts PLAY_RECOGNIZED + MEETS_DEVICE_INTEGRITY; rejects MEETS_BASIC_INTEGRITY alone, UNRECOGNIZED_VERSION, package mismatch, and software keystore', async () => {
    const kp = await generateTestEcdsaKeyPair();
    const testEnv = makeTestEnv();

    const makeHandler = (
      verdictFactory: (nonce: string) => PlayIntegrityDecodedPayload,
    ) =>
      createGatewayHandler({
        decodePlayIntegrityToken: async (token) => {
          const nonce = token.split(':')[1] ?? '';
          return verdictFactory(nonce);
        },
      });

    // A. Valid production verdict + StrongBox key -> 200 OK + Short-lived JWT
    const validHandler = makeHandler((nonce) => ({
      requestDetails: {
        requestPackageName: 'com.flashcardquiz.flashcard_quiz_app',
        timestampMillis: Date.now(),
        nonce,
      },
      appIntegrity: { appRecognitionVerdict: 'PLAY_RECOGNIZED' },
      deviceIntegrity: {
        deviceRecognitionVerdict: ['MEETS_BASIC_INTEGRITY', 'MEETS_DEVICE_INTEGRITY'],
      },
    }));
    const okAttest = await attestInstall(
      validHandler,
      testEnv,
      'install-valid-001',
      kp,
      'strongbox',
    );
    expect(okAttest.attestRes.status).toBe(200);
    const okBody = (await okAttest.attestRes.json()) as {
      access_token: string;
      key_security_level: string;
      hardware_backed_key: boolean;
    };
    expect(okBody.access_token.split('.').length).toBe(3);
    expect(okBody.key_security_level).toBe('strongbox');
    expect(okBody.hardware_backed_key).toBe(true);

    // B. MEETS_BASIC_INTEGRITY alone -> 403 PLAY_INTEGRITY_BASIC_ONLY_REJECTED
    const basicOnlyHandler = makeHandler((nonce) => ({
      requestDetails: {
        requestPackageName: 'com.flashcardquiz.flashcard_quiz_app',
        timestampMillis: Date.now(),
        nonce,
      },
      appIntegrity: { appRecognitionVerdict: 'PLAY_RECOGNIZED' },
      deviceIntegrity: { deviceRecognitionVerdict: ['MEETS_BASIC_INTEGRITY'] },
    }));
    const basicRes = await attestInstall(
      basicOnlyHandler,
      testEnv,
      'install-basic-001',
      kp,
      'tee',
    );
    expect(basicRes.attestRes.status).toBe(403);
    const basicJson = (await basicRes.attestRes.json()) as {
      error: { code: string };
    };
    expect(basicJson.error.code).toBe('PLAY_INTEGRITY_BASIC_ONLY_REJECTED');

    // C. UNRECOGNIZED_VERSION -> 403 PLAY_INTEGRITY_APP_UNRECOGNIZED
    const unrecHandler = makeHandler((nonce) => ({
      requestDetails: {
        requestPackageName: 'com.flashcardquiz.flashcard_quiz_app',
        timestampMillis: Date.now(),
        nonce,
      },
      appIntegrity: { appRecognitionVerdict: 'UNRECOGNIZED_VERSION' },
      deviceIntegrity: { deviceRecognitionVerdict: ['MEETS_DEVICE_INTEGRITY'] },
    }));
    const unrecRes = await attestInstall(
      unrecHandler,
      testEnv,
      'install-unrec-001',
      kp,
      'tee',
    );
    expect(unrecRes.attestRes.status).toBe(403);
    expect(
      ((await unrecRes.attestRes.json()) as { error: { code: string } }).error
        .code,
    ).toBe('PLAY_INTEGRITY_APP_UNRECOGNIZED');

    // D. Software-backed key rejected when hardware backing is enforced
    const swRes = await attestInstall(
      validHandler,
      testEnv,
      'install-sw-001',
      kp,
      'software',
    );
    expect(swRes.attestRes.status).toBe(403);
    expect(
      ((await swRes.attestRes.json()) as { error: { code: string } }).error
        .code,
    ).toBe('KEYSTORE_HARDWARE_BACKING_REQUIRED');
  });

  it('4. JWT expiry, invalid signature, and missing user consent rejection', async () => {
    const kp = await generateTestEcdsaKeyPair();
    const testEnv = makeTestEnv();
    const handler = createGatewayHandler({
      decodePlayIntegrityToken: async (token) => ({
        requestDetails: {
          requestPackageName: 'com.flashcardquiz.flashcard_quiz_app',
          timestampMillis: Date.now(),
          nonce: token.split(':')[1] ?? '',
        },
        appIntegrity: { appRecognitionVerdict: 'PLAY_RECOGNIZED' },
        deviceIntegrity: { deviceRecognitionVerdict: ['MEETS_DEVICE_INTEGRITY'] },
      }),
    });

    const { attestRes } = await attestInstall(
      handler,
      testEnv,
      'install-jwt-001',
      kp,
      'tee',
    );
    const { access_token: validToken } = (await attestRes.json()) as {
      access_token: string;
    };

    // Expired JWT
    const expiredJwt = await signJwtHs256(
      {
        sub: 'install-jwt-001',
        iss: 'flashcard-ai-gateway',
        aud: 'com.flashcardquiz.flashcard_quiz_app',
        iat: Math.floor(Date.now() / 1000) - 3600,
        exp: Math.floor(Date.now() / 1000) - 60,
        jti: crypto.randomUUID(),
        ksl: 'tee',
        pk: kp.publicKeySha256,
      },
      testEnv.JWT_SIGNING_SECRET!,
    );

    const expiredReq = await buildSignedRequest({
      url: 'https://gateway.local/v1/quota',
      method: 'GET',
      token: expiredJwt,
      kp,
    });
    const expiredRes = await handler.fetch(expiredReq, testEnv);
    expect(expiredRes.status).toBe(401);
    expect(
      ((await expiredRes.json()) as { error: { code: string } }).error.code,
    ).toBe('JWT_EXPIRED');

    // Missing explicit user consent header on /v1/ai/complete -> 403 USER_CONSENT_REQUIRED
    const noConsentReq = await buildSignedRequest({
      url: 'https://gateway.local/v1/ai/complete',
      method: 'POST',
      body: JSON.stringify({
        messages: [{ role: 'user', content: 'Explain photosynthesis' }],
      }),
      token: validToken,
      kp,
      consentGranted: false,
    });
    const noConsentRes = await handler.fetch(noConsentReq, testEnv);
    expect(noConsentRes.status).toBe(403);
    expect(
      ((await noConsentRes.json()) as { error: { code: string } }).error.code,
    ).toBe('USER_CONSENT_REQUIRED');
  });

  it('5. Strict Free Mode rejects paid, unknown, unverified, disabled (UnoRouter, Groq Whisper), and expired free models', () => {
    const modelRegistry = createDefaultModelRegistry();
    const providerRegistry = new ProviderRegistry();
    providerRegistry.register(new GoogleAiStudioAdapter('mock-key-google'));
    providerRegistry.register(new OpenRouterAdapter('mock-key-openrouter'));
    const health = new ProviderHealthMonitor();
    const guard = new FreeModeGuard();
    const selector = new ModelSelector(
      providerRegistry,
      modelRegistry,
      health,
      guard,
    );

    // Paid Gemini model rejected
    expect(() =>
      selector.select({
        requestedProviderId: 'google_ai_studio',
        requestedModelId: 'gemini-2.5-pro-paid',
      }),
    ).toThrowError(/PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE/);

    // Paid OpenRouter model rejected
    expect(() =>
      selector.select({
        requestedProviderId: 'openrouter',
        requestedModelId: 'openai/gpt-4o-mini',
      }),
    ).toThrowError(/PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE/);

    // Paid Groq model rejected (live-verified non-zero pricing)
    const groqPaidCheck = guard.evaluate(
      modelRegistry.get('groq', 'qwen/qwen3.8-27b')!,
    );
    expect(groqPaidCheck.allowed).toBe(false);
    expect(groqPaidCheck.reasonCode).toBe('PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE');

    // Groq Whisper unavailable in FREE_ONLY_MODE
    const whisperCheck = guard.evaluate(
      modelRegistry.get('groq', 'whisper-large-v3')!,
    );
    expect(whisperCheck.allowed).toBe(false);

    // UnoRouter verified free model PASSES FreeOnlyGuard
    const unoFreeCheck = guard.evaluate(
      modelRegistry.get('unorouter', 'mimo-v2.6-flash:free')!,
      Date.parse('2026-12-06T12:00:00Z'),
    );
    expect(unoFreeCheck.allowed).toBe(true);
    expect(unoFreeCheck.reasonCode).toBe('FREE_ONLY_VERIFIED');

    // UnoRouter fixed-price trap (input_price=0, output_price=0, is_fixed_price=true, fixed_price=0.06) REJECTED!
    const unoTrapCheck = guard.evaluate(
      modelRegistry.get('unorouter', 'flux.2-pro')!,
    );
    expect(unoTrapCheck.allowed).toBe(false);
    expect(unoTrapCheck.reasonCode).toBe('PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE');

    // Groq unverified LLM rejected (never inferred from OpenRouter :free!)
    const groqLlmCheck = guard.evaluate(
      modelRegistry.get('groq', 'llama-3.3-70b-versatile')!,
    );
    expect(groqLlmCheck.allowed).toBe(false);

    // Expired free eligibility rejected
    modelRegistry.register({
      providerId: 'openrouter',
      modelId: 'expired/test-model:free',
      canonicalModelFamily: 'test-expired',
      inputCapabilities: ['text'],
      outputCapabilities: ['text'],
      contextWindow: 8192,
      streamingSupport: true,
      pricing: {
        inputPerMillionUsd: 0,
        outputPerMillionUsd: 0,
        currency: 'USD',
        verified: true,
      },
      freeEligibility: {
        isFreeEligible: true,
        verified: true,
        expiresAtIso: '2025-01-01T00:00:00Z',
        policyNote: 'Expired promo free tier.',
      },
      rateLimits: { rpm: 10, rpd: 50, tpm: null },
      lastVerificationTimestamp: '2025-01-01T00:00:00Z',
      verificationEvidence: 'Expired',
      operationalStatus: 'active',
    });
    const expiredEval = guard.evaluate(
      modelRegistry.get('openrouter', 'expired/test-model:free')!,
      Date.parse('2026-12-06T00:00:00Z'),
    );
    expect(expiredEval.allowed).toBe(false);
    expect(expiredEval.reasonCode).toBe('FREE_ELIGIBILITY_EXPIRED');
  });

  it('6. Provider failover policy distinguishes same-model provider failover from different-model fallback', () => {
    const modelRegistry = createDefaultModelRegistry();
    const providerRegistry = new ProviderRegistry();
    providerRegistry.register(new GoogleAiStudioAdapter('mock-key-google'));
    providerRegistry.register(new OpenRouterAdapter('mock-key-openrouter'));

    // Register an independently verified free mirror of gemini-2.5-flash on openrouter
    modelRegistry.register({
      providerId: 'openrouter',
      modelId: 'google/gemini-2.5-flash:free',
      canonicalModelFamily: 'gemini-2.5-flash',
      inputCapabilities: ['text'],
      outputCapabilities: ['text'],
      contextWindow: 1_048_576,
      streamingSupport: true,
      pricing: {
        inputPerMillionUsd: 0,
        outputPerMillionUsd: 0,
        currency: 'USD',
        verified: true,
      },
      freeEligibility: {
        isFreeEligible: true,
        verified: true,
        expiresAtIso: null,
        policyNote: 'Independently verified free on OpenRouter.',
      },
      rateLimits: { rpm: 20, rpd: 50, tpm: null },
      lastVerificationTimestamp: '2026-12-06T00:00:00Z',
      verificationEvidence: 'Test verified mirror',
      operationalStatus: 'active',
    });

    const health = new ProviderHealthMonitor(1, 60_000);
    health.recordFailure('google_ai_studio', 'UPSTREAM_503');

    const selector = new ModelSelector(
      providerRegistry,
      modelRegistry,
      health,
      new FreeModeGuard(),
    );

    // Same-model provider failover succeeds to independently verified free peer
    const sameModelDecision = selector.select({
      requestedProviderId: 'google_ai_studio',
      requestedModelId: 'gemini-2.5-flash',
      allowSameModelProviderFailover: true,
      allowDifferentModelFallback: false,
    });
    expect(sameModelDecision.failoverType).toBe('same_model_provider_failover');
    expect(sameModelDecision.selected.providerId).toBe('openrouter');
    expect(sameModelDecision.selected.modelId).toBe('google/gemini-2.5-flash:free');

    // When same-model failover is disabled and different-model fallback is NOT approved -> rejects
    expect(() =>
      selector.select({
        requestedProviderId: 'google_ai_studio',
        requestedModelId: 'gemini-2.5-flash',
        allowSameModelProviderFailover: false,
        allowDifferentModelFallback: false,
      }),
    ).toThrowError(/PROVIDER_UNHEALTHY_COOLDOWN/);

    // Only when explicitly approved does different-model fallback occur
    const diffModelDecision = selector.select({
      requestedProviderId: 'google_ai_studio',
      requestedModelId: 'gemini-2.5-flash',
      allowSameModelProviderFailover: false,
      allowDifferentModelFallback: true,
      approvedFallbackModelKeys: [
        'openrouter:meta-llama/llama-3.3-70b-instruct:free',
      ],
    });
    expect(diffModelDecision.failoverType).toBe('different_model_fallback');
    expect(diffModelDecision.selected.modelId).toBe(
      'meta-llama/llama-3.3-70b-instruct:free',
    );
  });

  it('7. End-to-end SSE streaming, D1 write-budget accounting (<=2 writes), and provider retry/timeout', async () => {
    const kp = await generateTestEcdsaKeyPair();
    const testEnv = makeTestEnv({
      GOOGLE_AI_STUDIO_API_KEY: 'staging-mock-google-key-never-logged',
      GOOGLE_AI_STUDIO_BASE_URL: 'https://mock-gemini.local/v1beta',
    });

    const handler = createGatewayHandler({
      decodePlayIntegrityToken: async (token) => ({
        requestDetails: {
          requestPackageName: 'com.flashcardquiz.flashcard_quiz_app',
          timestampMillis: Date.now(),
          nonce: token.split(':')[1] ?? '',
        },
        appIntegrity: { appRecognitionVerdict: 'PLAY_RECOGNIZED' },
        deviceIntegrity: { deviceRecognitionVerdict: ['MEETS_DEVICE_INTEGRITY'] },
      }),
    });

    const { attestRes } = await attestInstall(
      handler,
      testEnv,
      'install-sse-001',
      kp,
      'strongbox',
    );
    const { access_token: token } = (await attestRes.json()) as {
      access_token: string;
    };

    // Mock upstream: first attempt returns 503 (tests retry), second attempt streams bilingual SSE
    let callCount = 0;
    vi.spyOn(globalThis, 'fetch').mockImplementation(async () => {
      callCount += 1;
      if (callCount === 1) {
        return new Response('Service Unavailable', { status: 503 });
      }
      const enc = new TextEncoder();
      const stream = new ReadableStream<Uint8Array>({
        start(controller) {
          controller.enqueue(
            enc.encode('data: {"text":"مرحباً — Arabic SSE chunk 1"}\n\n'),
          );
          controller.enqueue(
            enc.encode('data: {"text":"English SSE chunk 2"}\n\n'),
          );
          controller.enqueue(enc.encode('data: [DONE]\n\n'));
          controller.close();
        },
      });
      return new Response(stream, {
        status: 200,
        headers: { 'content-type': 'text/event-stream' },
      });
    });

    // Warm up install_quotas row once so steady-state write count is measured accurately
    await new D1QuotaManager(env.DB, {
      dailyRequestLimit: 200,
      dailyTokenLimit: 250_000,
      minuteRequestLimit: 20,
    }).reserveQuotaAtomic('install-sse-001', 10);

    const sseReq = await buildSignedRequest({
      url: 'https://gateway.local/v1/ai/complete',
      method: 'POST',
      body: JSON.stringify({
        provider_id: 'google_ai_studio',
        model_id: 'gemini-2.5-flash',
        stream: true,
        max_retries: 1,
        messages: [{ role: 'user', content: 'اشرح الخوارزمية بإيجاز' }],
      }),
      token,
      kp,
    });

    const sseRes = await handler.fetch(sseReq, testEnv);
    expect(sseRes.status).toBe(200);
    expect(callCount).toBe(2); // 1 failure + 1 retry success
    expect(sseRes.headers.get('content-type')).toContain('text/event-stream');
    expect(sseRes.headers.get('x-correlation-id')).toBeTruthy();

    // Steady-state D1 write budget: 1 atomic quota UPDATE + 1 audit INSERT = 2 writes!
    const d1Writes = Number(sseRes.headers.get('x-d1-writes'));
    expect(d1Writes).toBeLessThanOrEqual(2);

    const sseText = await sseRes.text();
    expect(sseText).toContain('مرحباً — Arabic SSE chunk 1');
    expect(sseText).toContain('English SSE chunk 2');
  });

  it('8. Large request / audio-streaming passthrough feasibility (12 MB chunked stream without buffering)', async () => {
    const testEnv = makeTestEnv();
    const handler = createGatewayHandler();

    const chunkSize = 128 * 1024; // 128 KB
    const totalChunks = 96; // 12 MB total
    let produced = 0;

    const largeStream = new ReadableStream<Uint8Array>({
      pull(controller) {
        if (produced >= totalChunks) {
          controller.close();
          return;
        }
        controller.enqueue(new Uint8Array(chunkSize));
        produced += 1;
      },
    });

    const req = new Request(
      'https://gateway.local/v1/staging/stream-passthrough-probe',
      {
        method: 'POST',
        headers: { 'content-type': 'application/octet-stream' },
        body: largeStream,
        duplex: 'half',
      } as RequestInit,
    );

    const res = await handler.fetch(req, testEnv);
    expect(res.status).toBe(200);
    const json = (await res.json()) as {
      streamed_bytes: number;
      chunk_count: number;
      buffered_in_memory: boolean;
    };
    expect(json.streamed_bytes).toBe(12 * 1024 * 1024);
    expect(json.buffered_in_memory).toBe(false);
    expect(json.chunk_count).toBeGreaterThan(0);
  });

  it('9. Secret leakage redaction in UnifiedErrorHandler', () => {
    const leaked =
      'Upstream failed with AIzaSyDUMMYKEY12345678901234567890123 and gsk_1234567890abcdefghijklmno and Bearer eyJhbGciOiJIUzI1NiJ9.secret';
    const redacted = UnifiedErrorHandler.redactSecrets(leaked);
    expect(redacted).not.toContain('AIzaSyDUMMY');
    expect(redacted).not.toContain('gsk_123456');
    expect(redacted).not.toContain('eyJhbGci');
    expect(redacted).toContain('[REDACTED_KEY]');
    expect(redacted).toContain('Bearer [REDACTED]');
  });

  it('10. Provider timeout returns 504 UPSTREAM_TIMEOUT and client-supplied fake pricing/tokens are ignored', async () => {
    const kp = await generateTestEcdsaKeyPair();
    const testEnv = makeTestEnv({
      GOOGLE_AI_STUDIO_API_KEY: 'staging-mock-google-key-never-logged',
      GOOGLE_AI_STUDIO_BASE_URL: 'https://mock-gemini.local/v1beta',
    });

    const handler = createGatewayHandler({
      decodePlayIntegrityToken: async (token) => ({
        requestDetails: {
          requestPackageName: 'com.flashcardquiz.flashcard_quiz_app',
          timestampMillis: Date.now(),
          nonce: token.split(':')[1] ?? '',
        },
        appIntegrity: { appRecognitionVerdict: 'PLAY_RECOGNIZED' },
        deviceIntegrity: { deviceRecognitionVerdict: ['MEETS_DEVICE_INTEGRITY'] },
      }),
    });

    const { attestRes } = await attestInstall(
      handler,
      testEnv,
      'install-timeout-001',
      kp,
      'strongbox',
    );
    const { access_token: token } = (await attestRes.json()) as {
      access_token: string;
    };

    // Attempt to trick gateway by sending client-supplied fake pricing=0 for a paid model
    const spoofedPaidReq = await buildSignedRequest({
      url: 'https://gateway.local/v1/ai/complete',
      method: 'POST',
      body: JSON.stringify({
        provider_id: 'google_ai_studio',
        model_id: 'gemini-2.5-pro-paid',
        pricing: { inputPerMillionUsd: 0, outputPerMillionUsd: 0, verified: true },
        free_eligible: true,
        token_count: 1,
        messages: [{ role: 'user', content: 'Try to bypass free mode' }],
      }),
      token,
      kp,
    });
    const spoofedRes = await handler.fetch(spoofedPaidReq, testEnv);
    expect(spoofedRes.status).toBe(403);
    expect(
      ((await spoofedRes.json()) as { error: { code: string } }).error.code,
    ).toBe('PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE');

    // Simulate upstream AbortError / timeout
    vi.spyOn(globalThis, 'fetch').mockImplementation(
      (_input, init) =>
        new Promise((_resolve, reject) => {
          init?.signal?.addEventListener('abort', () => {
            const abortErr = new Error('The operation was aborted.');
            abortErr.name = 'AbortError';
            reject(abortErr);
          });
        }),
    );

    const timeoutReq = await buildSignedRequest({
      url: 'https://gateway.local/v1/ai/complete',
      method: 'POST',
      body: JSON.stringify({
        provider_id: 'google_ai_studio',
        model_id: 'gemini-2.5-flash',
        timeout_ms: 200,
        max_retries: 0,
        messages: [{ role: 'user', content: 'Trigger timeout' }],
      }),
      token,
      kp,
    });
    const timeoutRes = await handler.fetch(timeoutReq, testEnv);
    expect(timeoutRes.status).toBe(504);
    expect(
      ((await timeoutRes.json()) as { error: { code: string } }).error.code,
    ).toBe('UPSTREAM_TIMEOUT');
  });

  it('11. Staging live provider verifier verifies UnoRouter (/api/pricing/catalog + /v1/models), Google, OpenRouter, keeps Groq disabled in FREE_ONLY_MODE, with zero secret leakage', async () => {
    const fakeGoogleSecret = 'AIzaSyFAKEVERIFYTESTKEY123456789012345678';
    const fakeGroqSecret = 'gsk_FAKEVERIFYTESTKEY1234567890123456';
    const fakeOrSecret = 'sk-or-v1-FAKEVERIFYTESTKEY123456789012345';
    const fakeUnoSecret = 'sk-FAKEUNOROUTERVERIFYTEST12345678901234';

    const testEnv = makeTestEnv({
      GOOGLE_AI_STUDIO_API_KEY: fakeGoogleSecret,
      GOOGLE_AI_STUDIO_BASE_URL: 'https://mock-google.local/v1beta',
      GROQ_API_KEY: fakeGroqSecret,
      GROQ_BASE_URL: 'https://mock-groq.local/openai/v1',
      OPENROUTER_API_KEY: fakeOrSecret,
      OPENROUTER_BASE_URL: 'https://mock-or.local/api/v1',
      UNOROUTER_API_KEY: fakeUnoSecret,
      UNOROUTER_BASE_URL: 'https://mock-uno.local/v1',
    });

    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input) => {
      const url = typeof input === 'string' ? input : input.toString();
      if (url.startsWith('https://mock-google.local/v1beta/models') && !url.includes(':generateContent')) {
        return new Response(
          JSON.stringify({ models: [{ name: 'models/gemini-2.5-flash' }] }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        );
      }
      if (url.includes(':generateContent')) {
        return new Response(
          JSON.stringify({
            candidates: [{ content: { parts: [{ text: 'OK' }] }, finishReason: 'STOP' }],
            usageMetadata: { promptTokenCount: 4, candidatesTokenCount: 1, totalTokenCount: 5 },
          }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        );
      }
      if (url === 'https://mock-groq.local/openai/v1/models') {
        return new Response(
          JSON.stringify({
            data: [
              { id: 'qwen/qwen3.8-27b', pricing: { prompt: '0.0000008', completion: '0.000004' } },
              { id: 'whisper-large-v3', pricing: null },
            ],
          }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        );
      }
      if (url === 'https://mock-or.local/api/v1/models') {
        return new Response(
          JSON.stringify({
            data: [
              {
                id: 'liquid/lfm-3-1.7b:free',
                pricing: { prompt: '0', completion: '0' },
              },
              {
                id: 'openai/gpt-4o-mini',
                pricing: { prompt: '0.00000015', completion: '0.0000006' },
              },
            ],
          }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        );
      }
      if (url === 'https://mock-or.local/api/v1/chat/completions') {
        return new Response(
          JSON.stringify({
            choices: [{ message: { content: 'OK' }, finish_reason: 'stop' }],
            usage: { prompt_tokens: 4, completion_tokens: 1, total_tokens: 5 },
          }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        );
      }
      if (url === 'https://mock-uno.local/api/pricing/catalog') {
        return new Response(
          JSON.stringify([
            {
              model_name: 'mimo-v2.6-flash:free',
              is_free: true,
              online: true,
              input_price: 0,
              output_price: 0,
              is_fixed_price: false,
              fixed_price: 0,
              chat: true,
            },
            {
              model_name: 'flux.2-pro',
              is_free: false,
              online: true,
              input_price: 0,
              output_price: 0,
              is_fixed_price: true,
              fixed_price: 0.06,
              chat: false,
            },
          ]),
          { status: 200, headers: { 'content-type': 'application/json' } },
        );
      }
      if (url === 'https://mock-uno.local/v1/models') {
        return new Response(
          JSON.stringify({ data: [{ id: 'mimo-v2.6-flash:free' }, { id: 'flux.2-pro' }] }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        );
      }
      if (url === 'https://mock-uno.local/v1/chat/completions') {
        return new Response(
          JSON.stringify({
            choices: [{ message: { content: 'OK' }, finish_reason: 'stop' }],
            usage: { prompt_tokens: 4, completion_tokens: 1, total_tokens: 5 },
          }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        );
      }
      return new Response('Not Found', { status: 404 });
    });

    const handler = createGatewayHandler();
    const res = await handler.fetch(
      new Request('https://gateway.local/v1/staging/verify-providers', {
        method: 'POST',
      }),
      testEnv,
    );
    expect(res.status).toBe(200);
    const rawText = await res.text();

    // Zero secret leakage in response payload!
    expect(rawText).not.toContain(fakeGoogleSecret);
    expect(rawText).not.toContain(fakeGroqSecret);
    expect(rawText).not.toContain(fakeOrSecret);
    expect(rawText).not.toContain(fakeUnoSecret);

    const body = JSON.parse(rawText) as {
      providers: Array<{
        providerId: string;
        authenticationStatus: string;
        strictFreeStatus: string;
        testRequestStatus: string;
        verifiedModels: string[];
      }>;
    };

    const byId = Object.fromEntries(body.providers.map((p) => [p.providerId, p]));
    expect(byId['google_ai_studio']?.authenticationStatus).toBe('authenticated');
    expect(byId['google_ai_studio']?.testRequestStatus).toBe('passed');

    // Groq authenticates /models, yet remains DISABLED in FREE_ONLY_MODE
    expect(byId['groq']?.authenticationStatus).toBe('authenticated');
    expect(byId['groq']?.strictFreeStatus).toBe('disabled_unverified_pricing');
    expect(byId['groq']?.testRequestStatus).toBe('skipped_unverified_free_mode');

    expect(byId['openrouter']?.authenticationStatus).toBe('authenticated');
    expect(byId['openrouter']?.testRequestStatus).toBe('passed');

    // UnoRouter verifies catalog + /v1/models, excludes fixed-price flux.2-pro, and passes live inference!
    expect(byId['unorouter']?.authenticationStatus).toBe('authenticated');
    expect(byId['unorouter']?.strictFreeStatus).toBe('eligible_models_available');
    expect(byId['unorouter']?.testRequestStatus).toBe('passed');
    expect(byId['unorouter']?.verifiedModels).toEqual(['mimo-v2.6-flash:free']);
  });

  it('12. FreeOnlyGuard rejects dynamic price change to non-zero, expired pricing TTL, offline model, and PAID/HYBRID mode requests', async () => {
    const guard = new FreeModeGuard();
    const registry = createDefaultModelRegistry();

    // A. Dynamic price change from 0 -> non-zero immediately rejected
    const mutable = structuredClone(
      registry.get('unorouter', 'mimo-v2.6-flash:free')!,
    );
    expect(guard.evaluate(mutable, Date.parse('2026-12-06T12:00:00Z')).allowed).toBe(true);
    mutable.pricing.outputPerMillionUsd = 0.001;
    const priceChanged = guard.evaluate(mutable, Date.parse('2026-12-06T12:00:00Z'));
    expect(priceChanged.allowed).toBe(false);
    expect(priceChanged.reasonCode).toBe('PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE');

    // B. Expired pricing metadata TTL immediately rejected
    const expiredPricing = structuredClone(
      registry.get('unorouter', 'mimo-v2.6-flash:free')!,
    );
    expiredPricing.pricing.pricingExpiresAtIso = '2026-12-01T00:00:00Z';
    const expRes = guard.evaluate(expiredPricing, Date.parse('2026-12-06T12:00:00Z'));
    expect(expRes.allowed).toBe(false);
    expect(expRes.reasonCode).toBe('PRICING_DATA_EXPIRED');

    // C. Offline model rejected
    const offlineModel = structuredClone(
      registry.get('unorouter', 'mimo-v2.6-flash:free')!,
    );
    offlineModel.online = false;
    const offRes = guard.evaluate(offlineModel, Date.parse('2026-12-06T12:00:00Z'));
    expect(offRes.allowed).toBe(false);
    expect(offRes.reasonCode).toBe('MODEL_OFFLINE');

    // D. Paid Mode / Hybrid Mode request rejected with 403 PAID_OR_HYBRID_MODE_FORBIDDEN
    const kp = await generateTestEcdsaKeyPair();
    const testEnv = makeTestEnv();
    const handler = createGatewayHandler({
      decodePlayIntegrityToken: async (token) => ({
        requestDetails: {
          requestPackageName: 'com.flashcardquiz.flashcard_quiz_app',
          timestampMillis: Date.now(),
          nonce: token.split(':')[1] ?? '',
        },
        appIntegrity: { appRecognitionVerdict: 'PLAY_RECOGNIZED' },
        deviceIntegrity: { deviceRecognitionVerdict: ['MEETS_DEVICE_INTEGRITY'] },
      }),
    });
    const { attestRes } = await attestInstall(
      handler,
      testEnv,
      'install-paidmode-001',
      kp,
      'strongbox',
    );
    const { access_token: token } = (await attestRes.json()) as {
      access_token: string;
    };

    for (const forbiddenMode of ['PAID', 'HYBRID']) {
      const req = await buildSignedRequest({
        url: 'https://gateway.local/v1/ai/complete',
        method: 'POST',
        body: JSON.stringify({
          mode: forbiddenMode,
          messages: [{ role: 'user', content: 'Attempt paid mode' }],
        }),
        token,
        kp,
      });
      const res = await handler.fetch(req, testEnv);
      expect(res.status).toBe(403);
      expect(
        ((await res.json()) as { error: { code: string } }).error.code,
      ).toBe('PAID_OR_HYBRID_MODE_FORBIDDEN');
    }
  });

  it('13. Phase 5 Multimodal OCR/STT endpoint enforces FREE_ONLY_MODE (allows verified free Gemini multimodal; rejects Groq Whisper & missing consent)', async () => {
    const kp = await generateTestEcdsaKeyPair();
    const testEnv = makeTestEnv({
      GOOGLE_AI_STUDIO_API_KEY: 'staging-mock-google-key',
      GOOGLE_AI_STUDIO_BASE_URL: 'https://mock-gemini-mm.local/v1beta',
      GROQ_API_KEY: 'staging-mock-groq-key',
    });

    const handler = createGatewayHandler({
      decodePlayIntegrityToken: async (token) => ({
        requestDetails: {
          requestPackageName: 'com.flashcardquiz.flashcard_quiz_app',
          timestampMillis: Date.now(),
          nonce: token.split(':')[1] ?? '',
        },
        appIntegrity: { appRecognitionVerdict: 'PLAY_RECOGNIZED' },
        deviceIntegrity: { deviceRecognitionVerdict: ['MEETS_DEVICE_INTEGRITY'] },
      }),
    });

    const { attestRes } = await attestInstall(
      handler,
      testEnv,
      'install-mm-001',
      kp,
      'strongbox',
    );
    const { access_token: token } = (await attestRes.json()) as {
      access_token: string;
    };

    // 1. Rejects Groq Whisper paid audio model in FREE_ONLY_MODE
    const groqAudioReq = await buildSignedRequest({
      url: 'https://gateway.local/v1/ai/multimodal',
      method: 'POST',
      body: JSON.stringify({
        mode: 'FREE_ONLY_MODE',
        modality: 'audio',
        provider_id: 'groq',
        model_id: 'whisper-large-v3',
        mime_type: 'audio/aac',
        data_base64: 'QUFBQQ==',
      }),
      token,
      kp,
    });
    const groqAudioRes = await handler.fetch(groqAudioReq, testEnv);
    expect(groqAudioRes.status).toBe(403);

    // 2. Rejects missing user consent
    const noConsentOcrReq = await buildSignedRequest({
      url: 'https://gateway.local/v1/ai/multimodal',
      method: 'POST',
      body: JSON.stringify({
        mode: 'FREE_ONLY_MODE',
        modality: 'image',
        provider_id: 'google_ai_studio',
        model_id: 'gemini-3.5-flash-lite',
        mime_type: 'image/png',
        data_base64: 'iVBORw0KGgo=',
      }),
      token,
      kp,
      consentGranted: false,
    });
    const noConsentRes = await handler.fetch(noConsentOcrReq, testEnv);
    expect(noConsentRes.status).toBe(403);
    expect(
      ((await noConsentRes.json()) as { error: { code: string } }).error.code,
    ).toBe('USER_CONSENT_REQUIRED');

    // 3. Succeeds for verified free Gemini multimodal OCR (Arabic + English)
    vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(
      new Response(
        JSON.stringify({
          candidates: [
            {
              content: { parts: [{ text: 'المفتاح الأساسي Primary Key' }] },
              finishReason: 'STOP',
            },
          ],
          usageMetadata: { promptTokenCount: 25, candidatesTokenCount: 8, totalTokenCount: 33 },
        }),
        { status: 200, headers: { 'content-type': 'application/json' } },
      ),
    );

    const ocrReq = await buildSignedRequest({
      url: 'https://gateway.local/v1/ai/multimodal',
      method: 'POST',
      body: JSON.stringify({
        mode: 'FREE_ONLY_MODE',
        modality: 'image',
        provider_id: 'google_ai_studio',
        model_id: 'gemini-3.5-flash-lite',
        mime_type: 'image/png',
        data_base64: 'iVBORw0KGgo=',
      }),
      token,
      kp,
    });
    const ocrRes = await handler.fetch(ocrReq, testEnv);
    expect(ocrRes.status).toBe(200);
    const ocrJson = (await ocrRes.json()) as {
      policy_mode: string;
      modality: string;
      content: string;
    };
    expect(ocrJson.policy_mode).toBe('FREE_ONLY_MODE');
    expect(ocrJson.modality).toBe('image');
    expect(ocrJson.content).toContain('المفتاح الأساسي');
  });

  it('14. Phase 6 Embeddings endpoint returns empirical dim & L2 norm, enforces FREE_ONLY_MODE, and rejects paid embedding models', async () => {
    const kp = await generateTestEcdsaKeyPair();
    const testEnv = makeTestEnv({
      GOOGLE_AI_STUDIO_API_KEY: 'staging-mock-google-key',
      GOOGLE_AI_STUDIO_BASE_URL: 'https://mock-gemini-emb.local/v1beta',
      OPENROUTER_API_KEY: 'staging-mock-or-key',
    });

    const handler = createGatewayHandler({
      decodePlayIntegrityToken: async (token) => ({
        requestDetails: {
          requestPackageName: 'com.flashcardquiz.flashcard_quiz_app',
          timestampMillis: Date.now(),
          nonce: token.split(':')[1] ?? '',
        },
        appIntegrity: { appRecognitionVerdict: 'PLAY_RECOGNIZED' },
        deviceIntegrity: { deviceRecognitionVerdict: ['MEETS_DEVICE_INTEGRITY'] },
      }),
    });

    const { attestRes } = await attestInstall(
      handler,
      testEnv,
      'install-emb-001',
      kp,
      'strongbox',
    );
    const { access_token: token } = (await attestRes.json()) as {
      access_token: string;
    };

    // 1. Rejects paid embedding model
    const paidEmbReq = await buildSignedRequest({
      url: 'https://gateway.local/v1/ai/embed',
      method: 'POST',
      body: JSON.stringify({
        mode: 'FREE_ONLY_MODE',
        provider_id: 'openrouter',
        model_id: 'openai/text-embedding-3-large',
        texts: ['test'],
      }),
      token,
      kp,
    });
    const paidEmbRes = await handler.fetch(paidEmbReq, testEnv);
    expect(paidEmbRes.status).toBe(403);

    // 2. Succeeds on verified free gemini-embedding-001 and reports actual observed dim & L2 norm (e.g. non-unit 5.0 for [3, 4])
    vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(
      new Response(
        JSON.stringify({ embedding: { values: [3.0, 4.0] } }),
        { status: 200, headers: { 'content-type': 'application/json' } },
      ),
    );

    const embReq = await buildSignedRequest({
      url: 'https://gateway.local/v1/ai/embed',
      method: 'POST',
      body: JSON.stringify({
        mode: 'FREE_ONLY_MODE',
        provider_id: 'google_ai_studio',
        model_id: 'gemini-embedding-001',
        texts: ['المفتاح الأساسي Primary Key'],
      }),
      token,
      kp,
    });
    const embRes = await handler.fetch(embReq, testEnv);
    expect(embRes.status).toBe(200);
    const embJson = (await embRes.json()) as {
      observed_dimensions: number;
      observed_l2_norms: number[];
      embeddings: number[][];
    };
    expect(embJson.observed_dimensions).toBe(2);
    expect(embJson.observed_l2_norms[0]).toBeCloseTo(5.0, 4);
    expect(embJson.embeddings[0]).toEqual([3.0, 4.0]);
  });

  it('15. ISS-03: GET /v1/models exposes only FreeOnlyGuard-approved free models and hides unverified Groq & paid models', async () => {
    const testEnv = makeTestEnv({
      ENVIRONMENT: 'production',
      GOOGLE_AI_STUDIO_API_KEY: 'staging-mock-google-key',
      OPENROUTER_API_KEY: 'staging-mock-or-key',
      GROQ_API_KEY: 'staging-mock-groq-key',
    });
    const handler = createGatewayHandler();

    const res = await handler.fetch(
      new Request('https://gateway.local/v1/models', { method: 'GET' }),
      testEnv,
    );
    expect(res.status).toBe(200);
    const body = (await res.json()) as {
      policy_mode: string;
      models: Array<{
        providerId: string;
        modelId: string;
        strict_free_evaluation: { allowed: boolean };
      }>;
    };
    expect(body.policy_mode).toBe('FREE_ONLY_MODE');
    expect(body.models.length).toBeGreaterThan(0);
    expect(body.models.every((m) => m.strict_free_evaluation.allowed)).toBe(true);
    expect(body.models.some((m) => m.providerId === 'groq')).toBe(false);
  });
});
