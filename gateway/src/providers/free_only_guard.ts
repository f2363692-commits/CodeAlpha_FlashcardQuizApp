import { GatewayError } from '../errors/unified_error_handler';
import type { GatewayOperatingMode, ProviderId } from '../types';
import type {
  ModelRegistry,
  ProviderHealthMonitor,
  ProviderRegistry,
} from './registry';
import type { ModelDescriptor } from './types';

export interface FreeOnlyCheckResult {
  allowed: boolean;
  reasonCode: string;
  reasonMessage: string;
}

export type FailoverType =
  | 'primary'
  | 'same_model_provider_failover'
  | 'different_model_fallback';

export interface ModelSelectionRequest {
  requestedProviderId?: ProviderId;
  requestedModelId?: string;
  requireStreaming?: boolean;
  inputCapability?: 'text' | 'image' | 'audio';
  allowSameModelProviderFailover?: boolean;
  allowDifferentModelFallback?: boolean; // MUST default to false
  approvedFallbackModelKeys?: string[];
  nowMs?: number;
}

export interface RejectedCandidate {
  providerId: ProviderId;
  modelId: string;
  reasonCode: string;
}

export interface ModelSelectionDecision {
  selected: ModelDescriptor;
  failoverType: FailoverType;
  selectionReason: string;
  rejectedCandidates: RejectedCandidate[];
  policyMode: GatewayOperatingMode;
}

/**
 * Central Server-Side FreeOnlyGuard (FREE_ONLY_MODE).
 *
 * Rejects BEFORE sending any request to an upstream provider if:
 * - Input price > 0, output price > 0, audio price > 0, or fixed price > 0
 * - Pricing is unknown (null) or unverified
 * - Pricing metadata has expired (pricingExpiresAtIso)
 * - Model is offline or disabled or unverified
 * - Model is not reliably classified as free or free eligibility expired
 *
 * NEVER trusts client-supplied model classification or pricing from Flutter.
 */
export class FreeOnlyGuard {
  evaluate(
    model: ModelDescriptor,
    nowMs: number = Date.now(),
  ): FreeOnlyCheckResult {
    if (model.online === false) {
      return {
        allowed: false,
        reasonCode: 'MODEL_OFFLINE',
        reasonMessage: `Model (${model.providerId}, ${model.modelId}) is currently offline.`,
      };
    }

    if (model.operationalStatus === 'disabled') {
      return {
        allowed: false,
        reasonCode: 'MODEL_DISABLED',
        reasonMessage: `Model (${model.providerId}, ${model.modelId}) is disabled.`,
      };
    }

    if (model.operationalStatus === 'unverified') {
      return {
        allowed: false,
        reasonCode: 'MODEL_UNVERIFIED',
        reasonMessage: `Model (${model.providerId}, ${model.modelId}) is unverified.`,
      };
    }

    if (!model.pricing.verified) {
      return {
        allowed: false,
        reasonCode: 'PRICING_UNVERIFIED',
        reasonMessage: `Pricing for (${model.providerId}, ${model.modelId}) is unknown or unverified.`,
      };
    }

    if (
      model.pricing.pricingExpiresAtIso !== undefined &&
      model.pricing.pricingExpiresAtIso !== null
    ) {
      const pricingExpMs = Date.parse(model.pricing.pricingExpiresAtIso);
      if (!Number.isFinite(pricingExpMs) || nowMs >= pricingExpMs) {
        return {
          allowed: false,
          reasonCode: 'PRICING_DATA_EXPIRED',
          reasonMessage: `Pricing metadata for (${model.providerId}, ${model.modelId}) has expired and must be re-verified.`,
        };
      }
    }

    if (
      model.pricing.inputPerMillionUsd === null ||
      model.pricing.outputPerMillionUsd === null
    ) {
      return {
        allowed: false,
        reasonCode: 'PRICING_UNKNOWN',
        reasonMessage: `Input/output pricing for (${model.providerId}, ${model.modelId}) is unknown.`,
      };
    }

    if (
      model.pricing.inputPerMillionUsd > 0 ||
      model.pricing.outputPerMillionUsd > 0 ||
      (model.pricing.audioPerHourUsd != null && model.pricing.audioPerHourUsd > 0) ||
      model.pricing.isFixedPrice === true ||
      (model.pricing.fixedPriceUsd != null && model.pricing.fixedPriceUsd > 0)
    ) {
      return {
        allowed: false,
        reasonCode: 'PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE',
        reasonMessage: `Paid model (${model.providerId}, ${model.modelId}) is strictly rejected in FREE_ONLY_MODE.`,
      };
    }

    if (!model.freeEligibility.isFreeEligible || !model.freeEligibility.verified) {
      return {
        allowed: false,
        reasonCode: 'FREE_ELIGIBILITY_UNVERIFIED',
        reasonMessage: `Free eligibility for (${model.providerId}, ${model.modelId}) is not reliably verified.`,
      };
    }

    if (model.freeEligibility.expiresAtIso !== null) {
      const expiresMs = Date.parse(model.freeEligibility.expiresAtIso);
      if (!Number.isFinite(expiresMs) || nowMs >= expiresMs) {
        return {
          allowed: false,
          reasonCode: 'FREE_ELIGIBILITY_EXPIRED',
          reasonMessage: `Free eligibility for (${model.providerId}, ${model.modelId}) has expired.`,
        };
      }
    }

    return {
      allowed: true,
      reasonCode: 'FREE_ONLY_VERIFIED',
      reasonMessage: 'Verified $0 free-only model.',
    };
  }
}

