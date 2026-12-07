import { D1QuotaManager } from './db/quota_manager';
import {
  GatewayError,
  UnifiedErrorHandler,
} from './errors/unified_error_handler';
import { GoogleAiStudioAdapter } from './providers/adapters/google_ai_studio_adapter';
import { GroqAdapter } from './providers/adapters/groq_adapter';
import { OpenRouterAdapter } from './providers/adapters/openrouter_adapter';
import { UnoRouterAdapter } from './providers/adapters/unorouter_adapter';
import { FreeModeGuard, ModelSelector } from './providers/free_mode_guard';
import { verifyAllProvidersLive } from './providers/live_verifier';
import {
  createDefaultModelRegistry,
  ModelRegistry,
  ProviderCapabilityRegistry,
  ProviderHealthMonitor,
  ProviderRegistry,
} from './providers/registry';
import type { ChatMessage } from './providers/types';
import {
  buildCanonicalRequestSigningPayload,
  randomNonceBase64Url,
  sha256Hex,
  signJwtHs256,
  verifyEcdsaP256Signature,
  verifyJwtHs256,
} from './security/crypto';
import { validatePlayIntegrityVerdict } from './security/play_integrity';
import { decodePlayIntegrityTokenWithGoogle } from './security/play_integrity_decoder';
import type {
  Env,
  JwtClaims,
  KeySecurityLevel,
  PlayIntegrityDecodedPayload,
  ProviderId,
  StructuredGatewayLog,
} from './types';

export interface GatewayRuntimeDependencies {
  modelRegistry?: ModelRegistry;
  healthMonitor?: ProviderHealthMonitor;
  decodePlayIntegrityToken?: (
    integrityToken: string,
    env: Env,
  ) => Promise<PlayIntegrityDecodedPayload>;
  nowMs?: () => number;
}

const defaultHealthMonitor = new ProviderHealthMonitor(3, 30_000);

function emitLog(entry: StructuredGatewayLog): void {
  console.log(JSON.stringify(entry));
}

function parsePositiveInt(val: string | undefined, fallback: number): number {
  const n = Number(val);
  return Number.isFinite(n) && n > 0 ? Math.floor(n) : fallback;
}

function estimateServerTokens(messages: ChatMessage[], maxTokens?: number): number {
  const chars = messages.reduce((sum, m) => sum + (m.content?.length ?? 0), 0);
  const inputEst = Math.max(1, Math.ceil(chars / 3.5));
  const outputEst = Math.min(4096, Math.max(64, maxTokens ?? 512));
  return inputEst + outputEst;
}

function buildProviderRegistry(env: Env): ProviderRegistry {
  const registry = new ProviderRegistry();
  registry.register(
    new GoogleAiStudioAdapter(
      env.GOOGLE_AI_STUDIO_API_KEY,
      env.GOOGLE_AI_STUDIO_BASE_URL ||
        'https://generativelanguage.googleapis.com/v1beta',
    ),
  );
  registry.register(
    new GroqAdapter(
      env.GROQ_API_KEY,
      env.GROQ_BASE_URL || 'https://api.groq.com/openai/v1',
    ),
  );
  registry.register(
    new OpenRouterAdapter(
      env.OPENROUTER_API_KEY,
      env.OPENROUTER_BASE_URL || 'https://openrouter.ai/api/v1',
    ),
  );
  registry.register(
    new UnoRouterAdapter(
      env.UNOROUTER_API_KEY,
      env.UNOROUTER_BASE_URL || 'https://api.unorouter.com/v1',
    ),
  );
  return registry;
}

function jsonResponse(
  data: unknown,
  status: number,
  correlationId: string,
  extraHeaders: Record<string, string> = {},
): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'x-correlation-id': correlationId,
      'cache-control': 'no-store',
      ...extraHeaders,
    },
  });
}

