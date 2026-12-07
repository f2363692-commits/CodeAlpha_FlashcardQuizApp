import { UnifiedErrorHandler } from '../errors/unified_error_handler';
import type { Env, ProviderId } from '../types';
import { GoogleAiStudioAdapter } from './adapters/google_ai_studio_adapter';
import { OpenRouterAdapter } from './adapters/openrouter_adapter';
import { UnoRouterAdapter } from './adapters/unorouter_adapter';
import { FreeOnlyGuard } from './free_only_guard';
import type { ModelRegistry } from './registry';

export interface ProviderLiveCheckReport {
  providerId: ProviderId;
  configured: boolean;
  authenticationStatus: 'not_configured' | 'authenticated' | 'failed' | 'disabled_by_policy';
  verifiedModels: string[];
  freePricingEvidence: string;
  strictFreeStatus: 'eligible_models_available' | 'disabled_unverified_pricing' | 'disabled_by_policy' | 'not_configured';
  testRequestStatus: 'passed' | 'skipped_not_configured' | 'skipped_unverified_free_mode' | 'skipped_disabled' | 'failed';
  testModelId: string | null;
  testLatencyMs: number | null;
  errorCode: string | null;
}

/**
 * Runs an independent, zero-secret-leakage live verification across all four providers.
 *
 * STRICT RULES:
 * - Having an API key NEVER proves a model is free.
 * - Groq models are NOT called for completions in STRICT_FREE until zero-billing
 *   eligibility is formally proven on an unbilled account (catalog auth check only).
 * - UnoRouter remains permanently disabled until official API contract & pricing are verified.
 * - Never logs or returns any API key or Authorization header.
 */
