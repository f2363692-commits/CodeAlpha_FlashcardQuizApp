# Phase 3 Strict Free Mode Enforcement Report

- **Date:** `2026-12-06`
- **Default Policy Mode:** `STRICT_FREE` (`wrangler.toml`: `GATEWAY_MODE = "STRICT_FREE"`)
- **Components:** `FreeModeGuard` and `ModelSelector` (`gateway/src/providers/free_mode_guard.ts`)

---

## 1. Mandatory Strict Free Mode Rules & Test Results

| Rule | Implementation (`FreeModeGuard` / `ModelSelector`) | Test Verification |
| --- | --- | --- |
| Reject non-zero input/output/audio pricing | Checks `inputPerMillionUsd > 0 \|\| outputPerMillionUsd > 0 \|\| audioPerHourUsd > 0` -> returns `403 PAID_MODEL_REJECTED_IN_STRICT_FREE_MODE`. | `gateway_operational.test.ts` Tests 5 & 10 (`PASS`). |
| Reject unknown or unverified pricing | Checks `!model.pricing.verified \|\| inputPerMillionUsd === null \|\| outputPerMillionUsd === null` -> returns `403 PRICING_UNVERIFIED` / `PRICING_UNKNOWN`. | `gateway_operational.test.ts` Test 5 (`PASS`). |
| Reject expired or unverified free eligibility | Checks `!freeEligibility.isFreeEligible \|\| !freeEligibility.verified` and `nowMs >= Date.parse(expiresAtIso)` -> returns `403 FREE_ELIGIBILITY_UNVERIFIED` / `FREE_ELIGIBILITY_EXPIRED`. | `gateway_operational.test.ts` Test 5 (`PASS`). |
| Never infer free status across providers | Keyed by `(provider_id, model_id)`. `openrouter:meta-llama/llama-3.3-70b-instruct:free` is allowed, while `groq:llama-3.3-70b-versatile` (same family!) is rejected as `MODEL_UNVERIFIED`. | `gateway_operational.test.ts` Test 5 (`PASS`). |
| Reject client-spoofed pricing or token counts | Request body ignores client `pricing`, `free_eligible`, and `token_count`; always evaluates server-side `ModelRegistry` + server-computed token estimate. | `gateway_operational.test.ts` Test 10 (`PASS`). |
| Never silently fall back to paid models | When primary model fails pricing/free check, throws `403` immediately with zero fallback. When no verified free model is configured/healthy, returns `503 NO_VERIFIED_FREE_MODEL_AVAILABLE`. | `gateway_operational.test.ts` Tests 5 & 6 (`PASS`). |
| Distinguish same-model provider failover vs different-model fallback | `failoverType` explicitly records `'primary'`, `'same_model_provider_failover'` (same `canonicalModelFamily` on an independently verified free peer), or `'different_model_fallback'` (blocked by default; requires `allowDifferentModelFallback: true` + `approvedFallbackModelKeys`). | `gateway_operational.test.ts` Test 6 (`PASS`). |
| Audit every selection decision & expose quota | Every decision is written to D1 `gateway_request_logs` (`policy_mode`, `selection_reason`, `failover_type`) and returned in headers/JSON; `GET /v1/quota` exposes real-time D1 quota state. | `gateway_operational.test.ts` Test 7 + `phase3_privacy_and_gateway_client_test.dart` (`PASS`). |

---

## 2. Failover Policy Behavior Verified

1. **Primary healthy & verified free:** `failoverType = "primary"`.
2. **Primary provider unhealthy (`cooldown`), peer provider has same `canonicalModelFamily` AND is independently verified free:** `failoverType = "same_model_provider_failover"`.
3. **Primary provider unhealthy, no same-model verified free peer, `allowDifferentModelFallback = false` (default):** Request fails cleanly with `503 PROVIDER_UNHEALTHY_COOLDOWN` — **no silent model switch**.
4. **Primary provider unhealthy, `allowDifferentModelFallback = true` + explicit `approvedFallbackModelKeys`:** Switches only to an approved verified free model and records `failoverType = "different_model_fallback"`.