async function authenticateRequest(
  request: Request,
  env: Env,
  rawBody: string | Uint8Array,
  nowMs: number,
): Promise<{ claims: JwtClaims; publicKeySpkiB64: string }> {
  const jwtSecret = env.JWT_SIGNING_SECRET;
  if (!jwtSecret || jwtSecret.length < 16) {
    throw new GatewayError(
      503,
      'GATEWAY_AUTH_NOT_CONFIGURED',
      'Gateway JWT signing secret is not configured.',
      false,
    );
  }

  const authHeader = request.headers.get('authorization') ?? '';
  if (!authHeader.startsWith('Bearer ')) {
    throw new GatewayError(
      401,
      'MISSING_BEARER_TOKEN',
      'Missing or malformed Authorization Bearer token.',
      false,
    );
  }
  const token = authHeader.slice('Bearer '.length).trim();
  const jwtResult = await verifyJwtHs256(token, jwtSecret, Math.floor(nowMs / 1000));
  if (!jwtResult.valid) {
    throw new GatewayError(
      401,
      jwtResult.reason,
      `Access token rejected: ${jwtResult.reason}`,
      false,
    );
  }

  const installRow = await env.DB.prepare(
    `SELECT install_id, public_key_spki_b64, public_key_sha256, revoked_at
     FROM installs
     WHERE install_id = ?`,
  )
    .bind(jwtResult.claims.sub)
    .first<{
      install_id: string;
      public_key_spki_b64: string;
      public_key_sha256: string;
      revoked_at: number | null;
    }>();

  if (!installRow || installRow.revoked_at !== null) {
    throw new GatewayError(
      401,
      'INSTALL_NOT_REGISTERED_OR_REVOKED',
      'Install identity is unknown or revoked.',
      false,
    );
  }
  if (installRow.public_key_sha256 !== jwtResult.claims.pk) {
    throw new GatewayError(
      401,
      'INSTALL_KEY_MISMATCH',
      'Token key thumbprint does not match registered install key.',
      false,
    );
  }

  // Verify per-request ECDSA Proof-of-Possession signature
  const sigHeader = request.headers.get('x-pop-signature');
  const tsHeader = request.headers.get('x-pop-timestamp');
  const nonceHeader = request.headers.get('x-pop-nonce');
  if (!sigHeader || !tsHeader || !nonceHeader) {
    throw new GatewayError(
      401,
      'MISSING_POP_SIGNATURE',
      'Missing Proof-of-Possession signature headers.',
      false,
    );
  }

  const tsSec = Number(tsHeader);
  const nowSec = Math.floor(nowMs / 1000);
  if (!Number.isFinite(tsSec) || Math.abs(nowSec - tsSec) > 120) {
    throw new GatewayError(
      401,
      'POP_TIMESTAMP_EXPIRED',
      'Request Proof-of-Possession timestamp is outside allowed skew.',
      false,
    );
  }

  const url = new URL(request.url);
  const bodySha256 = await sha256Hex(rawBody);
  const canonical = buildCanonicalRequestSigningPayload({
    method: request.method,
    path: url.pathname,
    timestampSec: tsHeader,
    nonce: nonceHeader,
    bodySha256Hex: bodySha256,
  });

  const sigValid = await verifyEcdsaP256Signature(
    installRow.public_key_spki_b64,
    canonical,
    sigHeader,
  );
  if (!sigValid) {
    throw new GatewayError(
      401,
      'POP_SIGNATURE_INVALID',
      'ECDSA Proof-of-Possession signature verification failed.',
      false,
    );
  }

  return {
    claims: jwtResult.claims,
    publicKeySpkiB64: installRow.public_key_spki_b64,
  };
}