export async function verifyAllProvidersLive(
  env: Env,
  modelRegistry: ModelRegistry,
  correlationId: string,
): Promise<ProviderLiveCheckReport[]> {
  const reports: ProviderLiveCheckReport[] = [];
  const freeModeGuard = new FreeOnlyGuard();

  // 1. Google AI Studio
  if (!env.GOOGLE_AI_STUDIO_API_KEY?.trim()) {
    reports.push({
      providerId: 'google_ai_studio',
      configured: false,
      authenticationStatus: 'not_configured',
      verifiedModels: [],
      freePricingEvidence:
        'Awaiting GOOGLE_AI_STUDIO_API_KEY secret in Cloudflare Workers (unbilled Free Tier project).',
      strictFreeStatus: 'not_configured',
      testRequestStatus: 'skipped_not_configured',
      testModelId: null,
      testLatencyMs: null,
      errorCode: 'SECRET_NOT_CONFIGURED',
    });
  } else {
    const baseUrl =
      env.GOOGLE_AI_STUDIO_BASE_URL ||
      'https://generativelanguage.googleapis.com/v1beta';
    try {
      const modelsRes = await fetch(`${baseUrl}/models`, {
        headers: { 'x-goog-api-key': env.GOOGLE_AI_STUDIO_API_KEY },
      });
      if (!modelsRes.ok) {
        reports.push({
          providerId: 'google_ai_studio',
          configured: true,
          authenticationStatus: 'failed',
          verifiedModels: [],
          freePricingEvidence: 'Catalog authentication failed.',
          strictFreeStatus: 'disabled_unverified_pricing',
          testRequestStatus: 'failed',
          testModelId: null,
          testLatencyMs: null,
          errorCode: `HTTP_${modelsRes.status}`,
        });
      } else {
        const modelsJson = (await modelsRes.json()) as {
          models?: Array<{ name?: string }>;
        };
        const availableIds = (modelsJson.models ?? [])
          .map((m) => (m.name ?? '').replace(/^models\//, ''))
          .filter(Boolean);

        const preferredIds = [
          'gemini-flash-lite-latest',
          'gemini-3.5-flash-lite',
          'gemini-2.5-flash',
        ];
        const matchedModelId =
          preferredIds.find((id) => availableIds.includes(id)) ??
          'gemini-flash-lite-latest';
        const targetModel = modelRegistry.get(
          'google_ai_studio',
          matchedModelId,
        );
        const guardEval = targetModel
          ? freeModeGuard.evaluate(targetModel)
          : { allowed: false, reasonCode: 'MODEL_NOT_REGISTERED' };

        const probeModelId = targetModel?.modelId ?? matchedModelId;
        if (guardEval.allowed && availableIds.includes(probeModelId)) {
          const adapter = new GoogleAiStudioAdapter(
            env.GOOGLE_AI_STUDIO_API_KEY,
            baseUrl,
          );
          const completion = await adapter.complete({
            modelId: probeModelId,
            messages: [{ role: 'user', content: 'Reply with OK only.' }],
            maxTokens: 16,
            temperature: 0,
            stream: false,
            correlationId,
            timeoutMs: 15_000,
            maxRetries: 0,
          });
          reports.push({
            providerId: 'google_ai_studio',
            configured: true,
            authenticationStatus: 'authenticated',
            verifiedModels: availableIds.filter(
              (id) =>
                id === 'gemini-flash-lite-latest' ||
                id === 'gemini-3.5-flash-lite',
            ),
            freePricingEvidence:
              `Authenticated against Google AI Studio; ${probeModelId} verified in catalog. Zero-billing depends on unbilled AI Studio project (explicit Free Tier data-use disclosure enforced).`,
            strictFreeStatus: 'eligible_models_available',
            testRequestStatus:
              completion.content.trim().length > 0 ? 'passed' : 'failed',
            testModelId: probeModelId,
            testLatencyMs: completion.latencyMs,
            errorCode: null,
          });
        } else {
          reports.push({
            providerId: 'google_ai_studio',
            configured: true,
            authenticationStatus: 'authenticated',
            verifiedModels: availableIds.slice(0, 10),
            freePricingEvidence:
              'Authenticated, but gemini-2.5-flash was not present or failed STRICT_FREE check.',
            strictFreeStatus: 'disabled_unverified_pricing',
            testRequestStatus: 'skipped_unverified_free_mode',
            testModelId: null,
            testLatencyMs: null,
            errorCode: guardEval.reasonCode,
          });
        }
      }
    } catch (err) {
      reports.push({
        providerId: 'google_ai_studio',
        configured: true,
        authenticationStatus: 'failed',
        verifiedModels: [],
        freePricingEvidence: UnifiedErrorHandler.redactSecrets(String(err)),
        strictFreeStatus: 'disabled_unverified_pricing',
        testRequestStatus: 'failed',
        testModelId: null,
        testLatencyMs: null,
        errorCode: 'LIVE_PROBE_EXCEPTION',
      });
    }
  }

  // 2. Groq — Catalog auth check ONLY; remains DISABLED in STRICT_FREE until zero-billing is proven!
  if (!env.GROQ_API_KEY?.trim()) {
    reports.push({
      providerId: 'groq',
      configured: false,
      authenticationStatus: 'not_configured',
      verifiedModels: [],
      freePricingEvidence:
        'Awaiting GROQ_API_KEY secret. Note: API key presence does NOT prove free pricing; Groq models stay disabled in STRICT_FREE until unbilled ($0) eligibility is proven.',
      strictFreeStatus: 'not_configured',
      testRequestStatus: 'skipped_not_configured',
      testModelId: null,
      testLatencyMs: null,
      errorCode: 'SECRET_NOT_CONFIGURED',
    });
  } else {
    const baseUrl = env.GROQ_BASE_URL || 'https://api.groq.com/openai/v1';
    try {
      const modelsRes = await fetch(`${baseUrl}/models`, {
        headers: { authorization: `Bearer ${env.GROQ_API_KEY}` },
      });
      if (!modelsRes.ok) {
        reports.push({
          providerId: 'groq',
          configured: true,
          authenticationStatus: 'failed',
          verifiedModels: [],
          freePricingEvidence: 'Groq /models authentication failed.',
          strictFreeStatus: 'disabled_unverified_pricing',
          testRequestStatus: 'failed',
          testModelId: null,
          testLatencyMs: null,
          errorCode: `HTTP_${modelsRes.status}`,
        });
      } else {
        const json = (await modelsRes.json()) as {
          data?: Array<{ id?: string }>;
        };
        const ids = (json.data ?? []).map((m) => m.id ?? '').filter(Boolean);
        reports.push({
          providerId: 'groq',
          configured: true,
          authenticationStatus: 'authenticated',
          verifiedModels: ids.slice(0, 15),
          freePricingEvidence:
            'Groq /models does not return pricing metadata; having an API key does NOT prove $0 eligibility. All Groq models (including whisper-large-v3) remain DISABLED in STRICT_FREE until unbilled account zero-billing is verified.',
          strictFreeStatus: 'disabled_unverified_pricing',
          testRequestStatus: 'skipped_unverified_free_mode',
          testModelId: null,
          testLatencyMs: null,
          errorCode: 'FREE_ELIGIBILITY_UNVERIFIED',
        });
      }
    } catch (err) {
      reports.push({
        providerId: 'groq',
        configured: true,
        authenticationStatus: 'failed',
        verifiedModels: [],
        freePricingEvidence: UnifiedErrorHandler.redactSecrets(String(err)),
        strictFreeStatus: 'disabled_unverified_pricing',
        testRequestStatus: 'failed',
        testModelId: null,
        testLatencyMs: null,
        errorCode: 'LIVE_PROBE_EXCEPTION',
      });
    }
  }

  // 3. OpenRouter — Verifies exact pricing.prompt == "0" && pricing.completion == "0" from live /models
  if (!env.OPENROUTER_API_KEY?.trim()) {
    reports.push({
      providerId: 'openrouter',
      configured: false,
      authenticationStatus: 'not_configured',
      verifiedModels: [],
      freePricingEvidence:
        'Awaiting OPENROUTER_API_KEY secret in Cloudflare Workers.',
      strictFreeStatus: 'not_configured',
      testRequestStatus: 'skipped_not_configured',
      testModelId: null,
      testLatencyMs: null,
      errorCode: 'SECRET_NOT_CONFIGURED',
    });
  } else {
    const baseUrl = env.OPENROUTER_BASE_URL || 'https://openrouter.ai/api/v1';
    try {
      const modelsRes = await fetch(`${baseUrl}/models`, {
        headers: { authorization: `Bearer ${env.OPENROUTER_API_KEY}` },
      });
      if (!modelsRes.ok) {
        reports.push({
          providerId: 'openrouter',
          configured: true,
          authenticationStatus: 'failed',
          verifiedModels: [],
          freePricingEvidence: 'OpenRouter /models authentication failed.',
          strictFreeStatus: 'disabled_unverified_pricing',
          testRequestStatus: 'failed',
          testModelId: null,
          testLatencyMs: null,
          errorCode: `HTTP_${modelsRes.status}`,
        });
      } else {
        const json = (await modelsRes.json()) as {
          data?: Array<{
            id?: string;
            pricing?: { prompt?: string; completion?: string };
          }>;
        };
        const verifiedZeroPricedFree = (json.data ?? [])
          .filter(
            (m) =>
              typeof m.id === 'string' &&
              m.id.endsWith(':free') &&
              m.pricing?.prompt === '0' &&
              m.pricing?.completion === '0',
          )
          .map((m) => m.id!);

        if (verifiedZeroPricedFree.length > 0) {
          const chosen = verifiedZeroPricedFree.includes(
            'meta-llama/llama-3.3-70b-instruct:free',
          )
            ? 'meta-llama/llama-3.3-70b-instruct:free'
            : verifiedZeroPricedFree[0]!;
          const adapter = new OpenRouterAdapter(env.OPENROUTER_API_KEY, baseUrl);
          const completion = await adapter.complete({
            modelId: chosen,
            messages: [{ role: 'user', content: 'Reply with OK only.' }],
            maxTokens: 8,
            temperature: 0,
            stream: false,
            correlationId,
            timeoutMs: 20_000,
            maxRetries: 0,
          });
          reports.push({
            providerId: 'openrouter',
            configured: true,
            authenticationStatus: 'authenticated',
            verifiedModels: verifiedZeroPricedFree.slice(0, 15),
            freePricingEvidence: `Live /api/v1/models returned ${verifiedZeroPricedFree.length} :free models with pricing.prompt == "0" and pricing.completion == "0".`,
            strictFreeStatus: 'eligible_models_available',
            testRequestStatus:
              completion.content.trim().length > 0 ? 'passed' : 'failed',
            testModelId: chosen,
            testLatencyMs: completion.latencyMs,
            errorCode: null,
          });
        } else {
          reports.push({
            providerId: 'openrouter',
            configured: true,
            authenticationStatus: 'authenticated',
            verifiedModels: [],
            freePricingEvidence:
              'Authenticated, but 0 models satisfied :free with pricing.prompt == "0" && pricing.completion == "0".',
            strictFreeStatus: 'disabled_unverified_pricing',
            testRequestStatus: 'skipped_unverified_free_mode',
            testModelId: null,
            testLatencyMs: null,
            errorCode: 'NO_VERIFIED_FREE_MODEL_AVAILABLE',
          });
        }
      }
    } catch (err) {
      reports.push({
        providerId: 'openrouter',
        configured: true,
        authenticationStatus: 'failed',
        verifiedModels: [],
        freePricingEvidence: UnifiedErrorHandler.redactSecrets(String(err)),
        strictFreeStatus: 'disabled_unverified_pricing',
        testRequestStatus: 'failed',
        testModelId: null,
        testLatencyMs: null,
        errorCode: 'LIVE_PROBE_EXCEPTION',
      });
    }
  }

  // 4. UnoRouter — Official /api/pricing/catalog + /v1/models cross-verification + live inference
  if (!env.UNOROUTER_API_KEY?.trim()) {
    reports.push({
      providerId: 'unorouter',
      configured: false,
      authenticationStatus: 'not_configured',
      verifiedModels: [],
      freePricingEvidence: 'Awaiting UNOROUTER_API_KEY secret in Cloudflare Workers.',
      strictFreeStatus: 'not_configured',
      testRequestStatus: 'skipped_not_configured',
      testModelId: null,
      testLatencyMs: null,
      errorCode: 'SECRET_NOT_CONFIGURED',
    });
  } else {
    const unoAdapter = new UnoRouterAdapter(
      env.UNOROUTER_API_KEY,
      env.UNOROUTER_BASE_URL || 'https://api.unorouter.com/v1',
    );
    try {
      const freeChat = await unoAdapter.fetchVerifiedFreeChatModels();
      if (freeChat.length > 0) {
        const chosen = freeChat[0]!.model_name;
        const completion = await unoAdapter.complete({
          modelId: chosen,
          messages: [{ role: 'user', content: 'Reply with OK only.' }],
          maxTokens: 32,
          temperature: 0,
          stream: false,
          correlationId,
          timeoutMs: 20_000,
          maxRetries: 0,
        });
        reports.push({
          providerId: 'unorouter',
          configured: true,
          authenticationStatus: 'authenticated',
          verifiedModels: freeChat.slice(0, 15).map((m) => m.model_name),
          freePricingEvidence: `Verified ${freeChat.length} online chat models with is_free=true, input_price=0, output_price=0, !is_fixed_price across /api/pricing/catalog & /v1/models.`,
          strictFreeStatus: 'eligible_models_available',
          testRequestStatus:
            completion.content.trim().length > 0 ? 'passed' : 'failed',
          testModelId: chosen,
          testLatencyMs: completion.latencyMs,
          errorCode: null,
        });
      } else {
        reports.push({
          providerId: 'unorouter',
          configured: true,
          authenticationStatus: 'authenticated',
          verifiedModels: [],
          freePricingEvidence:
            'Authenticated, but 0 models satisfied strict zero-cost online chat criteria.',
          strictFreeStatus: 'disabled_unverified_pricing',
          testRequestStatus: 'skipped_unverified_free_mode',
          testModelId: null,
          testLatencyMs: null,
          errorCode: 'NO_VERIFIED_FREE_MODEL_AVAILABLE',
        });
      }
    } catch (err) {
      reports.push({
        providerId: 'unorouter',
        configured: true,
        authenticationStatus: 'failed',
        verifiedModels: [],
        freePricingEvidence: UnifiedErrorHandler.redactSecrets(String(err)),
        strictFreeStatus: 'disabled_unverified_pricing',
        testRequestStatus: 'failed',
        testModelId: null,
        testLatencyMs: null,
        errorCode: 'LIVE_PROBE_EXCEPTION',
      });
    }
  }

  return reports;
}
