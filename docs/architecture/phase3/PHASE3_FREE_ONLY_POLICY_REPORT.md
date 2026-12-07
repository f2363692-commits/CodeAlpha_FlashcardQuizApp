# Phase 3 Free-Only Policy Report (`FREE_ONLY_MODE`)

- **Date:** `2026-12-06`
- **Policy Enforcement Point:** Central Server-Side `FreeOnlyGuard` (`gateway/src/providers/free_only_guard.ts`) + Gateway Request Validator (`gateway/src/index.ts`)
- **Configuration:** `wrangler.toml` -> `GATEWAY_MODE = "FREE_ONLY_MODE"`

---

## 1. Absolute Policy Rules (Zero Exceptions)

1. **Single Operating Mode:** `FREE_ONLY_MODE` ONLY. `PAID` and `HYBRID` modes are explicitly forbidden and rejected at the Gateway ingress with **`403 PAID_OR_HYBRID_MODE_FORBIDDEN`**.
2. **Server-Side Verification Only:** The Gateway NEVER trusts `pricing`, `free_eligible`, `token_count`, or `mode` sent by Flutter. All eligibility decisions are made exclusively against server-side `ModelRegistry` metadata.
3. **Mandatory Pre-Flight Rejection Conditions (`FreeOnlyGuard.evaluate`):**
   - `inputPerMillionUsd > 0` -> `403 PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE`
   - `outputPerMillionUsd > 0` -> `403 PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE`
   - `audioPerHourUsd > 0` -> `403 PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE`
   - `isFixedPrice === true || fixedPriceUsd > 0` -> `403 PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE`
   - `pricing.verified !== true` or `input/output === null` -> `403 PRICING_UNVERIFIED` / `PRICING_UNKNOWN`
   - `nowMs >= Date.parse(pricing.pricingExpiresAtIso)` -> `403 PRICING_DATA_EXPIRED`
   - `online === false` -> `403 MODEL_OFFLINE`
   - `!freeEligibility.isFreeEligible || !freeEligibility.verified` -> `403 FREE_ELIGIBILITY_UNVERIFIED`
   - `nowMs >= Date.parse(freeEligibility.expiresAtIso)` -> `403 FREE_ELIGIBILITY_EXPIRED`
4. **Zero Paid Fallback:** If no verified `$0` free model is healthy/configured, the Gateway returns `503 NO_VERIFIED_FREE_MODEL_AVAILABLE` — never falling back to a paid model.

---

## 2. Automated Verification Matrix (`gateway/test/gateway_operational.test.ts`)

| Requirement Tested | Test Case | Observed Result |
| --- | --- | --- |
| Real free models succeed (`Google`, `OpenRouter`, `UnoRouter`) | Tests 7 & 11 + Live `2026-12-06` probes | **PASS** |
| Every paid model rejected (`Gemini Pro Paid`, `OpenRouter GPT-4o-mini`, `Groq Qwen3.8-27b`, `UnoRouter flux.2-pro` fixed-price) | Tests 5 & 10 | **PASS (`403 PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE`)** |
| Unknown / unverified pricing rejected (`Groq Whisper`, `Groq Llama`) | Tests 5 & 11 | **PASS** |
| Dynamic price change `0 -> 0.001` immediately rejected | Test 12A | **PASS (`PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE`)** |
| Expired pricing metadata TTL immediately rejected | Test 12B | **PASS (`PRICING_DATA_EXPIRED`)** |
| Offline model rejected | Test 12C | **PASS (`MODEL_OFFLINE`)** |
| `PAID` / `HYBRID` mode requests rejected | Test 12D | **PASS (`403 PAID_OR_HYBRID_MODE_FORBIDDEN`)** |
| Zero secret leakage in responses, logs, and source | Tests 9 & 11 + source scan (`0` hits) | **PASS** |