async function recordRequestAudit(
  db: D1Database,
  params: {
    correlationId: string;
    installId: string;
    endpoint: string;
    providerId: string | null;
    modelId: string | null;
    policyMode: string;
    selectionReason: string | null;
    failoverType: string | null;
    statusCode: number;
    inputTokens: number;
    outputTokens: number;
    d1WritesCount: number;
    latencyMs: number;
    errorCode: string | null;
    createdAt: number;
  },
): Promise<number> {
  const res = await db
    .prepare(
      `INSERT INTO gateway_request_logs (
        correlation_id, install_id, endpoint, provider_id, model_id,
        policy_mode, selection_reason, failover_type, status_code,
        input_tokens, output_tokens, d1_writes_count, latency_ms, error_code, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    )
    .bind(
      params.correlationId,
      params.installId,
      params.endpoint,
      params.providerId,
      params.modelId,
      params.policyMode,
      params.selectionReason,
      params.failoverType,
      params.statusCode,
      params.inputTokens,
      params.outputTokens,
      params.d1WritesCount,
      params.latencyMs,
      params.errorCode,
      params.createdAt,
    )
    .run();
  return res.meta.changes ?? 1;
}

export function createGatewayHandler(deps: GatewayRuntimeDependencies = {}) {
  return {
    async fetch(request: Request, env: Env): Promise<Response> {
      const startMs = (deps.nowMs ?? Date.now)();
      const correlationId =
        request.headers.get('x-correlation-id')?.trim() || crypto.randomUUID();
      const url = new URL(request.url);
      const modelRegistry = deps.modelRegistry ?? createDefaultModelRegistry();
      const healthMonitor = deps.healthMonitor ?? defaultHealthMonitor;
      const providerRegistry = buildProviderRegistry(env);
      const capabilityRegistry = new ProviderCapabilityRegistry(modelRegistry);
      const freeModeGuard = new FreeModeGuard();
      const modelSelector = new ModelSelector(
        providerRegistry,
        modelRegistry,
        healthMonitor,
        freeModeGuard,
      );

      const quotaManager = new D1QuotaManager(env.DB, {
        dailyRequestLimit: parsePositiveInt(env.DAILY_REQUEST_LIMIT, 200),
        dailyTokenLimit: parsePositiveInt(env.DAILY_TOKEN_LIMIT, 250_000),
        minuteRequestLimit: parsePositiveInt(env.MINUTE_REQUEST_LIMIT, 20),
      });

      try {
        // 1. Health endpoint
        if (request.method === 'GET' && url.pathname === '/health') {
          return jsonResponse(
            {
              status: 'ok',
              environment: env.ENVIRONMENT,
              mode: 'FREE_ONLY_MODE',
              providers: providerRegistry.listAll().map((p) => ({
                provider_id: p.providerId,
                configured: p.isConfigured(),
                health: healthMonitor.getState(p.providerId, startMs),
              })),
            },
            200,
            correlationId,
          );
        }

        // 2. Model registry catalog (KV read-only cache allowed; zero quota writes in KV)
        if (request.method === 'GET' && url.pathname === '/v1/models') {
          const cached = await env.CACHE.get('catalog:v1:models');
          if (cached) {
            return new Response(cached, {
              status: 200,
              headers: {
                'content-type': 'application/json; charset=utf-8',
                'x-correlation-id': correlationId,
                'x-cache': 'HIT',
              },
            });
          }

          const models = modelRegistry
            .listAll()
            .map((m) => ({
              ...m,
              provider_configured: providerRegistry.isEnabled(m.providerId),
              strict_free_evaluation: freeModeGuard.evaluate(m, startMs),
              streaming_capable: capabilityRegistry.supportsStreaming(
                m.providerId,
                m.modelId,
              ),
            }))
            .filter((m) => m.strict_free_evaluation.allowed);

          return jsonResponse(
            {
              policy_mode: 'FREE_ONLY_MODE',
              models,
            },
            200,
            correlationId,
            { 'x-cache': 'MISS' },
          );
        }

        // 3. Issue Play Integrity + Keystore attestation challenge
        if (request.method === 'POST' && url.pathname === '/v1/auth/challenge') {
          const body = (await request.json()) as {
            install_id?: string;
            public_key_spki_b64?: string;
          };
          if (
            !body.install_id ||
            body.install_id.length < 8 ||
            !body.public_key_spki_b64 ||
            body.public_key_spki_b64.length < 32
          ) {
            throw new GatewayError(
              400,
              'INVALID_CHALLENGE_REQUEST',
              'install_id and public_key_spki_b64 are required.',
              false,
            );
          }

          const pubKeySha = await sha256Hex(body.public_key_spki_b64.trim());
          const nonce = randomNonceBase64Url(32);
          const expiresAt = startMs + 120_000;

          await env.DB.prepare(
            `INSERT INTO attestation_challenges (
              nonce, install_id, public_key_sha256, expires_at, created_at
            ) VALUES (?, ?, ?, ?, ?)`,
          )
            .bind(nonce, body.install_id, pubKeySha, expiresAt, startMs)
            .run();

          return jsonResponse(
            {
              nonce,
              expires_at_ms: expiresAt,
              public_key_sha256: pubKeySha,
            },
            200,
            correlationId,
          );
        }

        // 4. Verify device attestation (PLAY_INTEGRITY or DIRECT_APK hardware keypair PoP) -> issue short-lived JWT
        if (request.method === 'POST' && url.pathname === '/v1/auth/attest') {
          const jwtSecret = env.JWT_SIGNING_SECRET;
          if (!jwtSecret || jwtSecret.length < 16) {
            throw new GatewayError(
              503,
              'GATEWAY_AUTH_NOT_CONFIGURED',
              'Gateway JWT signing secret is not configured.',
              false,
            );
          }

          const isDirectApkMode =
            !deps.decodePlayIntegrityToken &&
            (env.ATTESTATION_MODE ?? 'PLAY_INTEGRITY').toUpperCase() ===
              'DIRECT_APK';

          const body = (await request.json()) as {
            install_id?: string;
            public_key_spki_b64?: string;
            key_security_level?: KeySecurityLevel;
            nonce?: string;
            nonce_signature_b64?: string;
            play_integrity_token?: string;
            app_package?: string;
          };

          if (
            !body.install_id ||
            !body.public_key_spki_b64 ||
            !body.nonce ||
            !body.nonce_signature_b64 ||
            (!isDirectApkMode && !body.play_integrity_token)
          ) {
            throw new GatewayError(
              400,
              'INVALID_ATTESTATION_REQUEST',
              'Missing required attestation fields.',
              false,
            );
          }

          const keySecurityLevel: KeySecurityLevel =
            body.key_security_level === 'strongbox' ||
            body.key_security_level === 'tee' ||
            body.key_security_level === 'software'
              ? body.key_security_level
              : 'unknown';

          const pubKeySha = await sha256Hex(body.public_key_spki_b64.trim());

          // Atomically consume single-use challenge nonce (replay prevention)
          const challengeConsume = await env.DB.prepare(
            `UPDATE attestation_challenges
             SET consumed_at = ?
             WHERE nonce = ?
               AND install_id = ?
               AND public_key_sha256 = ?
               AND consumed_at IS NULL
               AND expires_at >= ?`,
          )
            .bind(startMs, body.nonce, body.install_id, pubKeySha, startMs)
            .run();

          if ((challengeConsume.meta.changes ?? 0) !== 1) {
            throw new GatewayError(
              401,
              'INVALID_OR_EXPIRED_CHALLENGE',
              'Attestation challenge is missing, expired, mismatched, or already consumed.',
              false,
            );
          }

          // Verify ECDSA keypair Proof-of-Possession over the server-issued nonce
          const nonceSigValid = await verifyEcdsaP256Signature(
            body.public_key_spki_b64.trim(),
            body.nonce,
            body.nonce_signature_b64,
          );
          if (!nonceSigValid) {
            throw new GatewayError(
              401,
              'ATTESTATION_KEY_SIGNATURE_INVALID',
              'Install keypair signature over attestation nonce is invalid.',
              false,
            );
          }

          let appVerdict = 'DIRECT_APK_ENROLLED';
          let deviceVerdicts: string[] = [`KEYSTORE_${keySecurityLevel.toUpperCase()}`];
          let hardwareBackedKey =
            keySecurityLevel === 'strongbox' || keySecurityLevel === 'tee';

          if (isDirectApkMode) {
            // Direct APK customer enrollment policy:
            // 1. Package name must match expected Android applicationId.
            if (
              body.app_package &&
              body.app_package.trim() !== env.ANDROID_PACKAGE_NAME
            ) {
              throw new GatewayError(
                403,
                'PACKAGE_NAME_MISMATCH',
                'Application package does not match expected package.',
                false,
              );
            }

            // 2. Require hardware-backed AndroidKeyStore (StrongBox or standard TEE).
            const allowSw =
              env.ENVIRONMENT === 'staging' &&
              env.ALLOW_SOFTWARE_KEYSTORE_IN_STAGING === 'true';
            if (
              keySecurityLevel !== 'strongbox' &&
              keySecurityLevel !== 'tee' &&
              !(allowSw && keySecurityLevel === 'software')
            ) {
              throw new GatewayError(
                403,
                'KEYSTORE_HARDWARE_BACKING_REQUIRED',
                'Hardware-backed AndroidKeyStore (StrongBox or TEE) is required.',
                false,
              );
            }

            // 3. Enforce per-install key binding & safe revocation/re-enrollment policy.
            const existingInstall = await env.DB.prepare(
              `SELECT public_key_sha256, revoked_at FROM installs WHERE install_id = ?`,
            )
              .bind(body.install_id)
              .first<{ public_key_sha256: string; revoked_at: number | null }>();

            if (existingInstall) {
              if (
                existingInstall.revoked_at === null &&
                existingInstall.public_key_sha256 !== pubKeySha
              ) {
                throw new GatewayError(
                  403,
                  'INSTALL_KEY_MISMATCH',
                  'Install ID is already bound to a different hardware key.',
                  false,
                );
              }
              if (
                existingInstall.revoked_at !== null &&
                existingInstall.public_key_sha256 === pubKeySha
              ) {
                throw new GatewayError(
                  403,
                  'INSTALL_REVOKED_NEW_KEY_REQUIRED',
                  'This hardware key was revoked; generate a new keypair to re-enroll.',
                  false,
                );
              }
            }
          } else {
            const decoderFn =
              deps.decodePlayIntegrityToken ?? decodePlayIntegrityTokenWithGoogle;
            const decoded = await decoderFn(body.play_integrity_token!, env);

            const verdictCheck = validatePlayIntegrityVerdict(
              decoded,
              keySecurityLevel,
              {
                expectedPackageName: env.ANDROID_PACKAGE_NAME,
                expectedNonce: body.nonce,
                maxTimestampSkewMs: 120_000,
                nowMs: startMs,
                allowSoftwareKeystore:
                  env.ENVIRONMENT === 'staging' &&
                  env.ALLOW_SOFTWARE_KEYSTORE_IN_STAGING === 'true',
              },
            );

            if (!verdictCheck.valid) {
              emitLog({
                ts: new Date(startMs).toISOString(),
                level: 'warn',
                correlation_id: correlationId,
                event: 'attestation_rejected',
                install_id: body.install_id,
                error_code: verdictCheck.reasonCode,
                detail: {
                  app_verdict: verdictCheck.appRecognitionVerdict,
                  device_verdicts: verdictCheck.deviceRecognitionVerdicts,
                  key_security_level: keySecurityLevel,
                },
              });
              throw new GatewayError(
                403,
                verdictCheck.reasonCode,
                `Play Integrity or Keystore verification failed: ${verdictCheck.reasonCode}`,
                false,
              );
            }
            appVerdict = verdictCheck.appRecognitionVerdict ?? 'PLAY_RECOGNIZED';
            deviceVerdicts = verdictCheck.deviceRecognitionVerdicts;
            hardwareBackedKey = verdictCheck.hardwareBackedKey;
          }

          await env.DB.prepare(
            `INSERT INTO installs (
              install_id, public_key_spki_b64, public_key_sha256,
              key_security_level, app_recognition_verdict, device_integrity_json,
              registered_at, last_seen_at, revoked_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULL)
            ON CONFLICT(install_id) DO UPDATE SET
              public_key_spki_b64 = excluded.public_key_spki_b64,
              public_key_sha256 = excluded.public_key_sha256,
              key_security_level = excluded.key_security_level,
              app_recognition_verdict = excluded.app_recognition_verdict,
              device_integrity_json = excluded.device_integrity_json,
              last_seen_at = excluded.last_seen_at,
              revoked_at = NULL`,
          )
            .bind(
              body.install_id,
              body.public_key_spki_b64.trim(),
              pubKeySha,
              keySecurityLevel,
              appVerdict,
              JSON.stringify(deviceVerdicts),
              startMs,
              startMs,
            )
            .run();

          const ttlSec = Math.min(
            1800,
            parsePositiveInt(env.JWT_TTL_SECONDS, 900),
          );
          const nowSec = Math.floor(startMs / 1000);
          const claims: JwtClaims = {
            sub: body.install_id,
            iss: 'flashcard-ai-gateway',
            aud: env.ANDROID_PACKAGE_NAME,
            iat: nowSec,
            exp: nowSec + ttlSec,
            jti: crypto.randomUUID(),
            ksl: keySecurityLevel,
            pk: pubKeySha,
          };

          const accessToken = await signJwtHs256(claims, jwtSecret);
          return jsonResponse(
            {
              access_token: accessToken,
              token_type: 'Bearer',
              expires_in: ttlSec,
              key_security_level: keySecurityLevel,
              hardware_backed_key: hardwareBackedKey,
              attestation_mode: isDirectApkMode ? 'DIRECT_APK' : 'PLAY_INTEGRITY',
            },
            200,
            correlationId,
          );
        }

        // 4b. Authenticated device revocation (unenroll & invalidate keypair binding)
        if (request.method === 'POST' && url.pathname === '/v1/auth/revoke') {
          const rawBody = await request.text();
          const auth = await authenticateRequest(request, env, rawBody, startMs);
          await env.DB.prepare(
            `UPDATE installs SET revoked_at = ? WHERE install_id = ?`,
          )
            .bind(startMs, auth.claims.sub)
            .run();
          return jsonResponse(
            {
              revoked: true,
              install_id: auth.claims.sub,
              revoked_at: startMs,
            },
            200,
            correlationId,
          );
        }

        // 5. Authenticated quota inspection
        if (request.method === 'GET' && url.pathname === '/v1/quota') {
          const auth = await authenticateRequest(request, env, '', startMs);
          const snapshot = await quotaManager.getQuotaSnapshot(
            auth.claims.sub,
            startMs,
          );
          return jsonResponse(
            {
              policy_mode: 'FREE_ONLY_MODE',
              quota: snapshot,
            },
            200,
            correlationId,
          );
        }

        // 6. Authenticated AI completion & SSE streaming endpoint
        if (request.method === 'POST' && url.pathname === '/v1/ai/complete') {
          const rawBody = await request.text();
          const auth = await authenticateRequest(request, env, rawBody, startMs);

          // Server-side defense-in-depth: require explicit client consent attestation header
          if (request.headers.get('x-user-ai-consent') !== 'granted') {
            throw new GatewayError(
              403,
              'USER_CONSENT_REQUIRED',
              'Explicit user privacy consent is required before transmitting content to external AI providers.',
              false,
            );
          }

          let payload: {
            mode?: string;
            provider_id?: ProviderId;
            model_id?: string;
            messages?: ChatMessage[];
            temperature?: number;
            max_tokens?: number;
            stream?: boolean;
            allow_same_model_failover?: boolean;
            allow_different_model_fallback?: boolean;
            approved_fallback_models?: string[];
            timeout_ms?: number;
            max_retries?: number;
            // Client-supplied pricing / token_count / free_eligible MUST be ignored!
          };
          try {
            payload = JSON.parse(rawBody);
          } catch {
            throw new GatewayError(
              400,
              'INVALID_JSON_BODY',
              'Request body must be valid JSON.',
              false,
            );
          }

          // Explicitly forbid Paid Mode or Hybrid Mode under FREE_ONLY_MODE
          if (
            payload.mode !== undefined &&
            payload.mode !== 'FREE_ONLY_MODE'
          ) {
            throw new GatewayError(
              403,
              'PAID_OR_HYBRID_MODE_FORBIDDEN',
              `Operating mode "${payload.mode}" is forbidden. Gateway enforces FREE_ONLY_MODE exclusively.`,
              false,
            );
          }

          if (
            !Array.isArray(payload.messages) ||
            payload.messages.length === 0 ||
            payload.messages.some(
              (m) =>
                !m ||
                typeof m.content !== 'string' ||
                m.content.trim().length === 0,
            )
          ) {
            throw new GatewayError(
              400,
              'INVALID_MESSAGES',
              'messages must be a non-empty array of valid message objects.',
              false,
            );
          }

          // Server-computed token estimate (never trust client token_count)
          const serverEstimatedTokens = estimateServerTokens(
            payload.messages,
            payload.max_tokens,
          );

          // Atomic D1 quota + rate-limit reservation
          const quotaRes = await quotaManager.reserveQuotaAtomic(
            auth.claims.sub,
            serverEstimatedTokens,
            startMs,
          );

          if (!quotaRes.allowed) {
            await recordRequestAudit(env.DB, {
              correlationId,
              installId: auth.claims.sub,
              endpoint: url.pathname,
              providerId: payload.provider_id ?? null,
              modelId: payload.model_id ?? null,
              policyMode: 'FREE_ONLY_MODE',
              selectionReason: null,
              failoverType: null,
              statusCode: 429,
              inputTokens: 0,
              outputTokens: 0,
              d1WritesCount: quotaRes.d1WritesCount + 1,
              latencyMs: (deps.nowMs ?? Date.now)() - startMs,
              errorCode: quotaRes.reasonCode,
              createdAt: startMs,
            });
            throw new GatewayError(
              429,
              quotaRes.reasonCode,
              quotaRes.reasonCode === 'RATE_LIMIT_MINUTE_EXCEEDED'
                ? 'Per-minute rate limit exceeded.'
                : 'Daily quota limit exceeded.',
              true,
              undefined,
              { quota: quotaRes.snapshot },
            );
          }

          // Strict Free Mode model selection (ignores any client pricing claims)
          const selection = modelSelector.select({
            requestedProviderId: payload.provider_id,
            requestedModelId: payload.model_id,
            requireStreaming: Boolean(payload.stream),
            inputCapability: 'text',
            allowSameModelProviderFailover:
              payload.allow_same_model_failover ?? true,
            allowDifferentModelFallback:
              payload.allow_different_model_fallback ?? false,
            approvedFallbackModelKeys: payload.approved_fallback_models,
            nowMs: startMs,
          });

          const adapter = providerRegistry.get(selection.selected.providerId);
          if (!adapter) {
            throw new GatewayError(
              503,
              'PROVIDER_ADAPTER_MISSING',
              'Selected provider adapter is unavailable.',
              false,
            );
          }

          const providerRequest = {
            modelId: selection.selected.modelId,
            messages: payload.messages,
            temperature: payload.temperature,
            maxTokens: payload.max_tokens,
            stream: Boolean(payload.stream),
            correlationId,
            timeoutMs: Math.min(30_000, Math.max(200, payload.timeout_ms ?? 15_000)),
            maxRetries: Math.min(2, Math.max(0, payload.max_retries ?? 1)),
          };

          if (payload.stream) {
            try {
              const streamResult = await adapter.streamComplete(providerRequest);
              const latencyMs = (deps.nowMs ?? Date.now)() - startMs;
              healthMonitor.recordSuccess(
                selection.selected.providerId,
                latencyMs,
                startMs,
              );

              const auditWrites = await recordRequestAudit(env.DB, {
                correlationId,
                installId: auth.claims.sub,
                endpoint: url.pathname,
                providerId: selection.selected.providerId,
                modelId: selection.selected.modelId,
                policyMode: 'FREE_ONLY_MODE',
                selectionReason: selection.selectionReason,
                failoverType: selection.failoverType,
                statusCode: 200,
                inputTokens: serverEstimatedTokens,
                outputTokens: 0,
                d1WritesCount: quotaRes.d1WritesCount + 1,
                latencyMs,
                errorCode: null,
                createdAt: startMs,
              });

              const totalD1Writes = quotaRes.d1WritesCount + auditWrites;
              emitLog({
                ts: new Date(startMs).toISOString(),
                level: 'info',
                correlation_id: correlationId,
                event: 'ai_stream_started',
                install_id: auth.claims.sub,
                provider_id: selection.selected.providerId,
                model_id: selection.selected.modelId,
                status_code: 200,
                latency_ms: latencyMs,
                d1_writes: totalD1Writes,
              });

              return new Response(streamResult.stream, {
                status: 200,
                headers: {
                  'content-type': 'text/event-stream; charset=utf-8',
                  'cache-control': 'no-cache, no-transform',
                  'x-correlation-id': correlationId,
                  'x-selected-provider': selection.selected.providerId,
                  'x-selected-model': selection.selected.modelId,
                  'x-failover-type': selection.failoverType,
                  'x-d1-writes': String(totalD1Writes),
                },
              });
            } catch (err) {
              healthMonitor.recordFailure(
                selection.selected.providerId,
                err instanceof GatewayError ? err.code : 'STREAM_ERROR',
                startMs,
              );
              throw err;
            }
          }

          // Non-streaming JSON completion
          try {
            const result = await adapter.complete(providerRequest);
            healthMonitor.recordSuccess(
              selection.selected.providerId,
              result.latencyMs,
              startMs,
            );

            // Reconcile actual upstream tokens only if different from estimate
            const reconcileWrites =
              result.usage.totalTokens > 0
                ? await quotaManager.reconcileTokenDelta(
                    auth.claims.sub,
                    serverEstimatedTokens,
                    result.usage.totalTokens,
                    startMs,
                  )
                : 0;

            const auditWrites = await recordRequestAudit(env.DB, {
              correlationId,
              installId: auth.claims.sub,
              endpoint: url.pathname,
              providerId: selection.selected.providerId,
              modelId: selection.selected.modelId,
              policyMode: 'FREE_ONLY_MODE',
              selectionReason: selection.selectionReason,
              failoverType: selection.failoverType,
              statusCode: 200,
              inputTokens: result.usage.inputTokens,
              outputTokens: result.usage.outputTokens,
              d1WritesCount: quotaRes.d1WritesCount + reconcileWrites + 1,
              latencyMs: result.latencyMs,
              errorCode: null,
              createdAt: startMs,
            });

            const totalD1Writes =
              quotaRes.d1WritesCount + reconcileWrites + auditWrites;
            const latestQuota = await quotaManager.getQuotaSnapshot(
              auth.claims.sub,
              startMs,
            );

            emitLog({
              ts: new Date(startMs).toISOString(),
              level: 'info',
              correlation_id: correlationId,
              event: 'ai_complete_ok',
              install_id: auth.claims.sub,
              provider_id: selection.selected.providerId,
              model_id: selection.selected.modelId,
              status_code: 200,
              latency_ms: result.latencyMs,
              d1_writes: totalD1Writes,
            });

            return jsonResponse(
              {
                correlation_id: correlationId,
                policy_mode: 'FREE_ONLY_MODE',
                provider_id: result.providerId,
                model_id: result.modelId,
                failover_type: selection.failoverType,
                selection_reason: selection.selectionReason,
                content: result.content,
                finish_reason: result.finishReason,
                usage: result.usage,
                quota: latestQuota,
                d1_writes_count: totalD1Writes,
              },
              200,
              correlationId,
              { 'x-d1-writes': String(totalD1Writes) },
            );
          } catch (err) {
            healthMonitor.recordFailure(
              selection.selected.providerId,
              err instanceof GatewayError ? err.code : 'UPSTREAM_ERROR',
              startMs,
            );
            throw err;
          }
        }

        // 7. Staging-only large request / audio streaming passthrough feasibility probe
        // Streams request.body chunk-by-chunk without buffering full payload in Worker RAM.
        if (
          request.method === 'POST' &&
          url.pathname === '/v1/staging/stream-passthrough-probe'
        ) {
          if (env.ENVIRONMENT !== 'staging') {
            throw new GatewayError(404, 'NOT_FOUND', 'Route not found.', false);
          }
          if (!request.body) {
            throw new GatewayError(
              400,
              'EMPTY_STREAM_BODY',
              'Streaming body is required.',
              false,
            );
          }
          const reader = request.body.getReader();
          let totalBytes = 0;
          let chunkCount = 0;
          let maxChunkBytes = 0;
          while (true) {
            const { done, value } = await reader.read();
            if (done) break;
            if (value) {
              totalBytes += value.byteLength;
              chunkCount += 1;
              if (value.byteLength > maxChunkBytes) {
                maxChunkBytes = value.byteLength;
              }
            }
          }
          return jsonResponse(
            {
              correlation_id: correlationId,
              streamed_bytes: totalBytes,
              chunk_count: chunkCount,
              max_chunk_bytes: maxChunkBytes,
              buffered_in_memory: false,
              elapsed_ms: (deps.nowMs ?? Date.now)() - startMs,
            },
            200,
            correlationId,
          );
        }

        // 8. Staging-only live provider verification endpoint (zero secrets returned)
        if (
          request.method === 'POST' &&
          url.pathname === '/v1/staging/verify-providers'
        ) {
          if (env.ENVIRONMENT !== 'staging') {
            throw new GatewayError(404, 'NOT_FOUND', 'Route not found.', false);
          }
          const results = await verifyAllProvidersLive(
            env,
            modelRegistry,
            correlationId,
          );
          return jsonResponse(
            {
              correlation_id: correlationId,
              policy_mode: 'STRICT_FREE',
              verified_at: new Date(startMs).toISOString(),
              providers: results,
            },
            200,
            correlationId,
          );
        }

        // 9. Authenticated multimodal OCR / STT endpoint (FREE_ONLY_MODE + Consent + D1 Quota)
        if (request.method === 'POST' && url.pathname === '/v1/ai/multimodal') {
          const rawBody = await request.text();
          const auth = await authenticateRequest(request, env, rawBody, startMs);

          if (request.headers.get('x-user-ai-consent') !== 'granted') {
            throw new GatewayError(
              403,
              'USER_CONSENT_REQUIRED',
              'Explicit user privacy consent is required before sending images or audio to external AI providers.',
              false,
            );
          }

          let payload: {
            mode?: string;
            modality?: 'image' | 'audio';
            provider_id?: ProviderId;
            model_id?: string;
            mime_type?: string;
            data_base64?: string;
            prompt?: string;
            max_tokens?: number;
          };
          try {
            payload = JSON.parse(rawBody);
          } catch {
            throw new GatewayError(
              400,
              'INVALID_JSON_BODY',
              'Request body must be valid JSON.',
              false,
            );
          }

          if (
            payload.mode !== undefined &&
            payload.mode !== 'FREE_ONLY_MODE'
          ) {
            throw new GatewayError(
              403,
              'PAID_OR_HYBRID_MODE_FORBIDDEN',
              `Operating mode "${payload.mode}" is forbidden. Gateway enforces FREE_ONLY_MODE exclusively.`,
              false,
            );
          }

          if (
            (payload.modality !== 'image' && payload.modality !== 'audio') ||
            !payload.mime_type ||
            !payload.data_base64
          ) {
            throw new GatewayError(
              400,
              'INVALID_MULTIMODAL_REQUEST',
              'modality (image|audio), mime_type, and data_base64 are required.',
              false,
            );
          }

          const estTokens = Math.min(
            4096,
            Math.max(128, Math.ceil(payload.data_base64.length / 64)),
          );
          const quotaRes = await quotaManager.reserveQuotaAtomic(
            auth.claims.sub,
            estTokens,
            startMs,
          );
          if (!quotaRes.allowed) {
            throw new GatewayError(
              429,
              quotaRes.reasonCode,
              'Quota or rate limit exceeded.',
              true,
            );
          }

          const selection = modelSelector.select({
            requestedProviderId: payload.provider_id,
            requestedModelId: payload.model_id,
            inputCapability: payload.modality,
            allowSameModelProviderFailover: false,
            allowDifferentModelFallback: false,
            nowMs: startMs,
          });

          const adapter = providerRegistry.get(selection.selected.providerId);
          if (!adapter) {
            throw new GatewayError(
              503,
              'PROVIDER_ADAPTER_MISSING',
              'Selected provider adapter is unavailable.',
              false,
            );
          }

          const result = await adapter.complete({
            modelId: selection.selected.modelId,
            messages: [
              {
                role: 'user',
                content:
                  payload.prompt ??
                  (payload.modality === 'image'
                    ? 'Extract all visible Arabic and English text verbatim.'
                    : 'Transcribe all Arabic and English speech accurately with timestamps.'),
              },
            ],
            inlineMedia: {
              mimeType: payload.mime_type,
              dataBase64: payload.data_base64,
            },
            maxTokens: payload.max_tokens ?? 1024,
            temperature: 0,
            stream: false,
            correlationId,
            timeoutMs: 25_000,
            maxRetries: 1,
          });

          await recordRequestAudit(env.DB, {
            correlationId,
            installId: auth.claims.sub,
            endpoint: url.pathname,
            providerId: result.providerId,
            modelId: result.modelId,
            policyMode: 'FREE_ONLY_MODE',
            selectionReason: selection.selectionReason,
            failoverType: selection.failoverType,
            statusCode: 200,
            inputTokens: result.usage.inputTokens,
            outputTokens: result.usage.outputTokens,
            d1WritesCount: quotaRes.d1WritesCount + 1,
            latencyMs: result.latencyMs,
            errorCode: null,
            createdAt: startMs,
          });

          return jsonResponse(
            {
              correlation_id: correlationId,
              policy_mode: 'FREE_ONLY_MODE',
              modality: payload.modality,
              provider_id: result.providerId,
              model_id: result.modelId,
              content: result.content,
              usage: result.usage,
            },
            200,
            correlationId,
          );
        }

        // 10. Authenticated Embeddings endpoint (FREE_ONLY_MODE + Consent + Observed dim & L2 norm)
        if (request.method === 'POST' && url.pathname === '/v1/ai/embed') {
          const rawBody = await request.text();
          const auth = await authenticateRequest(request, env, rawBody, startMs);

          if (request.headers.get('x-user-ai-consent') !== 'granted') {
            throw new GatewayError(
              403,
              'USER_CONSENT_REQUIRED',
              'Explicit user privacy consent is required before generating cloud embeddings.',
              false,
            );
          }

          let payload: {
            mode?: string;
            provider_id?: ProviderId;
            model_id?: string;
            texts?: string[];
            output_dimensionality?: number;
          };
          try {
            payload = JSON.parse(rawBody);
          } catch {
            throw new GatewayError(
              400,
              'INVALID_JSON_BODY',
              'Request body must be valid JSON.',
              false,
            );
          }

          if (
            payload.mode !== undefined &&
            payload.mode !== 'FREE_ONLY_MODE'
          ) {
            throw new GatewayError(
              403,
              'PAID_OR_HYBRID_MODE_FORBIDDEN',
              `Operating mode "${payload.mode}" is forbidden. Gateway enforces FREE_ONLY_MODE exclusively.`,
              false,
            );
          }

          if (
            !Array.isArray(payload.texts) ||
            payload.texts.length === 0 ||
            payload.texts.length > 32 ||
            payload.texts.some((t) => typeof t !== 'string' || t.trim().length === 0)
          ) {
            throw new GatewayError(
              400,
              'INVALID_EMBEDDING_TEXTS',
              'texts must be a non-empty array (1..32) of non-empty strings.',
              false,
            );
          }

          const estTokens = Math.max(
            8,
            Math.ceil(
              payload.texts.reduce((sum, t) => sum + t.length, 0) / 3.5,
            ),
          );
          const quotaRes = await quotaManager.reserveQuotaAtomic(
            auth.claims.sub,
            estTokens,
            startMs,
          );
          if (!quotaRes.allowed) {
            throw new GatewayError(
              429,
              quotaRes.reasonCode,
              'Quota or rate limit exceeded.',
              true,
            );
          }

          const selection = modelSelector.select({
            requestedProviderId: payload.provider_id ?? 'google_ai_studio',
            requestedModelId: payload.model_id ?? 'gemini-embedding-001',
            inputCapability: 'text',
            allowSameModelProviderFailover: false,
            allowDifferentModelFallback: false,
            nowMs: startMs,
          });

          const adapter = providerRegistry.get(selection.selected.providerId);
          if (!adapter || !adapter.embed) {
            throw new GatewayError(
              503,
              'EMBEDDING_ADAPTER_UNAVAILABLE',
              'Selected provider does not expose an embedding adapter.',
              false,
            );
          }

          const embedRes = await adapter.embed({
            modelId: selection.selected.modelId,
            texts: payload.texts,
            outputDimensionality: payload.output_dimensionality,
            correlationId,
            timeoutMs: 20_000,
            maxRetries: 1,
          });

          await recordRequestAudit(env.DB, {
            correlationId,
            installId: auth.claims.sub,
            endpoint: url.pathname,
            providerId: embedRes.providerId,
            modelId: embedRes.modelId,
            policyMode: 'FREE_ONLY_MODE',
            selectionReason: selection.selectionReason,
            failoverType: selection.failoverType,
            statusCode: 200,
            inputTokens: estTokens,
            outputTokens: 0,
            d1WritesCount: quotaRes.d1WritesCount + 1,
            latencyMs: embedRes.latencyMs,
            errorCode: null,
            createdAt: startMs,
          });

          return jsonResponse(
            {
              correlation_id: correlationId,
              policy_mode: 'FREE_ONLY_MODE',
              provider_id: embedRes.providerId,
              model_id: embedRes.modelId,
              observed_dimensions: embedRes.observedDimensions,
              observed_l2_norms: embedRes.observedL2Norms,
              embeddings: embedRes.embeddings,
            },
            200,
            correlationId,
          );
        }

        throw new GatewayError(404, 'ROUTE_NOT_FOUND', 'Route not found.', false);
      } catch (err) {
        emitLog({
          ts: new Date(startMs).toISOString(),
          level: err instanceof GatewayError && err.statusCode < 500 ? 'warn' : 'error',
          correlation_id: correlationId,
          event: 'request_error',
          status_code: err instanceof GatewayError ? err.statusCode : 500,
          error_code: err instanceof GatewayError ? err.code : 'INTERNAL_GATEWAY_ERROR',
          latency_ms: (deps.nowMs ?? Date.now)() - startMs,
        });
        return UnifiedErrorHandler.toResponse(err, correlationId);
      }
    },
  };
}

const defaultHandler = createGatewayHandler();

export default {
  fetch(request: Request, env: Env): Promise<Response> {
    return defaultHandler.fetch(request, env);
  },
};
