# Phase 3 Live Provider Verification Report

- **Date:** `2026-12-06` (`07:35–07:36 UTC`)
- **Execution Mode:** Ephemeral in-memory live HTTP verification against official provider APIs (**zero API keys written to disk, repository files, logs, or reports**).
- **Security Advisory:** Because the owner pasted test keys in chat during this session, **all four pasted keys MUST be revoked/rotated immediately** and the rotated keys entered directly into Cloudflare Secrets via `npx wrangler secret put`.

---

## 1. Independent Live Provider Verification Matrix

| Provider (`provider_id`) | Live Auth Result | Catalog Models Observed | Live Pricing Evidence | `STRICT_FREE` Decision | Live Test Request (`"Reply with the single word OK."`) |
| --- | --- | --- | --- | --- | --- |
| **`google_ai_studio`** | **`200 OK`** (`1,140ms`) | `50` models (`gemini-3.5-flash-lite`, `gemini-flash-lite-latest`, `gemini-flash-latest`, `gemma-4-26b-a4b-it`, `gemini-2.5-flash` deprecated for new users) | `gemini-2.5-flash` returned **`404`** (*"no longer available to new users, use `models/gemini-3.5-flash-lite`"*). Active models returned `serviceTier: "standard"`; zero-billing requires an unbilled Google AI Studio project + explicit Free Tier data-use disclosure consent. | **`ENABLED`** for `gemini-3.5-flash-lite` & `gemini-flash-lite-latest` (unbilled Free Tier + consent gate). | **`PASSED`**: `gemini-3.5-flash-lite` (`200 OK`, `1,321ms`, `reply="OK"`, `9` tokens); `gemini-flash-lite-latest` (`200 OK`, `960ms`, `reply="OK"`, `9` tokens). |
| **`groq`** | **`200 OK`** (`722ms`) | `11` models (`qwen/qwen3.8-27b`, `openai/gpt-oss-20b`, `openai/gpt-oss-120b`, `whisper-large-v3`, `whisper-large-v3-turbo`, `allam-2-7b`, etc.) | **EMPIRICAL NON-FREE PROOF:** Live `GET /openai/v1/models` returned **non-zero paid pricing** on `8/11` models (e.g., `qwen/qwen3.8-27b` prompt `$0.80/1M` / completion `$4.00/1M`; `openai/gpt-oss-20b` `$0.17/1M` / `$0.36/1M`; `openai/gpt-oss-120b` `$0.33/1M` / `$0.71/1M`) and `pricing: null` on `3/11` (`whisper-large-v3`, `whisper-large-v3-turbo`, `allam-2-7b`). **`0/11` models have verified `$0` pricing.** | **`DISABLED` (`disabled_unverified_pricing`)** — **Rule 4 enforced:** API key auth succeeded, yet ALL Groq models (including Whisper) remain disabled in `STRICT_FREE`. | **`SKIPPED_UNVERIFIED_FREE_MODE`** (never calls paid/unverified models in `STRICT_FREE`). |
| **`openrouter`** | **`200 OK`** (`3,248ms`) | `424` total models; **`12` verified `$0` `:free` models** (`pricing.prompt == "0"` && `pricing.completion == "0"`) | **EMPIRICAL `$0` PROOF:** Live `/api/v1/models` confirmed `prompt == "0"` and `completion == "0"` on `12` `:free` models (including `liquid/lfm-3-1.7b:free`, `google/gemma-4-26b-a4b-it:free`, `nvidia/nemotron-3.5-lightning:free`, etc.), and live completion response returned **`usage.cost == 0`** and **`upstream_inference_cost == 0`**. | **`ENABLED`** strictly for live-verified `:free` models with `prompt == "0"` & `completion == "0"`. | **`PASSED`**: `liquid/lfm-3-1.7b:free` (`200 OK`, `1,105ms`, `reply="OK"`, **`cost: 0`**, **`upstream_cost: 0`**, `76` tokens). *(Observed expected `:free` rate-limit `429` on `google/gemma-4-26b-a4b-it:free` and `baidu/ernie-5.5-flash-preview:free`).* |
| **`unorouter`** | **`NOT CALLED`** | `0` | Official API contract, pricing, and limits remain **UNVERIFIED**. | **`DISABLED_BY_POLICY`** (Rule 5). | **`SKIPPED_DISABLED`**. |

---

## 2. Key Architectural Corrections Applied From Live Evidence

1. **Updated `ModelRegistry` (`gateway/src/providers/registry.ts`):**
   - Added live-verified `(google_ai_studio, gemini-3.5-flash-lite)` (replacing deprecated `gemini-2.5-flash` for new accounts) and `(openrouter, liquid/lfm-3-1.7b:free)` with `2026-12-06T07:36:32Z` live verification evidence.
2. **Confirmed Groq Exclusion Empirically:**
   - Live API pricing metadata directly disproved assuming Groq is free solely because an API key works: `8/11` models report non-zero per-token prices and `3/11` (including Whisper) report `pricing: null`. All Groq models remain strictly blocked in `STRICT_FREE`.
3. **Zero Secret Leakage Confirmed:**
   - No API key value was written to any file, log, or report.
