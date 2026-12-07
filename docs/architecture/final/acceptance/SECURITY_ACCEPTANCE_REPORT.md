# Security & Production Acceptance Report

**Audit Date:** 2026-12-07 (AST)  
**Production Gateway:** `https://flashcardquiz.dpdns.org` (Worker Version `6fd3d841-454e-4b36-bed1-aa2496edc328`)  
**Policy:** `ENVIRONMENT=production`, `GATEWAY_MODE=FREE_ONLY_MODE`, `ATTESTATION_MODE=DIRECT_APK`

---

## Security Audit Matrix

| Test ID | Check | Result | Timestamp | Actual Evidence |
|---|---|---|---|---|
| **SEC-01** | `/health` reports Production & `FREE_ONLY_MODE` | **PASS** | 2026-12-07 06:44 AST | `GET https://flashcardquiz.dpdns.org/health` → `HTTP 200`, `{"status":"ok","environment":"production","mode":"FREE_ONLY_MODE",...}` |
| **SEC-02** | `/v1/models` exposes only `$0` / approved catalog (no paid models) | **PASS** | 2026-12-07 06:44 AST | `GET /v1/models` → `HTTP 200`, `total=16`, `paid_enabled=0`. Note: 3 Groq entries appear in catalog metadata with unverified pricing and are rejected by `FreeOnlyGuard` at runtime (`403 MODEL_UNVERIFIED`). |
| **SEC-03** | Paid models rejected (no paid fallback) | **PASS** | 2026-12-07 06:20 AST | `POST /v1/ai/complete` with `openrouter:openai/gpt-4o` → `HTTP 400 MODEL_NOT_REGISTERED`. |
| **SEC-04** | Unknown / unverified pricing models rejected | **PASS** | 2026-12-07 04:15 AST | `groq:llama-3.3-70b-versatile` → `HTTP 403 MODEL_UNVERIFIED` (and verified in Vitest `14/14`). |
| **SEC-05** | Staging routes blocked in Production | **PASS** | 2026-12-07 06:44 AST | `POST /v1/staging/verify-providers` → `HTTP 404 NOT_FOUND`; `POST /v1/staging/stream-passthrough-probe` → `HTTP 404 NOT_FOUND`. |
| **SEC-06** | Hardware-backed StrongBox device enrollment (`DIRECT_APK`) | **PASS** | 2026-12-07 06:44 AST | D1 `installs` row for `SM-S928B`: `install_id=99fa0cf6-d65e-417f-a167-b067549aa725`, `key_security_level=strongbox`, `app_recognition_verdict=DIRECT_APK_ENROLLED`. |
| **SEC-07** | Explicit Privacy Consent before cloud transmission | **PASS** | 2026-12-07 06:38 AST | Verified live on `SM-S928B`: `PrivacyConsentService` blocked outbound call until user tapped `أوافق` in explicit Privacy Consent dialog; server also requires `X-User-AI-Consent: granted`. |
| **SEC-08** | Zero embedded secrets in Release APK | **PASS** | 2026-12-07 06:47 AST | Full unpacked scan of `app-release.apk` for `AIzaSy`, `sk-or-v1-`, `gsk_`, `AQ.Ab8RN`, `JWT_SIGNING_SECRET`, `CLOUDFLARE_API_TOKEN` → **`0` hits**. |
| **SEC-09** | Zero API keys in device `logcat` / Gateway responses | **PASS** | 2026-12-07 06:44 AST | `adb logcat -d` secret pattern scan on `SM-S928B` → **`0` hits**; Cloudflare API secrets audit checked names only (5 encrypted `secret_text` bindings, zero values printed). |
| **SEC-10** | Zero leftover temporary test data in Production D1 | **FAIL (Non-Blocking)** | 2026-12-07 06:44 AST | Read-only D1 audit revealed legacy synthetic rows (`cust-strongbox-*`, `cust-tee-*`, and revoked `prod-verify-*`) in `installs`. Not deleted during audit per Rule 9. |
