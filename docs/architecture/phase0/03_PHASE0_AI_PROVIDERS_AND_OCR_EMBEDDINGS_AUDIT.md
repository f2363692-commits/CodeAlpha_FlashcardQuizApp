# Phase 0 Report 03 — Four AI Providers, Bilingual OCR & Embeddings Audit

- **Date:** `2026-12-06` (Revision 3 — Fixed Markdown Table Pipe Truncation & Uniform L2 Norm Notation)
- **Security Compliance:** Zero API keys stored, embedded, or printed in repository files or reports.

---

## Correction History (Audit Trail)

| Prior Claim (Rev 1) | Issue Identified in Audit | Corrected Status (Rev 2) |
|---|---|---|
| Classified Groq Whisper (`whisper-large-v3`) as a verified free STT provider based on documented rate limits. | Documented rate limits do **not** prove free-tier eligibility; Groq publishes paid Developer pricing (`$0.111/hr` for `whisper-large-v3`, `$0.04/hr` for `whisper-large-v3-turbo`) and redirects `groq.com/pricing` to console-specific limits. | Re-audited and marked **`UNVERIFIED FOR STRICT FREE-MODE USE`** until proven on an unbilled (`$0` / no credit card) Groq account via live test. |
| Cited UnoRouter `~1 RPM` free rate limit and example model IDs as architectural facts. | Sourced only from third-party integration articles; no official UnoRouter API specification or live call was verified. | Marked UnoRouter API contract, free models, pricing, limits, and streaming behavior strictly **`UNVERIFIED`**; removed `~1 RPM` as an architectural fact. |
| Stated manual L2 normalization for truncated `gemini-embedding-001` dimensions (`768 / 1536`) as a finalized implementation rule (and used raw ASCII double-pipe notation inside table cell in Rev 2). | Not empirically verified on live API responses in Phase 0; raw ASCII pipes truncated the Markdown table row. | Downgraded to **`HYPOTHESIS REQUIRING RESPONSE-LEVEL VERIFICATION`** (must measure actual returned vector dimensions and Euclidean L2 norm `‖v‖₂` on live responses before finalizing rule; replaced ASCII double-pipe notation with Unicode `‖v‖₂`). |

---

## 1. Multi-Provider Registry Audit (4 Required Independent Adapters)

| Provider (`provider_id`) | Adapter Protocol | Documented Public Pricing vs. Rate Limits | Strict Free-Mode Status | Mandatory Verification Before Production Integration |
|---|---|---|---|---|
| **`google_ai_studio`** | `GoogleAiStudioAdapter` (Gemini Native REST/SSE + `embedContent`) | Free Tier documented with project-level dynamic `RPM / TPM / RPD` (no billing account attached). Paid Pay-As-You-Go activates once billing is linked. **Privacy Caveat:** Free Tier prompts/responses may be reviewed by humans and used to improve Google products (must be disclosed in Privacy Consent Gate 1). | **Documented Free Tier — Live Quota UNVERIFIED** | Verify active project dashboard quotas, free model IDs, and zero-billing enforcement via live isolated test in Phase 3. |
| **`groq`** | `GroqAdapter` (`https://api.groq.com/openai/v1` + `/audio/transcriptions`) | **Published Paid Pricing (Developer Tier):** `whisper-large-v3` = **`$0.111/hr`** (`10s` min, `100 MB` max); `whisper-large-v3-turbo` = **`$0.04/hr`**. **Documented Free Plan Rate Limits (secondary/console docs):** `20 RPM`, `2,000 RPD`, `7,200 ASH`, `28,800 ASD`, `25 MB` max file. **Account-Specific Eligibility:** `groq.com/pricing` redirects to account-level console docs; rate limits alone do not guarantee `$0` eligibility across all accounts/models. | **`UNVERIFIED` FOR STRICT FREE-MODE USE** | Prove free-tier eligibility on a fresh unbilled Groq account (no credit card attached) for both LLMs and Whisper before enabling in Free Mode. |
| **`openrouter`** | `OpenRouterAdapter` (`https://openrouter.ai/api/v1`) | Documented `:free` models (`pricing.prompt == "0"` & `pricing.completion == "0"`): `20 RPM` / `50 RPD` (`< $10` lifetime credits) or `1,000 RPD` (`>= $10` lifetime credits). Direct fetch from this workstation failed due to local SSL/proxy intercept. | **Documented Free Tier — Live Catalog UNVERIFIED** | Fetch live `/api/v1/models` from Cloudflare Workers staging edge and enforce strict `pricing == "0"` + `:free` allowlist. |
| **`unorouter`** | `UnoRouterAdapter` | Third-party summaries mention `https://api.unorouter.com/v1` and `:free` models with tight per-model limits, **but NO official documentation or live API call has been verified**. | **`UNVERIFIED` (API Contract, Free Models, Pricing, Limits, & Streaming ALL UNVERIFIED)** | Obtain official UnoRouter API docs + execute isolated live verification of endpoints, `:free` pricing, exact rate limits, and SSE behavior before any production integration. |

