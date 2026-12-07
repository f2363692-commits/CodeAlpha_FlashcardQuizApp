import { GatewayError } from '../../errors/unified_error_handler';
import { OpenAiCompatibleAdapter } from './groq_adapter';

export interface UnoRouterCatalogEntry {
  model_name: string;
  vendor?: string;
  is_free?: boolean;
  online?: boolean;
  input_price?: number | null;
  output_price?: number | null;
  fixed_price?: number | null;
  is_fixed_price?: boolean;
  chat?: boolean;
  uptime_24h?: number;
  success_rate?: number;
  avg_latency_ms?: number;
}

/**
 * UnoRouterAdapter — Official UnoRouter API integration.
 *
 * Official endpoints verified live on 2026-12-06:
 * - Pricing Catalog: `GET https://api.unorouter.com/api/pricing/catalog`
 * - Model List:      `GET https://api.unorouter.com/v1/models`
 * - Chat Inference:  `POST https://api.unorouter.com/v1/chat/completions`
 *
 * Strict Free-Only Filter:
 * A model is eligible ONLY when ALL of the following hold simultaneously:
 * `is_free === true && online === true && input_price === 0 && output_price === 0 &&
 *  is_fixed_price !== true && (fixed_price == null || fixed_price === 0) && chat === true`
 * AND the model exists in `/v1/models` AND passes live inference verification.
 */
export class UnoRouterAdapter extends OpenAiCompatibleAdapter {
  private readonly originUrl: string;
  private readonly rawApiKey: string | undefined;

  constructor(
    apiKey: string | undefined,
    baseUrl: string = 'https://api.unorouter.com/v1',
  ) {
    super('unorouter', 'UnoRouter', apiKey, baseUrl);
    this.rawApiKey = apiKey;
    this.originUrl = baseUrl.replace(/\/v1\/?$/, '');
  }

  async fetchPricingCatalog(): Promise<UnoRouterCatalogEntry[]> {
    if (!this.isConfigured()) {
      throw new GatewayError(
        503,
        'PROVIDER_NOT_CONFIGURED',
        'UnoRouter credentials are not configured.',
        false,
        this.providerId,
      );
    }
    const res = await fetch(`${this.originUrl}/api/pricing/catalog`, {
      headers: { authorization: `Bearer ${this.rawApiKey!}` },
    });
    if (!res.ok) {
      throw new GatewayError(
        502,
        'UNOROUTER_CATALOG_ERROR',
        `UnoRouter /api/pricing/catalog returned HTTP ${res.status}.`,
        res.status >= 500,
        this.providerId,
      );
    }
    const json = (await res.json()) as
      | UnoRouterCatalogEntry[]
      | { data?: UnoRouterCatalogEntry[]; models?: UnoRouterCatalogEntry[] };
    return Array.isArray(json) ? json : (json.data ?? json.models ?? []);
  }

  async fetchModelIds(): Promise<Set<string>> {
    if (!this.isConfigured()) {
      throw new GatewayError(
        503,
        'PROVIDER_NOT_CONFIGURED',
        'UnoRouter credentials are not configured.',
        false,
        this.providerId,
      );
    }
    const res = await fetch(`${this.originUrl}/v1/models`, {
      headers: { authorization: `Bearer ${this.rawApiKey!}` },
    });
    if (!res.ok) {
      throw new GatewayError(
        502,
        'UNOROUTER_MODELS_ERROR',
        `UnoRouter /v1/models returned HTTP ${res.status}.`,
        res.status >= 500,
        this.providerId,
      );
    }
    const json = (await res.json()) as { data?: Array<{ id?: string }> };
    return new Set((json.data ?? []).map((m) => m.id ?? '').filter(Boolean));
  }

  /**
   * Cross-verifies `/api/pricing/catalog` against `/v1/models` and returns ONLY
   * strict zero-cost online chat models (rejecting fixed-price traps, offline
   * models, and `:free` name-only entries).
   */
  async fetchVerifiedFreeChatModels(): Promise<UnoRouterCatalogEntry[]> {
    const [catalog, modelIds] = await Promise.all([
      this.fetchPricingCatalog(),
      this.fetchModelIds(),
    ]);
    return catalog.filter(
      (entry) =>
        entry.is_free === true &&
        entry.online === true &&
        entry.input_price === 0 &&
        entry.output_price === 0 &&
        entry.is_fixed_price !== true &&
        (entry.fixed_price === undefined ||
          entry.fixed_price === null ||
          entry.fixed_price === 0) &&
        entry.chat === true &&
        modelIds.has(entry.model_name),
    );
  }
}
