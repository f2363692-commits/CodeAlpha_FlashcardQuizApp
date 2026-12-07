import type { ProviderId } from '../types';

export type ModelCompositeKey = `${ProviderId}:${string}`;

export function makeCompositeModelKey(
  providerId: ProviderId,
  modelId: string,
): ModelCompositeKey {
  return `${providerId}:${modelId}`;
}

export type OperationalStatus = 'active' | 'degraded' | 'disabled' | 'unverified';

export interface ModelPricing {
  inputPerMillionUsd: number | null;
  outputPerMillionUsd: number | null;
  audioPerHourUsd?: number | null;
  fixedPriceUsd?: number | null;
  isFixedPrice?: boolean;
  currency: 'USD';
  verified: boolean;
  pricingExpiresAtIso?: string | null;
}

export interface FreeEligibility {
  isFreeEligible: boolean;
  verified: boolean;
  expiresAtIso: string | null;
  policyNote: string;
}

export interface ModelRateLimits {
  rpm: number | null;
  rpd: number | null;
  tpm: number | null;
}

export interface ModelDescriptor {
  providerId: ProviderId;
  modelId: string;
  canonicalModelFamily: string;
  inputCapabilities: Array<'text' | 'image' | 'audio'>;
  outputCapabilities: Array<'text' | 'json'>;
  contextWindow: number;
  streamingSupport: boolean;
  pricing: ModelPricing;
  freeEligibility: FreeEligibility;
  rateLimits: ModelRateLimits;
  lastVerificationTimestamp: string | null;
  verificationEvidence: string;
  operationalStatus: OperationalStatus;
  online?: boolean;
}

export interface ChatMessage {
  role: 'system' | 'user' | 'assistant';
  content: string;
}

export interface InlineMediaAttachment {
  mimeType: string;
  dataBase64: string;
}

export interface UnifiedProviderRequest {
  modelId: string;
  messages: ChatMessage[];
  inlineMedia?: InlineMediaAttachment;
  temperature?: number;
  maxTokens?: number;
  stream: boolean;
  correlationId: string;
  timeoutMs: number;
  maxRetries: number;
}

export interface UnifiedProviderResponse {
  providerId: ProviderId;
  modelId: string;
  correlationId: string;
  content: string;
  finishReason: string;
  usage: {
    inputTokens: number;
    outputTokens: number;
    totalTokens: number;
  };
  latencyMs: number;
  rawStatusCode: number;
}

export interface UnifiedProviderStreamResult {
  providerId: ProviderId;
  modelId: string;
  correlationId: string;
  stream: ReadableStream<Uint8Array>;
  upstreamStatusCode: number;
}

export interface UnifiedEmbeddingRequest {
  modelId: string;
  texts: string[];
  outputDimensionality?: number;
  correlationId: string;
  timeoutMs: number;
  maxRetries: number;
}

export interface UnifiedEmbeddingResponse {
  providerId: ProviderId;
  modelId: string;
  correlationId: string;
  embeddings: number[][];
  observedDimensions: number;
  observedL2Norms: number[];
  latencyMs: number;
}

export interface ProviderAdapter {
  readonly providerId: ProviderId;
  readonly displayName: string;
  isConfigured(): boolean;
  complete(request: UnifiedProviderRequest): Promise<UnifiedProviderResponse>;
  streamComplete(request: UnifiedProviderRequest): Promise<UnifiedProviderStreamResult>;
  embed?(request: UnifiedEmbeddingRequest): Promise<UnifiedEmbeddingResponse>;
}
