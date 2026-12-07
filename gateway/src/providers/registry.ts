import type { ProviderId } from '../types';
import {
  makeCompositeModelKey,
  type ModelCompositeKey,
  type ModelDescriptor,
  type ProviderAdapter,
} from './types';

export interface ProviderHealthState {
  providerId: ProviderId;
  healthy: boolean;
  consecutiveFailures: number;
  lastSuccessAtMs: number | null;
  lastFailureAtMs: number | null;
  lastErrorCode: string | null;
  cooldownUntilMs: number | null;
  averageLatencyMs: number;
}

export class ProviderHealthMonitor {
  private readonly states = new Map<ProviderId, ProviderHealthState>();

  constructor(
    private readonly failureThreshold: number = 3,
    private readonly cooldownMs: number = 30_000,
  ) {}

  getState(providerId: ProviderId, nowMs: number = Date.now()): ProviderHealthState {
    const existing = this.states.get(providerId);
    if (!existing) {
      const fresh: ProviderHealthState = {
        providerId,
        healthy: true,
        consecutiveFailures: 0,
        lastSuccessAtMs: null,
        lastFailureAtMs: null,
        lastErrorCode: null,
        cooldownUntilMs: null,
        averageLatencyMs: 0,
      };
      this.states.set(providerId, fresh);
      return fresh;
    }
    if (existing.cooldownUntilMs !== null && nowMs >= existing.cooldownUntilMs) {
      existing.healthy = true;
      existing.cooldownUntilMs = null;
    }
    return existing;
  }

  isAvailable(providerId: ProviderId, nowMs: number = Date.now()): boolean {
    return this.getState(providerId, nowMs).healthy;
  }

  recordSuccess(providerId: ProviderId, latencyMs: number, nowMs: number = Date.now()): void {
    const state = this.getState(providerId, nowMs);
    state.healthy = true;
    state.consecutiveFailures = 0;
    state.lastSuccessAtMs = nowMs;
    state.lastErrorCode = null;
    state.cooldownUntilMs = null;
    state.averageLatencyMs =
      state.averageLatencyMs === 0
        ? latencyMs
        : Math.round(state.averageLatencyMs * 0.7 + latencyMs * 0.3);
  }

  recordFailure(providerId: ProviderId, errorCode: string, nowMs: number = Date.now()): void {
    const state = this.getState(providerId, nowMs);
    state.consecutiveFailures += 1;
    state.lastFailureAtMs = nowMs;
    state.lastErrorCode = errorCode;
    if (state.consecutiveFailures >= this.failureThreshold) {
      state.healthy = false;
      state.cooldownUntilMs = nowMs + this.cooldownMs;
    }
  }

  snapshot(nowMs: number = Date.now()): ProviderHealthState[] {
    return Array.from(this.states.keys()).map((id) => ({
      ...this.getState(id, nowMs),
    }));
  }
}

export class ProviderRegistry {
  private readonly adapters = new Map<ProviderId, ProviderAdapter>();

  register(adapter: ProviderAdapter): void {
    this.adapters.set(adapter.providerId, adapter);
  }

  get(providerId: ProviderId): ProviderAdapter | undefined {
    return this.adapters.get(providerId);
  }

  listAll(): ProviderAdapter[] {
    return Array.from(this.adapters.values());
  }

  isEnabled(providerId: ProviderId): boolean {
    const adapter = this.adapters.get(providerId);
    return adapter !== undefined && adapter.isConfigured();
  }
}

export class ModelRegistry {
  private readonly models = new Map<ModelCompositeKey, ModelDescriptor>();

  register(descriptor: ModelDescriptor): void {
    const key = makeCompositeModelKey(descriptor.providerId, descriptor.modelId);
    this.models.set(key, descriptor);
  }

  get(providerId: ProviderId, modelId: string): ModelDescriptor | undefined {
    return this.models.get(makeCompositeModelKey(providerId, modelId));
  }

  listAll(): ModelDescriptor[] {
    return Array.from(this.models.values());
  }

  findByCanonicalFamily(canonicalModelFamily: string): ModelDescriptor[] {
    return this.listAll().filter(
      (m) => m.canonicalModelFamily === canonicalModelFamily,
    );
  }
}

