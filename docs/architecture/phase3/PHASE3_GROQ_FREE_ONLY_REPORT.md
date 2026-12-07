# Phase 3 Groq Free-Only Audit Report

- **Date:** `2026-12-06`
- **Operating Policy:** `FREE_ONLY_MODE` (zero paid requests, zero unknown pricing, zero unverified free models)
- **Live Inspection Endpoint:** `GET https://api.groq.com/openai/v1/models` (`HTTP 200 OK`, `722ms`, `11` active models returned)
- **Final Provider Status:** **`CONNECTED — 0 ENABLED MODELS IN FREE_ONLY_MODE`**

---

## 1. Live Model-by-Model Pricing Audit (All 11 Currently Available Groq Models)

| # | Model ID | Live `/openai/v1/models` `pricing` Field | Input ($ / 1M) | Output ($ / 1M) | Audio Cost | `FREE_ONLY_MODE` Decision |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | `qwen/qwen3.8-27b` | `prompt: "0.0000008"`, `completion: "0.000004"` | `$0.80` | `$4.00` | — | **REJECTED (`PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE`)** |
| 2 | `openai/gpt-oss-20b` | `prompt: "0.00000017"`, `completion: "0.00000036"` | `$0.17` | `$0.36` | — | **REJECTED (`PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE`)** |
| 3 | `openai/gpt-oss-120b` | `prompt: "0.00000033"`, `completion: "0.00000071"` | `$0.33` | `$0.71` | — | **REJECTED (`PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE`)** |
| 4 | `openai/gpt-oss-safeguard-20b` | `prompt: "0.00000017"`, `completion: "0.00000036"` | `$0.17` | `$0.36` | — | **REJECTED (`PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE`)** |
| 5 | `meta-llama/llama-prompt-guard-2-86m` | `prompt: "0.00000004"`, `completion: "0.00000004"` | `$0.04` | `$0.04` | — | **REJECTED (`PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE`)** |
| 6 | `meta-llama/llama-prompt-guard-2-22m` | `prompt: "0.00000003"`, `completion: "0.00000003"` | `$0.03` | `$0.03` | — | **REJECTED (`PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE`)** |
| 7 | `canopylabs/orpheus-arabic-saudi` | `prompt: "0.00004"` | `$40.00` | — | — | **REJECTED (`PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE`)** |
| 8 | `canopylabs/orpheus-v1-english` | `prompt: "0.000022"` | `$22.00` | — | — | **REJECTED (`PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE`)** |
| 9 | `whisper-large-v3` | `pricing: null` (published paid: `$0.111/hr`) | `null` | `null` | `$0.111/hr` | **REJECTED (`PRICING_UNKNOWN` / `PAID_AUDIO`)** |
| 10 | `whisper-large-v3-turbo` | `pricing: null` (published paid: `$0.04/hr`) | `null` | `null` | `$0.04/hr` | **REJECTED (`PRICING_UNKNOWN` / `PAID_AUDIO`)** |
| 11 | `allam-2-7b` | `pricing: null` | `null` | `null` | — | **REJECTED (`PRICING_UNKNOWN`)** |

---

## 2. Official Billing & Rate-Limit Analysis

- **Rate Limits vs. Pricing:** Groq documents a rate-limited Free Plan (`20 RPM / 2,000 RPD / 7,200 ASH / 28,800 ASD` for Whisper; org-level limits in Groq Console) and a pay-as-you-go Developer Plan (no monthly subscription, billed per token/audio-hour).
- **Why `0` Groq Models Are Enabled in `FREE_ONLY_MODE`:**
  1. Presence of rate limits or a valid API key does **not** prove a specific model or account cannot incur charges.
  2. Live `GET /openai/v1/models` returned **non-zero paid token prices on `8/11` models** and **`pricing: null` (unknown)** on the remaining **`3/11` models** (including `whisper-large-v3` and `whisper-large-v3-turbo`).
  3. Under `FREE_ONLY_MODE` and `FreeOnlyGuard`, **`0/11`** Groq models satisfy verified `$0` pricing.
- **Resulting State (Per Owner Rule 2):** `GroqAdapter` remains connected, authenticated, and ready in `ProviderRegistry`, with **`0` models enabled** in `FREE_ONLY_MODE` until Groq exposes verifiable `$0` zero-cost pricing or a dedicated unbilled free-tier billing guarantee per model.
