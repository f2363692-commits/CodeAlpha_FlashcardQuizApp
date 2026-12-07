import { GatewayError } from '../../errors/unified_error_handler';
import type {
  ProviderAdapter,
  UnifiedEmbeddingRequest,
  UnifiedEmbeddingResponse,
  UnifiedProviderRequest,
  UnifiedProviderResponse,
  UnifiedProviderStreamResult,
} from '../types';

export function computeVectorL2Norm(vec: number[]): number {
  let sumSq = 0;
  for (let i = 0; i < vec.length; i++) {
    const v = vec[i]!;
    sumSq += v * v;
  }
  return Number(Math.sqrt(sumSq).toFixed(6));
}

export async function fetchWithTimeoutAndRetry(
  url: string,
  init: RequestInit,
  timeoutMs: number,
  maxRetries: number,
  providerId: string,
): Promise<Response> {
  let attempt = 0;
  let lastError: unknown;

  while (attempt <= maxRetries) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort('UPSTREAM_TIMEOUT'), timeoutMs);
    try {
      const res = await fetch(url, { ...init, signal: controller.signal });
      clearTimeout(timer);
      if (res.status >= 500 || res.status === 429) {
        if (attempt < maxRetries) {
          attempt++;
          continue;
        }
        throw new GatewayError(
          res.status === 429 ? 429 : 502,
          res.status === 429 ? 'UPSTREAM_RATE_LIMITED' : 'UPSTREAM_SERVER_ERROR',
          `Upstream ${providerId} returned HTTP ${res.status} after ${attempt + 1} attempts.`,
          true,
          providerId,
        );
      }
      if (!res.ok) {
        throw new GatewayError(
          502,
          'UPSTREAM_BAD_RESPONSE',
          `Upstream ${providerId} returned HTTP ${res.status}.`,
          false,
          providerId,
        );
      }
      return res;
    } catch (err) {
      clearTimeout(timer);
      lastError = err;
      if (err instanceof GatewayError) {
        throw err;
      }
      const isAbort =
        err instanceof Error &&
        (err.name === 'AbortError' || String(err).includes('UPSTREAM_TIMEOUT'));
      if (attempt < maxRetries) {
        attempt++;
        continue;
      }
      throw new GatewayError(
        isAbort ? 504 : 502,
        isAbort ? 'UPSTREAM_TIMEOUT' : 'UPSTREAM_NETWORK_ERROR',
        isAbort
          ? `Upstream ${providerId} timed out after ${timeoutMs}ms (${attempt + 1} attempts).`
          : `Upstream ${providerId} network error after ${attempt + 1} attempts.`,
        true,
        providerId,
      );
    }
  }

  throw lastError;
}

export class GoogleAiStudioAdapter implements ProviderAdapter {
  readonly providerId = 'google_ai_studio' as const;
  readonly displayName = 'Google AI Studio (Gemini)';

  constructor(
    private readonly apiKey: string | undefined,
    private readonly baseUrl: string = 'https://generativelanguage.googleapis.com/v1beta',
  ) {}

  isConfigured(): boolean {
    return typeof this.apiKey === 'string' && this.apiKey.trim().length > 0;
  }

  private buildBody(request: UnifiedProviderRequest): string {
    const nonSystem = request.messages.filter((m) => m.role !== 'system');
    const contents = nonSystem.map((m, idx) => {
      const parts: Array<Record<string, unknown>> = [{ text: m.content }];
      if (request.inlineMedia && idx === nonSystem.length - 1) {
        parts.push({
          inlineData: {
            mimeType: request.inlineMedia.mimeType,
            data: request.inlineMedia.dataBase64,
          },
        });
      }
      return {
        role: m.role === 'assistant' ? 'model' : 'user',
        parts,
      };
    });
    const systemParts = request.messages
      .filter((m) => m.role === 'system')
      .map((m) => ({ text: m.content }));

    return JSON.stringify({
      ...(systemParts.length > 0
        ? { systemInstruction: { parts: systemParts } }
        : {}),
      contents,
      generationConfig: {
        ...(request.temperature !== undefined
          ? { temperature: request.temperature }
          : {}),
        ...(request.maxTokens !== undefined
          ? { maxOutputTokens: request.maxTokens }
          : {}),
      },
    });
  }