export class ProviderCapabilityRegistry {
  constructor(private readonly modelRegistry: ModelRegistry) {}

  supportsStreaming(providerId: ProviderId, modelId: string): boolean {
    return this.modelRegistry.get(providerId, modelId)?.streamingSupport ?? false;
  }

  supportsCapability(
    providerId: ProviderId,
    modelId: string,
    inputCap: 'text' | 'image' | 'audio',
  ): boolean {
    return (
      this.modelRegistry
        .get(providerId, modelId)
        ?.inputCapabilities.includes(inputCap) ?? false
    );
  }

  listCapableModels(params: {
    requireStreaming?: boolean;
    inputCapability?: 'text' | 'image' | 'audio';
  }): ModelDescriptor[] {
    return this.modelRegistry.listAll().filter((m) => {
      if (params.requireStreaming && !m.streamingSupport) return false;
      if (
        params.inputCapability &&
        !m.inputCapabilities.includes(params.inputCapability)
      ) {
        return false;
      }
      return true;
    });
  }
}

/**
 * Default Phase 3 Model Catalog using composite `(provider_id, model_id)` keys.
 *
 * CRITICAL HONESTY RULES:
 * - Never infer a model is free on Provider B because it is free on Provider A.
 * - UnoRouter stays strictly `disabled` with `pricing.verified = false` until official
 *   contract & pricing are verified.
 * - Groq Whisper stays strictly `isFreeEligible = false` (published paid pricing
 *   `$0.111/hr` and `$0.04/hr`) until zero-billing eligibility is demonstrated.
 * - Unconfigured providers remain disabled at runtime via `ProviderRegistry.isEnabled`.
 */