export class ModelSelector {
  constructor(
    private readonly providerRegistry: ProviderRegistry,
    private readonly modelRegistry: ModelRegistry,
    private readonly healthMonitor: ProviderHealthMonitor,
    private readonly freeOnlyGuard: FreeOnlyGuard,
  ) {}

  select(request: ModelSelectionRequest): ModelSelectionDecision {
    const nowMs = request.nowMs ?? Date.now();
    const rejected: RejectedCandidate[] = [];
    const allowSameModelFailover = request.allowSameModelProviderFailover ?? true;
    const allowDifferentModelFallback =
      request.allowDifferentModelFallback ?? false;

    const checkCandidate = (model: ModelDescriptor): boolean => {
      if (!this.providerRegistry.isEnabled(model.providerId)) {
        rejected.push({
          providerId: model.providerId,
          modelId: model.modelId,
          reasonCode: 'PROVIDER_NOT_CONFIGURED_OR_DISABLED',
        });
        return false;
      }
      if (!this.healthMonitor.isAvailable(model.providerId, nowMs)) {
        rejected.push({
          providerId: model.providerId,
          modelId: model.modelId,
          reasonCode: 'PROVIDER_UNHEALTHY_COOLDOWN',
        });
        return false;
      }
      if (request.requireStreaming && !model.streamingSupport) {
        rejected.push({
          providerId: model.providerId,
          modelId: model.modelId,
          reasonCode: 'STREAMING_NOT_SUPPORTED',
        });
        return false;
      }
      if (
        request.inputCapability &&
        !model.inputCapabilities.includes(request.inputCapability)
      ) {
        rejected.push({
          providerId: model.providerId,
          modelId: model.modelId,
          reasonCode: 'CAPABILITY_NOT_SUPPORTED',
        });
        return false;
      }
      const guardRes = this.freeOnlyGuard.evaluate(model, nowMs);
      if (!guardRes.allowed) {
        rejected.push({
          providerId: model.providerId,
          modelId: model.modelId,
          reasonCode: guardRes.reasonCode,
        });
        return false;
      }
      return true;
    };

    if (request.requestedProviderId && request.requestedModelId) {
      const primary = this.modelRegistry.get(
        request.requestedProviderId,
        request.requestedModelId,
      );
      if (!primary) {
        throw new GatewayError(
          400,
          'MODEL_NOT_REGISTERED',
          `Model (${request.requestedProviderId}, ${request.requestedModelId}) is not in the verified registry.`,
          false,
        );
      }

      if (checkCandidate(primary)) {
        return {
          selected: primary,
          failoverType: 'primary',
          selectionReason: 'Primary requested model passed FREE_ONLY_MODE and health checks.',
          rejectedCandidates: rejected,
          policyMode: 'FREE_ONLY_MODE',
        };
      }

      const primaryRejection = rejected[rejected.length - 1]!;
      const isAvailabilityFailure =
        primaryRejection.reasonCode === 'PROVIDER_UNHEALTHY_COOLDOWN' ||
        primaryRejection.reasonCode === 'PROVIDER_NOT_CONFIGURED_OR_DISABLED';

      if (isAvailabilityFailure && allowSameModelFailover) {
        const sameFamilyPeers = this.modelRegistry
          .findByCanonicalFamily(primary.canonicalModelFamily)
          .filter((m) => m.providerId !== primary.providerId);

        for (const peer of sameFamilyPeers) {
          if (checkCandidate(peer)) {
            return {
              selected: peer,
              failoverType: 'same_model_provider_failover',
              selectionReason: `Same-model provider failover from ${primary.providerId} (${primaryRejection.reasonCode}) to independently verified free ${peer.providerId}.`,
              rejectedCandidates: rejected,
              policyMode: 'FREE_ONLY_MODE',
            };
          }
        }
      }

      if (isAvailabilityFailure && allowDifferentModelFallback) {
        const approvedKeys = new Set(request.approvedFallbackModelKeys ?? []);
        for (const candidate of this.modelRegistry.listAll()) {
          const compositeKey = `${candidate.providerId}:${candidate.modelId}`;
          if (
            candidate.providerId === primary.providerId &&
            candidate.modelId === primary.modelId
          ) {
            continue;
          }
          if (approvedKeys.size > 0 && !approvedKeys.has(compositeKey)) {
            continue;
          }
          if (checkCandidate(candidate)) {
            return {
              selected: candidate,
              failoverType: 'different_model_fallback',
              selectionReason: `Explicitly approved different-model free fallback to (${candidate.providerId}, ${candidate.modelId}).`,
              rejectedCandidates: rejected,
              policyMode: 'FREE_ONLY_MODE',
            };
          }
        }
      }

      throw new GatewayError(
        isAvailabilityFailure ? 503 : 403,
        primaryRejection.reasonCode,
        `FREE_ONLY_MODE rejected (${primary.providerId}, ${primary.modelId}): ${primaryRejection.reasonCode}`,
        isAvailabilityFailure,
        primary.providerId,
        { rejected_candidates: rejected },
      );
    }

    for (const candidate of this.modelRegistry.listAll()) {
      if (checkCandidate(candidate)) {
        return {
          selected: candidate,
          failoverType: 'primary',
          selectionReason: `Default FREE_ONLY_MODE selection: (${candidate.providerId}, ${candidate.modelId}).`,
          rejectedCandidates: rejected,
          policyMode: 'FREE_ONLY_MODE',
        };
      }
    }

    throw new GatewayError(
      503,
      'NO_VERIFIED_FREE_MODEL_AVAILABLE',
      'No verified free model is currently configured and healthy in FREE_ONLY_MODE.',
      true,
      undefined,
      { rejected_candidates: rejected },
    );
  }
}