  async complete(request: UnifiedProviderRequest): Promise<UnifiedProviderResponse> {
    if (!this.isConfigured()) {
      throw new GatewayError(
        503,
        'PROVIDER_NOT_CONFIGURED',
        'Google AI Studio credentials are not configured.',
        false,
        this.providerId,
      );
    }
    const startMs = Date.now();
    const url = `${this.baseUrl}/models/${encodeURIComponent(request.modelId)}:generateContent`;
    const res = await fetchWithTimeoutAndRetry(
      url,
      {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-goog-api-key': this.apiKey!,
        },
        body: this.buildBody(request),
      },
      request.timeoutMs,
      request.maxRetries,
      this.providerId,
    );

    const json = (await res.json()) as {
      candidates?: Array<{
        content?: { parts?: Array<{ text?: string }> };
        finishReason?: string;
      }>;
      usageMetadata?: {
        promptTokenCount?: number;
        candidatesTokenCount?: number;
        totalTokenCount?: number;
      };
    };

    const content =
      json.candidates?.[0]?.content?.parts
        ?.map((p) => p.text ?? '')
        .join('') ?? '';
    const inputTokens = json.usageMetadata?.promptTokenCount ?? 0;
    const outputTokens = json.usageMetadata?.candidatesTokenCount ?? 0;
    const totalTokens =
      json.usageMetadata?.totalTokenCount ?? inputTokens + outputTokens;

    return {
      providerId: this.providerId,
      modelId: request.modelId,
      correlationId: request.correlationId,
      content,
      finishReason: json.candidates?.[0]?.finishReason ?? 'STOP',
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
        'Google AI Studio credentials are not configured.',
        false,
        this.providerId,
      );
    }
    const url = `${this.baseUrl}/models/${encodeURIComponent(request.modelId)}:streamGenerateContent?alt=sse`;
    const res = await fetchWithTimeoutAndRetry(
      url,
      {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-goog-api-key': this.apiKey!,
        },
        body: this.buildBody(request),
      },
      request.timeoutMs,
      request.maxRetries,
      this.providerId,
    );

    if (!res.body) {
      throw new GatewayError(
        502,
        'UPSTREAM_EMPTY_STREAM',
        'Google AI Studio returned an empty SSE stream.',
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

  async embed(request: UnifiedEmbeddingRequest): Promise<UnifiedEmbeddingResponse> {
    if (!this.isConfigured()) {
      throw new GatewayError(
        503,
        'PROVIDER_NOT_CONFIGURED',
        'Google AI Studio credentials are not configured.',
        false,
        this.providerId,
      );
    }
    const startMs = Date.now();
    const embeddings: number[][] = [];
    const url = `${this.baseUrl}/models/${encodeURIComponent(request.modelId)}:embedContent`;

    for (const text of request.texts) {
      const res = await fetchWithTimeoutAndRetry(
        url,
        {
          method: 'POST',
          headers: {
            'content-type': 'application/json',
            'x-goog-api-key': this.apiKey!,
          },
          body: JSON.stringify({
            content: { parts: [{ text }] },
            ...(request.outputDimensionality
              ? { outputDimensionality: request.outputDimensionality }
              : {}),
          }),
        },
        request.timeoutMs,
        request.maxRetries,
        this.providerId,
      );
      const json = (await res.json()) as { embedding?: { values?: number[] } };
      const values = json.embedding?.values ?? [];
      if (values.length === 0) {
        throw new GatewayError(
          502,
          'UPSTREAM_EMPTY_EMBEDDING',
          'Google AI Studio returned an empty embedding vector.',
          true,
          this.providerId,
        );
      }
      embeddings.push(values);
    }

    return {
      providerId: this.providerId,
      modelId: request.modelId,
      correlationId: request.correlationId,
      embeddings,
      observedDimensions: embeddings[0]?.length ?? 0,
      observedL2Norms: embeddings.map(computeVectorL2Norm),
      latencyMs: Date.now() - startMs,
    };
  }
}
