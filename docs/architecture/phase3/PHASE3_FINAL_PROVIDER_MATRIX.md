# Phase 3 Final Provider Matrix (`FREE_ONLY_MODE`)

- **Date:** `2026-12-06`
- **Total Live-Verified Free Models Enabled Across All 4 Providers:** **`7` active verified `$0` models** (`2` Google AI Studio + `1` OpenRouter + `4` UnoRouter; `0` Groq).
- **Zero Paid Models Enabled:** `0` paid models, `0` unverified models, `0` fixed-price models.

---

## 1. Provider-Level Summary

| Provider (`provider_id`) | Adapter Status | Live Auth (`2026-12-06`) | Enabled Free Models in `FREE_ONLY_MODE` | Rejected / Disabled Models |
| --- | --- | --- | --- | --- |
| **`google_ai_studio`** | Connected (`GoogleAiStudioAdapter`) | `200 OK` (`50` models) | **`2`** (`gemini-3.5-flash-lite`, `gemini-flash-lite-latest`) | `gemini-2.5-flash` (`404` deprecated for new users), `gemini-2.5-pro-paid` (`$1.25/$10.00`) |
| **`openrouter`** | Connected (`OpenRouterAdapter`) | `200 OK` (`424` models; `12` `:free` `$0`) | **`1`** live-inference verified (`liquid/lfm-3-1.7b:free`, `cost=0`) *(+ `11` other `:free` `$0` catalog candidates subject to `:free` pool `429` limits)* | All non-`:free` / non-zero models (`openai/gpt-4o-mini`, etc.) |
| **`unorouter`** | Connected (`UnoRouterAdapter`, `/api/pricing/catalog` + `/v1/models`) | `200 OK` (`291` catalog / `318` `/v1/models`; `96` strict zero-cost chat candidates) | **`4`** live-inference verified (`mimo-v2.6-flash:free`, `step-5-preview:free`, `gemini-3.6-flash:free`, `minimax-m3.1-flash:free`) | `29` fixed-price traps (`flux.2-pro`, `gpt-image-2.5`, etc.) + all paid/offline/consent-blocked models |
| **`groq`** | Connected (`GroqAdapter`) | `200 OK` (`11` models) | **`0`** (connected, zero enabled models) | All `11/11` models (`8` non-zero paid prices + `3` `pricing: null` including `whisper-large-v3` & `whisper-large-v3-turbo`) |

---

## 2. Active Live-Verified Free Models Registry Table

| Composite Key `(provider_id, model_id)` | Input / Output USD | Live Inference Proof (`2026-12-06`) | Latency | Special Policy / Consent Requirements |
| --- | --- | --- | --- | --- |
| `(google_ai_studio, gemini-3.5-flash-lite)` | `$0 / $0` (unbilled Free Tier) | `HTTP 200`, `reply="OK"`, `9` tok | `1,321 ms` | Unbilled AI Studio project + `google_ai_studio_free_tier_disclosure` consent |
| `(google_ai_studio, gemini-flash-lite-latest)` | `$0 / $0` (unbilled Free Tier) | `HTTP 200`, `reply="OK"`, `9` tok | `960 ms` | Unbilled AI Studio project + `google_ai_studio_free_tier_disclosure` consent |
| `(openrouter, liquid/lfm-3-1.7b:free)` | `$0 / $0` (`usage.cost = 0`) | `HTTP 200`, `reply="OK"`, `76` tok | `1,105 ms` | `:free` shared rate-limit pool (`20 RPM / 50 RPD`) |
| `(unorouter, mimo-v2.6-flash:free)` | `$0 / $0` (`is_free=true, !is_fixed_price`) | `HTTP 200`, `reply="OK"`, `31` tok | `622 ms` | UnoRouter free pool (~1 RPM, hard zero-cost reset) |
| `(unorouter, step-5-preview:free)` | `$0 / $0` (`is_free=true, uptime=100%`) | `HTTP 200`, `reply="OK"`, `52` tok | `1,719 ms` | UnoRouter free pool (~1 RPM, hard zero-cost reset) |
| `(unorouter, gemini-3.6-flash:free)` | `$0 / $0` (`is_free=true, uptime=100%`) | `HTTP 200`, `reply="OK"`, `8` tok | `3,444 ms` | UnoRouter free pool (~1 RPM, hard zero-cost reset) |
| `(unorouter, minimax-m3.1-flash:free)` | `$0 / $0` (`is_free=true, !is_fixed_price`) | `HTTP 200`, `reply="OK"`, `201` tok | `14,971 ms` | UnoRouter free pool (~1 RPM, hard zero-cost reset) |
