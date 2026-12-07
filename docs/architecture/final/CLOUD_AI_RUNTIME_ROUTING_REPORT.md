# Cloud AI Runtime Routing & Operational Status Report

**Date:** 2026-12-07  
**Policy:** Strict `FREE_ONLY_MODE` (zero paid models, zero paid fallback, zero hybrid mode, zero API keys in Flutter/APK/Git).

---

## 1. Approved Free Model Catalog (`ApprovedFreeModelCatalog`)

| Provider | Approved Model IDs (`$0` Verified) | Status |
|---|---|---|
| **Google AI Studio** | `gemini-3.5-flash-lite`, `gemini-flash-lite-latest` | Approved in catalog; server-side `FreeOnlyGuard` enforced |
| **OpenRouter** | `liquid/lfm-3-1.7b:free` | Approved in catalog; server-side `FreeOnlyGuard` enforced |
| **UnoRouter** | `mimo-v2.6-flash:free`, `step-5-preview:free`, `gemini-3.6-flash:free`, `minimax-m3.1-flash:free` | Approved in catalog; server-side `FreeOnlyGuard` enforced |
| **Groq** | *None* (`0` approved models) | Connected adapter, `0` enabled models until free pricing proven |

---

## 2. Runtime Execution Priority

1. **Primary (Cloud-First):** `AiChatConversationScreen` (`allowOpenEndedChat: true`) and `AiStudyAssistantTab` (`allowOpenEnded: true`) always route first through `SecureAiGatewayClient` → `Cloudflare Workers AI Gateway` → `ApprovedFreeModelCatalog`.
2. **Secondary (Offline / Gateway-Unreachable Fallback ONLY):** When the device is offline or the staging Gateway URL is unreachable, document queries transparently fall back to `OfflineStudyResponder` (100% local SQLite FTS5/BM25 + RAKE NLP), and general no-document queries show an honest offline/gateway notice instead of pretending local NLP is cloud AI.

---

## 3. Cloudflare Deployment & Play Integrity Operational Status (Live Executed Report)

- **Gateway Code & Local `workerd` Suite:** `npx tsc --noEmit` (`0` errors) and `npx vitest run` (**`14 / 14` PASSED** — atomic D1 quotas, `FreeOnlyGuard`, Play Integrity verdict enforcement, multimodal & embeddings endpoints).
- **Live Cloudflare Deployment Executed (`2026-12-07`):**
  - **Deployed URL:** `https://flashcard-ai-gateway-staging.faisal-flashcard-ai.workers.dev` (Version ID: `f57891d4-9351-44d0-859c-b124d466a232`)
  - **D1 Database:** `flashcard_ai_gateway_db` (`e0f6ad0e-22cb-4c43-a74f-5d2840e2589c`) — remote migration `0001_phase3_gateway_schema.sql` **APPLIED (`✅`)**
  - **KV Namespace:** `CACHE` (`09d42a196a354eb38b15c6725699eaa4`) — **BOUND**
  - **Encrypted Secrets Uploaded (names only, zero values exposed):** `GOOGLE_AI_STUDIO_API_KEY`, `OPENROUTER_API_KEY`, `UNOROUTER_API_KEY`, `GROQ_API_KEY`, `JWT_SIGNING_SECRET`
  - **Live `/health` (via Cloudflare Edge `104.21.32.1`):** HTTP `200` — `{"status":"ok","environment":"staging","mode":"FREE_ONLY_MODE"}` with all 4 providers `configured: true, healthy: true`.
  - **Live `POST /v1/staging/verify-providers` (`2026-12-07T00:51:36Z`, Version `5f257c96-35c3-461e-a7bf-315941fc47fe`):**
    - **Google AI Studio (`AQ.` Free Tier key):** `authenticated` ✅, `strictFreeStatus: "eligible_models_available"` ✅, verified models: `["gemini-flash-lite-latest", "gemini-3.5-flash-lite"]`, **live completion test `testRequestStatus: "passed"`** on `gemini-3.5-flash-lite` in **`1079 ms`** (`errorCode: null`)!
    - **OpenRouter:** `authenticated` ✅, `strictFreeStatus: "eligible_models_available"` — **12 live-verified `$0` `:free` models** (`pricing.prompt == "0"` and `pricing.completion == "0"`), including `liquid/lfm-3-1.7b:free`.
    - **Groq:** `authenticated` ✅, `strictFreeStatus: "disabled_unverified_pricing"` ✅ (blocked in `FREE_ONLY_MODE`).
    - **UnoRouter:** `HTTP 403` from Cloudflare edge (requires key check/rotation).
  - **Live Fail-Closed Security Check:**
    - `POST /v1/auth/challenge` → **HTTP `200`** (D1 nonce issued).
    - `POST /v1/auth/attest` → **HTTP `503`** (fail-closed because `PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON` is not yet configured in Cloudflare Secrets).
    - `POST /v1/ai/complete` without attested JWT → **HTTP `401 JWT_MALFORMED`**.
  - **Regional DNS Note:** Local ISP DNS returns spoofed `NXDOMAIN` for the entire `*.workers.dev` TLD; attaching a custom domain on Cloudflare (or enabling Private DNS `one.one.one.one`) resolves this for end users.

## 4. Remaining Owner-Only Production Actions

1. Add `PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON` (Google Cloud service account for Play Integrity) and rotate `GOOGLE_AI_STUDIO_API_KEY` (`AIza...` key) in Cloudflare Secrets, then run [run_live_inference_closure.mjs](file:///E:/Flashcard%20Quiz%20App/scratch/cloud/run_live_inference_closure.mjs) for live attested Arabic/English `/v1/ai/complete` verification.
2. Provide/create the Android production release keystore (`E:\Flashcard Quiz App\mobile\android\key.properties`) so `flutter build appbundle --release` and `flutter build apk --release` produce signed release artifacts.
3. Upload the signed AAB to Google Play Console Internal Testing to verify production Play Integrity verdicts.
4. Optionally attach a custom domain to `flashcard-ai-gateway-staging` if targeting regions whose ISPs block `*.workers.dev`.