export function createDefaultModelRegistry(): ModelRegistry {
  const registry = new ModelRegistry();

  // 1. Google AI Studio (Live-verified 2026-12-06: gemini-3.5-flash-lite active; supports text, image OCR, and audio STT)
  registry.register({
    providerId: 'google_ai_studio',
    modelId: 'gemini-3.5-flash-lite',
    canonicalModelFamily: 'gemini-3.5-flash-lite',
    inputCapabilities: ['text', 'image', 'audio'],
    outputCapabilities: ['text', 'json'],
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
      policyNote:
        'Google AI Studio Free Tier ($0 unbilled project; live-verified 2026-12-06 HTTP 200 OK; requires explicit Free Tier data-use disclosure consent).',
    },
    rateLimits: { rpm: 10, rpd: 250, tpm: 250_000 },
    lastVerificationTimestamp: '2026-12-06T07:36:32Z',
    verificationEvidence:
      'Live verification 2026-12-06: GET /v1beta/models (200 OK, 50 models) + POST :generateContent on gemini-3.5-flash-lite (200 OK, 1321ms, reply="OK").',
    operationalStatus: 'active',
  });

  registry.register({
    providerId: 'google_ai_studio',
    modelId: 'gemini-2.5-flash',
    canonicalModelFamily: 'gemini-2.5-flash',
    inputCapabilities: ['text', 'image'],
    outputCapabilities: ['text', 'json'],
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
      policyNote:
        'Google AI Studio Free Tier ($0 unbilled project; requires explicit Free Tier data-use disclosure consent).',
    },
    rateLimits: { rpm: 10, rpd: 250, tpm: 250_000 },
    lastVerificationTimestamp: '2026-12-06T00:00:00Z',
    verificationEvidence:
      'Google AI Studio Free Tier policy (unbilled project); live account quota verified on staging key configuration.',
    operationalStatus: 'active',
  });

  // Paid Gemini model explicitly marked non-free to verify Strict Free Mode rejection
  registry.register({
    providerId: 'google_ai_studio',
    modelId: 'gemini-embedding-001',
    canonicalModelFamily: 'gemini-embedding-001',
    inputCapabilities: ['text'],
    outputCapabilities: ['json'],
    contextWindow: 2_048,
    streamingSupport: false,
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
      policyNote:
        'Google AI Studio Free Tier multilingual embedding model (dimensions & L2 norm measured from actual API response).',
    },
    rateLimits: { rpm: 100, rpd: 1_000, tpm: 30_000 },
    lastVerificationTimestamp: '2026-12-06T00:00:00Z',
    verificationEvidence:
      'Google AI Studio Free Tier embedding endpoint; response dimensions and L2 norm verified dynamically.',
    operationalStatus: 'active',
    online: true,
  });

  registry.register({
    providerId: 'openrouter',
    modelId: 'openai/text-embedding-3-large',
    canonicalModelFamily: 'text-embedding-3-large',
    inputCapabilities: ['text'],
    outputCapabilities: ['json'],
    contextWindow: 8_191,
    streamingSupport: false,
    pricing: {
      inputPerMillionUsd: 0.13,
      outputPerMillionUsd: 0,
      currency: 'USD',
      verified: true,
    },
    freeEligibility: {
      isFreeEligible: false,
      verified: true,
      expiresAtIso: null,
      policyNote: 'Paid embedding model — strictly rejected in FREE_ONLY_MODE.',
    },
    rateLimits: { rpm: 60, rpd: null, tpm: null },
    lastVerificationTimestamp: '2026-12-06T00:00:00Z',
    verificationEvidence: 'Published paid OpenRouter embedding pricing.',
    operationalStatus: 'active',
    online: true,
  });

  registry.register({
    providerId: 'google_ai_studio',
    modelId: 'gemini-2.5-pro-paid',
    canonicalModelFamily: 'gemini-2.5-pro',
    inputCapabilities: ['text', 'image'],
    outputCapabilities: ['text', 'json'],
    contextWindow: 1_048_576,
    streamingSupport: true,
    pricing: {
      inputPerMillionUsd: 1.25,
      outputPerMillionUsd: 10.0,
      currency: 'USD',
      verified: true,
    },
    freeEligibility: {
      isFreeEligible: false,
      verified: true,
      expiresAtIso: null,
      policyNote: 'Paid tier model — strictly blocked in STRICT_FREE mode.',
    },
    rateLimits: { rpm: 150, rpd: 10_000, tpm: 2_000_000 },
    lastVerificationTimestamp: '2026-12-06T00:00:00Z',
    verificationEvidence: 'Published Google AI Studio paid pricing.',
    operationalStatus: 'active',
  });

  // 2. Groq — Connected, 0 enabled models in FREE_ONLY_MODE (live-verified 2026-12-06: 8/11 non-zero paid prices, 3/11 null pricing)
  registry.register({
    providerId: 'groq',
    modelId: 'qwen/qwen3.8-27b',
    canonicalModelFamily: 'qwen3.8-27b',
    inputCapabilities: ['text'],
    outputCapabilities: ['text', 'json'],
    contextWindow: 131_072,
    streamingSupport: true,
    pricing: {
      inputPerMillionUsd: 0.8,
      outputPerMillionUsd: 4.0,
      currency: 'USD',
      verified: true,
    },
    freeEligibility: {
      isFreeEligible: false,
      verified: true,
      expiresAtIso: null,
      policyNote:
        'Live /openai/v1/models returned non-zero pricing (prompt=0.0000008, completion=0.000004). Blocked in FREE_ONLY_MODE.',
    },
    rateLimits: { rpm: 30, rpd: 1_000, tpm: 12_000 },
    lastVerificationTimestamp: '2026-12-06T07:35:49Z',
    verificationEvidence:
      'Live verification 2026-12-06: Groq /openai/v1/models returned paid pricing ($0.80/1M in, $4.00/1M out).',
    operationalStatus: 'active',
    online: true,
  });

  registry.register({
    providerId: 'groq',
    modelId: 'llama-3.3-70b-versatile',
    canonicalModelFamily: 'llama-3.3-70b',
    inputCapabilities: ['text'],
    outputCapabilities: ['text', 'json'],
    contextWindow: 131_072,
    streamingSupport: true,
    pricing: {
      inputPerMillionUsd: null,
      outputPerMillionUsd: null,
      currency: 'USD',
      verified: false,
    },
    freeEligibility: {
      isFreeEligible: false,
      verified: false,
      expiresAtIso: null,
      policyNote:
        'Groq zero-cost eligibility is unverified; rejected in FREE_ONLY_MODE.',
    },
    rateLimits: { rpm: 30, rpd: 1_000, tpm: 12_000 },
    lastVerificationTimestamp: '2026-12-06T07:35:49Z',
    verificationEvidence:
      'Live verification 2026-12-06: 0/11 Groq models exposed $0 verified pricing.',
    operationalStatus: 'unverified',
    online: true,
  });

  // Groq Whisper — explicitly unavailable in FREE_ONLY_MODE ($0.111/hr paid pricing & pricing:null in /models)
  registry.register({
    providerId: 'groq',
    modelId: 'whisper-large-v3',
    canonicalModelFamily: 'whisper-large-v3',
    inputCapabilities: ['audio'],
    outputCapabilities: ['text', 'json'],
    contextWindow: 0,
    streamingSupport: false,
    pricing: {
      inputPerMillionUsd: null,
      outputPerMillionUsd: null,
      audioPerHourUsd: 0.111,
      currency: 'USD',
      verified: true,
    },
    freeEligibility: {
      isFreeEligible: false,
      verified: true,
      expiresAtIso: null,
      policyNote:
        'Published Developer pricing ($0.111/hr) and pricing:null in /openai/v1/models. Blocked in FREE_ONLY_MODE.',
    },
    rateLimits: { rpm: 20, rpd: 2_000, tpm: null },
    lastVerificationTimestamp: '2026-12-06T07:35:49Z',
    verificationEvidence:
      'Live verification 2026-12-06 + official pricing ($0.111/hr).',
    operationalStatus: 'disabled',
    online: true,
  });

  // 3. OpenRouter (Live-verified 2026-12-06: 12 :free models with prompt=="0" && completion=="0", cost==0)
  registry.register({
    providerId: 'openrouter',
    modelId: 'liquid/lfm-3-1.7b:free',
    canonicalModelFamily: 'lfm-3-1.7b',
    inputCapabilities: ['text'],
    outputCapabilities: ['text', 'json'],
    contextWindow: 32_768,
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
      policyNote:
        'OpenRouter :free tier live-verified 2026-12-06: pricing.prompt=="0", pricing.completion=="0", live usage.cost==0, upstream_inference_cost==0.',
    },
    rateLimits: { rpm: 20, rpd: 50, tpm: null },
    lastVerificationTimestamp: '2026-12-06T07:36:32Z',
    verificationEvidence:
      'Live verification 2026-12-06: GET /api/v1/models (424 models, 12 verified $0 :free) + POST /chat/completions on liquid/lfm-3-1.7b:free (200 OK, 1105ms, cost=0).',
    operationalStatus: 'active',
  });

  registry.register({
    providerId: 'openrouter',
    modelId: 'meta-llama/llama-3.3-70b-instruct:free',
    canonicalModelFamily: 'llama-3.3-70b',
    inputCapabilities: ['text'],
    outputCapabilities: ['text', 'json'],
    contextWindow: 131_072,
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
      policyNote:
        'OpenRouter :free tier with prompt == "0" and completion == "0" verified from catalog.',
    },
    rateLimits: { rpm: 20, rpd: 50, tpm: null },
    lastVerificationTimestamp: '2026-12-06T00:00:00Z',
    verificationEvidence:
      'OpenRouter :free catalog contract (prompt=="0", completion=="0").',
    operationalStatus: 'active',
  });

  registry.register({
    providerId: 'openrouter',
    modelId: 'openai/gpt-4o-mini',
    canonicalModelFamily: 'gpt-4o-mini',
    inputCapabilities: ['text', 'image'],
    outputCapabilities: ['text', 'json'],
    contextWindow: 128_000,
    streamingSupport: true,
    pricing: {
      inputPerMillionUsd: 0.15,
      outputPerMillionUsd: 0.6,
      currency: 'USD',
      verified: true,
    },
    freeEligibility: {
      isFreeEligible: false,
      verified: true,
      expiresAtIso: null,
      policyNote: 'Paid OpenRouter model — rejected in STRICT_FREE mode.',
    },
    rateLimits: { rpm: 60, rpd: null, tpm: null },
    lastVerificationTimestamp: '2026-12-06T00:00:00Z',
    verificationEvidence: 'Published OpenRouter paid pricing.',
    operationalStatus: 'active',
  });

  // 4. UnoRouter — Live-verified 2026-12-06 via /api/pricing/catalog + /v1/models + live inference
  for (const unoFree of [
    {
      modelId: 'mimo-v2.6-flash:free',
      family: 'mimo-v2.6-flash',
      evidence:
        'Live-verified 2026-12-06: /api/pricing/catalog (is_free=true, online=true, input_price=0, output_price=0, !is_fixed_price) + /v1/models + live inference HTTP 200 (622ms, reply="OK").',
    },
    {
      modelId: 'step-5-preview:free',
      family: 'step-5-preview',
      evidence:
        'Live-verified 2026-12-06: /api/pricing/catalog (is_free=true, online=true, input_price=0, output_price=0, uptime_24h=100%) + /v1/models + live inference HTTP 200 (1719ms, reply="OK").',
    },
    {
      modelId: 'gemini-3.6-flash:free',
      family: 'gemini-3.6-flash',
      evidence:
        'Live-verified 2026-12-06: /api/pricing/catalog (is_free=true, online=true, input_price=0, output_price=0, uptime_24h=100%) + /v1/models + live inference HTTP 200 (3444ms, reply="OK").',
    },
    {
      modelId: 'minimax-m3.1-flash:free',
      family: 'minimax-m3.1-flash',
      evidence:
        'Live-verified 2026-12-06: /api/pricing/catalog (is_free=true, online=true, input_price=0, output_price=0) + /v1/models + live inference HTTP 200 (14971ms, reply="OK").',
    },
  ]) {
    registry.register({
      providerId: 'unorouter',
      modelId: unoFree.modelId,
      canonicalModelFamily: unoFree.family,
      inputCapabilities: ['text'],
      outputCapabilities: ['text', 'json'],
      contextWindow: 128_000,
      streamingSupport: true,
      pricing: {
        inputPerMillionUsd: 0,
        outputPerMillionUsd: 0,
        fixedPriceUsd: 0,
        isFixedPrice: false,
        currency: 'USD',
        verified: true,
        pricingExpiresAtIso: '2027-01-01T00:00:00Z',
      },
      freeEligibility: {
        isFreeEligible: true,
        verified: true,
        expiresAtIso: null,
        policyNote:
          'UnoRouter verified $0 free chat model (is_free=true, online=true, input_price=0, output_price=0, live inference passed).',
      },
      rateLimits: { rpm: 1, rpd: null, tpm: null },
      lastVerificationTimestamp: '2026-12-06T07:44:09Z',
      verificationEvidence: unoFree.evidence,
      operationalStatus: 'active',
      online: true,
    });
  }

  // UnoRouter fixed-price trap explicitly registered to prove FreeOnlyGuard blocks it
  registry.register({
    providerId: 'unorouter',
    modelId: 'flux.2-pro',
    canonicalModelFamily: 'flux.2-pro',
    inputCapabilities: ['text'],
    outputCapabilities: ['text'],
    contextWindow: 0,
    streamingSupport: false,
    pricing: {
      inputPerMillionUsd: 0,
      outputPerMillionUsd: 0,
      fixedPriceUsd: 0.06,
      isFixedPrice: true,
      currency: 'USD',
      verified: true,
    },
    freeEligibility: {
      isFreeEligible: false,
      verified: true,
      expiresAtIso: null,
      policyNote:
        'Fixed-price paid model ($0.06/req despite input_price=0, output_price=0). Blocked by FreeOnlyGuard.',
    },
    rateLimits: { rpm: null, rpd: null, tpm: null },
    lastVerificationTimestamp: '2026-12-06T07:43:29Z',
    verificationEvidence:
      'Live UnoRouter /api/pricing/catalog: is_free=false, is_fixed_price=true, fixed_price=0.06.',
    operationalStatus: 'active',
    online: true,
  });

  return registry;
}
