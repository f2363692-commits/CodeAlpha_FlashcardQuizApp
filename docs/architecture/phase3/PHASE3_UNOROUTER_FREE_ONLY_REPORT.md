# Phase 3 UnoRouter Free-Only Integration & Verification Report

- **Date:** `2026-12-06`
- **Adapter:** `UnoRouterAdapter` (`gateway/src/providers/adapters/unorouter_adapter.ts`)
- **Official Endpoints Verified Live:**
  - `GET https://api.unorouter.com/api/pricing/catalog` -> **`HTTP 200 OK` (`291` models)**
  - `GET https://api.unorouter.com/v1/models` -> **`HTTP 200 OK` (`318` models)**
  - `POST https://api.unorouter.com/v1/chat/completions` -> **Live inference verified**
- **Final Provider Status:** **`ENABLED IN FREE_ONLY_MODE` (`4` live-verified working free chat models active; `96` strict zero-cost chat candidates discovered)**

---

## 1. Strict Catalog Cross-Verification & Fixed-Price Trap Detection

`UnoRouterAdapter.fetchVerifiedFreeChatModels()` intersects `/api/pricing/catalog` with `/v1/models` and requires ALL conditions simultaneously:
- `is_free === true`
- `online === true`
- `input_price === 0`
- `output_price === 0`
- `is_fixed_price !== true && (fixed_price == null || fixed_price === 0)`
- `chat === true`
- Model ID present in `/v1/models`

**Critical Trap Caught (`29` Models Blocked):**
Live inspection of `/api/pricing/catalog` revealed **`29` non-free models** where `input_price == 0` AND `output_price == 0`, yet `is_free == false`, `is_fixed_price == true`, and `fixed_price > 0` (e.g. `flux.2-pro` `$0.06/req`, `grok-video-3` `$0.05/req`, `gpt-image-2.5` `$0.037/req`, `gemini-nano-banana-2.1` `$0.02384/req`). `FreeOnlyGuard` and `UnoRouterAdapter` explicitly reject all fixed-price models.

---

## 2. Live Inference Verification Results (14 Top Candidates Tested)

| Model ID | Vendor | Catalog (`is_free`, `online`, `in/out`) | Live HTTP | Latency | Live Inference Result | `FREE_ONLY_MODE` Status |
| --- | --- | --- | --- | --- | --- | --- |
| **`mimo-v2.6-flash:free`** | Xiaomi | `true`, `true`, `0 / 0` | **`200`** | `622 ms` | **PASS (`reply: "OK"`, `31` tok)** | **ENABLED** |
| **`step-5-preview:free`** | StepFun | `true`, `true`, `0 / 0` (`uptime 100%`) | **`200`** | `1,719 ms` | **PASS (`reply: "OK"`, `52` tok)** | **ENABLED** |
| **`gemini-3.6-flash:free`** | Google | `true`, `true`, `0 / 0` (`uptime 100%`) | **`200`** | `3,444 ms` | **PASS (`reply: "OK"`, `8` tok)** | **ENABLED** |
| **`minimax-m3.1-flash:free`** | MiniMax | `true`, `true`, `0 / 0` | **`200`** | `14,971 ms` | **PASS (`reply: "OK"`, `201` tok)** | **ENABLED** |
| `nemotron-3.5-lightning-30b-a3b:free` | NVIDIA | `true`, `true`, `0 / 0` | `429` | `1,007 ms` | Free pool temporarily exhausted (*"Nothing is used"*) | Not enabled yet (re-test after reset) |
| `nemotron-3-ultra-550b-a55b:free` | NVIDIA | `true`, `true`, `0 / 0` | `403` | `326 ms` | `consent_required` (upstream region consent in UnoRouter dashboard) | Not enabled until dashboard consent granted |
| `deepseek-v4.1-flash:free`, `mercury-3:free`, `gemini-3-flash:free`, `claude-haiku-5-5:free`, `gemma-4-31b:free`, `gemma-4-26b:free`, `gpt-6.1-sol:free`, `k2-horizon:free` | Various | `true`, `true`, `0 / 0` | `403` | `335–447 ms` | `consent_required` (per-region upstream consent in UnoRouter dashboard) | Not enabled until dashboard consent granted |

---

## 3. Usage Terms & Operational Limits Observed

- Free models operate on shared upstream pools (~1 RPM per model) with hard zero-cost reset limits (`HTTP 429`: *"This provider's free allowance for this model is used up until it resets. Nothing is used"*).
- Additional models from the `96` strict zero-cost chat pool can be unlocked in future refreshes if the owner enables upstream region consent in the UnoRouter console and re-runs live inference verification.
