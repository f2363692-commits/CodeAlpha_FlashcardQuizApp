import { GatewayError } from '../../errors/unified_error_handler';
import type { ProviderId } from '../../types';
import type {
  ProviderAdapter,
  UnifiedProviderRequest,
  UnifiedProviderResponse,
  UnifiedProviderStreamResult,
} from '../types';
import { fetchWithTimeoutAndRetry } from './google_ai_studio_adapter';

export class OpenAiCompatibleAdapter implements ProviderAdapter {
  constructor(
    public readonly providerId: ProviderId,
    public readonly displayName: string,
    private readonly apiKey: string | undefined,
    private readonly baseUrl: string,
    private readonly extraHeaders: Record<string, string> = {},
  ) {}

  isConfigured(): boolean {
    return typeof this.apiKey === 'string' && this.apiKey.trim().length > 0;
  }

  private buildHeaders(): Record<string, string> {
    return {
      'content-type': 'application/json',
      authorization: `Bearer ${this.apiKey!}`,
      ...this.extraHeaders,
    };
  }

  async complete(request: UnifiedProviderRequest): Promise<UnifiedProviderResponse> {
    if (!this.isConfigured()) {
      throw new GatewayError(
        503,
        'PROVIDER_NOT_CONFIGURED',
        `${this.displayName} credentials are not configured.`,
        false,
        this.providerId,
      );
    }

    const startMs = Date.now();
    const res = await fetchWithTimeoutAndRetry(
      `${this.baseUrl}/chat/completions`,
      {
        method: 'POST',
        headers: this.buildHeaders(),
        body: JSON.stringify({
          model: request.modelId,
          messages: request.messages,
          stream: false,
          ...(request.temperature !== undefined
            ? { temperature: request.temperature }
            : {}),
          ...(request.maxTokens !== undefined
            ? { max_tokens: request.maxTokens }
            : {}),
        }),
      },
      request.timeoutMs,
      request.maxRetries,
      this.providerId,
    );

    const json = (await res.json()) as {
      choices?: Array<{
        message?: { content?: string };
        finish_reason?: string;
      }>;
      usage?: {
        prompt_tokens?: number;
        completion_tokens?: number;
        total_tokens?: number;
      };
    };

    const content = json.choices?.[0]?.message?.content ?? '';
    const inputTokens = json.usage?.prompt_tokens ?? 0;
    const outputTokens = json.usage?.completion_tokens ?? 0;
    const totalTokens = json.usage?.total_tokens ?? inputTokens + outputTokens;

    return {
      providerId: this.providerId,
      modelId: request.modelId,
      correlationId: request.correlationId,
      content,
      finishReason: json.choices?.[0]?.finish_reason ?? 'stop',
      usage: { inputTokens, outputTokens, totalTokens },
      latencyMs: Date.now() - startMs,
      rawStatusCode: res.status,
    };
  }

  async streamComplete(
    request: UnifiedProviderRequest,
  ): Promise<UnifiedProviderStreamResult> {
    if (!this.isConfigured()) {
      throw new GatewayError(
        503,
        'PROVIDER_NOT_CONFIGURED',
        `${this.displayName} credentials are not configured.`,
        false,
        this.providerId,
      );
    }

    const res = await fetchWithTimeoutAndRetry(
      `${this.baseUrl}/chat/completions`,
      {
        method: 'POST',
        headers: this.buildHeaders(),
        body: JSON.stringify({
          model: request.modelId,
          messages: request.messages,
          stream: true,
          ...(request.temperature !== undefined
            ? { temperature: request.temperature }
            : {}),
          ...(request.maxTokens !== undefined
            ? { max_tokens: request.maxTokens }
            : {}),
        }),
      },
      request.timeoutMs,
      request.maxRetries,
      this.providerId,
    );

    if (!res.body) {
      throw new GatewayError(
        502,
        'UPSTREAM_EMPTY_STREAM',
        `${this.displayName} returned an empty SSE stream.`,
        true,
        this.providerId,
      );
    }

    return {
      providerId: this.providerId,
      modelId: request.modelId,
      correlationId: request.correlationId,
      stream: res.body,
      upstreamStatusCode: res.status,
    };
  }
}

export class GroqAdapter extends OpenAiCompatibleAdapter {
  constructor(
    apiKey: string | undefined,
    baseUrl: string = 'https://api.groq.com/openai/v1',
  ) {
    super('groq', 'Groq', apiKey, baseUrl);
  }
}
