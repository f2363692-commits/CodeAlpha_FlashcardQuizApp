# Gateway Connectivity Root-Cause Report — Release APK

**Date:** 2026-12-07 · **Device:** Samsung SM-S928B (`R5CWC4KJJ2F`), Wi-Fi "FAISAL", DNS `192.168.8.1` · **Installed build:** `app-release.apk` 1.0.0 (installed 04:37)

## Root cause (proven)
**DNS resolution failure.** The ISP DNS blocks every `*.workers.dev` name, so the app never gets an IP address for the gateway. Cloudflare, TLS, HTTP routing, JWT and enrollment are not involved, because the app never reaches them.

## 1. Gateway URL embedded in the Release APK
Extracted from `lib/arm64-v8a/libapp.so`:
`https://flashcard-ai-gateway-staging.faisal-flashcard-ai.workers.dev` (paths `/v1/auth/challenge`, `/v1/auth/attest`, `/v1/ai/complete`)

## 2. Layer-by-layer tests run from the phone (no VPN)
| Layer | Test | Result |
|---|---|---|
| DNS (gateway host) | `ping` / `curl https://<host>/health` | **FAIL**: `unknown host` / `curl: (6) Could not resolve host` |
| DNS (`workers.dev` apex) | `ping workers.dev` | **FAIL**: `unknown host` |
| DNS (control) | `ping cloudflare.com` | OK, resolves to `104.16.133.229` |
| TCP | `nc -z 104.21.32.1 443` | **OK** |
| TLS | `curl --resolve <host>:443:104.21.32.1` | **OK**: TLSv1.3, `CN=faisal-flashcard-ai.workers.dev`, issuer Let's Encrypt YE2, `ssl_verify=0` |
| HTTP | `GET /health` (DNS bypassed) | **OK**: HTTP 200, `FREE_ONLY_MODE`, google_ai_studio healthy, 0.28 s |
| Routing | `POST /v1/auth/challenge` with `{}` | **OK**: HTTP 400 `INVALID_CHALLENGE_REQUEST` (correct route, correct validation) |

## 3. Error classification
| Category | Verdict | Evidence |
|---|---|---|
| DNS resolution failure | **YES, root cause** | `Could not resolve host` on the phone's own resolver |
| TLS/certificate failure | No | Valid chain, `ssl_verify=0` |
| Connection timeout | No | TCP connect in 0.06 s; the DNS failure returns in about 0.07 s |
| HTTP 401/403 | No | No request ever reaches the gateway |
| JWT / Device Enrollment failure | No (never reached) | `/v1/auth/challenge` cannot be called without DNS |
| Endpoint/routing failure | No | Correct 200/400 responses when DNS is bypassed |

## 4. App-side evidence
- Reproduced in the installed app (Study Assistant tab, query "ما هو تعلم الاله"): the UI shows "تعذر الاتصال ببوابة الذكاء الاصطناعي السحابية المجانية حاليًا…".
- **logcat shows no Dart exception for the app PID.** In `ai_study_assistant_tab.dart:87` and `ai_chat_conversation_screen.dart:105`, every failure is swallowed by `catch (_)` with no logging. That includes DNS, TLS, 401/403, enrollment and consent errors. The real exception type therefore never appears in the logs, and all failures show the same message.
- The app uses `package:http` on the same Android system resolver as `curl`, so the swallowed exception is a `ClientException` wrapping `SocketException: Failed host lookup`. **This was inferred, not logged:** the client cannot log it until logging is added.

## 5. Comparison runs
| Run | Result |
|---|---|
| Default ISP DNS (no VPN) | **FAIL**: same message in the app |
| Private DNS `one.one.one.one` (temporary, then restored to `opportunistic`) | **FAIL**: DoT port 853 is blocked (`nc` timeout), so name resolution still fails |
| Plain DNS to `1.1.1.1` / `8.8.8.8` (UDP 53, from PC) | **FAIL**: timed out (the ISP blocks external resolvers) |
| DoH `https://1.1.1.1/dns-query` (from phone) | **FAIL**: connection timeout |
| **Real VPN** | **NOT EXECUTED**: no VPN app is active on the phone, and the agent cannot enable the owner's VPN. Owner action is needed. |

> Correction to earlier advice: setting Private DNS to `one.one.one.one` does **not** work on this network, because the ISP also blocks DoT on port 853.

## 6. Required fix
1. **Primary (required): bind a Custom Domain to the Worker.** Cloudflare Custom Domains resolve to Cloudflare edge IPs. TCP, TLS and HTTP to those IPs already work from this phone, and only the `workers.dev` name is blocked.
2. **Secondary (recommended, no auth/guard/model changes):** replace `catch (_)` with typed handling and logging. Show different messages for no-DNS/no-internet, timeout, auth/enrollment and quota, so future failures can be diagnosed from logcat.

## 7. Custom Domain plan (no purchase or paid action without approval)
1. **Owner decision:** use an existing domain (free to add to the Cloudflare Free plan), use a free delegatable domain (for example `eu.org`, which needs manual approval and can take days), or approve buying one (about $10/yr at Cloudflare Registrar, **requires explicit approval**).
2. Add the zone to Cloudflare (Free plan) and point the registrar NS to Cloudflare.
3. Workers & Pages → `flashcard-ai-gateway-staging` → Settings → Domains & Routes → Add Custom Domain → `api.<domain>`. DNS records and the TLS certificate are created automatically at no cost.
4. Verify from the phone **before rebuilding**: `curl https://api.<domain>/health` returns 200 on the "FAISAL" Wi-Fi with no VPN. Repeat on mobile data.
5. Rebuild the signed APK with `--dart-define=AI_GATEWAY_BASE_URL=https://api.<domain>`. Keep the same keystore, so the APK installs as an update.
6. Re-run in-app acceptance: Chat AR/EN, Generator, Study Assistant, offline→online.
