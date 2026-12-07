# Phase 3 Provider Verification Matrix

- **Date:** `2026-12-06`
- **Composite Model Identity Rule:** Every model is keyed strictly by `(provider_id, model_id)`. Free eligibility on Provider A is **never** inferred for Provider B.

---

## 1. Independent Provider Adapters Implemented

| Provider (`provider_id`) | Adapter Class | Protocol / Base URL | Credential Secret | Runtime Status When Unconfigured |
| --- | --- | --- | --- | --- |
| `google_ai_studio` | `GoogleAiStudioAdapter` | Gemini Native REST/SSE (`:generateContent`, `:streamGenerateContent?alt=sse`) | `GOOGLE_AI_STUDIO_API_KEY` | **Disabled** (`isConfigured() == false`) |
| `groq` | `GroqAdapter` | OpenAI-compatible (`/chat/completions`, SSE) | `GROQ_API_KEY` | **Disabled** (`isConfigured() == false`) |
| `openrouter` | `OpenRouterAdapter` | OpenAI-compatible (`/chat/completions`, SSE) | `OPENROUTER_API_KEY` | **Disabled** (`isConfigured() == false`) |
| `unorouter` | `UnoRouterAdapter` | OpenAI-compatible (`/chat/completions`, SSE) | `UNOROUTER_API_KEY` | **Disabled** (and blocked in `ModelRegistry` even if key is set) |

---

## 2. Composite `(provider_id, model_id)` Registry & Verification Matrix

| Composite Key `(provider_id, model_id)` | Input / Output | Context | Stream | Pricing (USD) | Pricing Verified | Free Eligible | Rate Limits (`RPM/RPD/TPM`) | Operational Status | Verification Evidence |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `(google_ai_studio, gemini-2.5-flash)` | `text, image` -> `text, json` | `1,048,576` | Yes | `$0 / $0` | `true` | `true` (consent required) | `10 / 250 / 250k` | `active` (when secret set) | Google AI Studio Free Tier (unbilled project); live account quota verified upon staging secret configuration. |
| `(google_ai_studio, gemini-2.5-pro-paid)` | `text, image` -> `text, json` | `1,048,576` | Yes | `$1.25 / $10.00` | `true` | **`false`** | `150 / 10k / 2M` | `active` (**rejected in `STRICT_FREE`**) | Published paid tier pricing. |
| `(groq, llama-3.3-70b-versatile)` | `text` -> `text, json` | `131,072` | Yes | `$0 / $0` | **`false`** | **`false`** | `30 / 1,000 / 12k` | **`unverified`** (**rejected in `STRICT_FREE`**) | Phase 0 Report 03: `groq.com/pricing` redirects to account console; zero-billing eligibility unverified until proven on an unbilled account. |
| `(groq, whisper-large-v3)` | `audio` -> `text, json` | `0` | No | `$0.111/hr` | `true` | **`false`** | `20 / 2,000 / —` | **`disabled`** (**rejected in `STRICT_FREE`**) | Published paid Developer pricing (`$0.111/hr`); unavailable in Strict Free Mode until zero-billing eligibility is demonstrated. |
| `(openrouter, meta-llama/llama-3.3-70b-instruct:free)` | `text` -> `text, json` | `131,072` | Yes | `$0 / $0` | `true` | `true` | `20 / 50 / —` | `active` (when secret set) | OpenRouter `:free` catalog contract (`prompt == "0"`, `completion == "0"`). |
| `(openrouter, openai/gpt-4o-mini)` | `text, image` -> `text, json` | `128,000` | Yes | `$0.15 / $0.60` | `true` | **`false`** | `60 / — / —` | `active` (**rejected in `STRICT_FREE`**) | Published paid OpenRouter pricing. |
| `(unorouter, unorouter/unverified-free-placeholder)` | `text` -> `text` | `32,768` | Yes | `null / null` | **`false`** | **`false`** | `null` | **`disabled`** (**rejected in `STRICT_FREE`**) | Phase 0 Report 03: Official UnoRouter API contract, pricing, and limits are UNVERIFIED. |

---

## 3. Infrastructure Components Verified

- `ProviderRegistry`: manages adapter instances and `isEnabled(providerId)` credential checks.
- `ModelRegistry`: enforces composite `(provider_id, model_id)` lookups and `findByCanonicalFamily(...)`.
- `ProviderCapabilityRegistry`: queries streaming and modality capabilities without trusting client flags.
- `ProviderHealthMonitor`: tracks consecutive failures, cooldown windows, and exponential moving average latency (`recordSuccess`, `recordFailure`, `isAvailable`).
- `UnifiedProviderResponse` & `UnifiedErrorHandler`: normalizes Gemini and OpenAI-compatible responses and error codes (`UPSTREAM_TIMEOUT`, `UPSTREAM_RATE_LIMITED`, `UPSTREAM_SERVER_ERROR`).