**Composite Key Rule:** The registry MUST key on **`(provider_id, model_id)`** and never infer free eligibility of a model on Provider B from its status on Provider A.

---

## 2. Arabic + English OCR Audit (Android-Only Target — Deferred to Phase 5)

| Engine | Verified Documentation Status | Android Footprint | Offline Capability | Empirical Status |
|---|---|---|---|---|
| **Google ML Kit (`google_mlkit_text_recognition`)** | **`Confirmed NOT Supported for Arabic On-Device`** (`TextRecognitionScript` supports `latin`, `chinese`, `devanagari`, `japanese`, `korean` only). | Dynamic via Play Services | Offline (Latin/English only) | Documentation verified; no live benchmark run. |
| **Tesseract (`flutter_tesseract_ocr` + `ara.traineddata`)** | Arabic supported via `ara.traineddata`. Documented sizes: `tessdata_fast` `~1.4–1.5 MB`, `tessdata_best` `~12 MB` (plus native ABI libraries). | Moderate (native `.so` + `.traineddata`) | **100% Offline** | **RETAINED FOR BENCHMARK — Empirical AR/EN `CER/WER` NOT YET EXECUTED**. |
| **Gemini Vision (via Secure Gateway)** | Multimodal Arabic/English/diagram vision documented. | `0 MB` in APK | Online Only (Consent-Gated) | **Pending Live Key & Benchmark**. |

- **Status:** **DEFERRED TO PHASE 5** (explicitly excluded from Phase 1). No OCR engine will be selected without a documented Arabic + English + Mixed benchmark report (`CER`, `WER`, latency, APK impact) on real Android hardware.

---

## 3. Multilingual Arabic + English Embeddings Audit (Deferred to Phase 6)

- **Documented Candidate:** `gemini-embedding-001` (100+ languages including Arabic, MRL flexible dimensions `128..3072`; recommended tiers `768 / 1536 / 3072`).
- **L2 Normalization — `HYPOTHESIS REQUIRING RESPONSE-LEVEL VERIFICATION`:**
  - Documentation reports that truncated `gemini-embedding-001` outputs (`768`, `1536`) are not auto-normalized by the API (unlike `3072` or `gemini-embedding-2`), which would require manual L2 normalization (`v / ‖v‖₂`).
  - **Action Required Before Finalizing Rule (Phase 6):** Execute live API calls for candidate models and dimensions, and **log actual returned vector dimensions (`dim`) and computed Euclidean L2 norm (`‖v‖₂`)** before finalizing normalization behavior in `EmbeddingSpaceAdapter`.
- **Status:** **DEFERRED TO PHASE 6** (explicitly excluded from Phase 1). `embedding_spaces` remains strictly dimension-agnostic until live bilingual `Recall@5` & `MRR@10` benchmarks are documented.
