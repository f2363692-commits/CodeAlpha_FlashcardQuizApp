# Phase 3 Test & Regression Report

- **Date:** `2026-12-06`
- **Verification Scope:** Cloudflare Workers Gateway (`tsc --noEmit` + `vitest run`), Flutter static analysis (`flutter analyze --no-pub`), Flutter full test suite (`82` tests), Android Debug APK build & binary secret scan, and physical Android (`SM-S928B`) live runtime verification.

---

## 1. Automated Verification Summary

| Suite | Command | Result |
| --- | --- | --- |
| Gateway TypeScript | `cd gateway && npm run typecheck` (`tsc --noEmit`) | **`0` errors (`PASS`)** |
| Gateway Operational & Security (`workerd` + D1 + KV) | `cd gateway && npm test` (`vitest run`) | **`10 / 10` passed (`0` failed, `0` skipped, `3.52s`)** |
| Flutter Static Analysis | `cd mobile && flutter analyze --no-pub` | **`No issues found!` (`7.1s`)** |
| Flutter Full Regression + Phase 3 Tests | `cd mobile && flutter test --no-pub --reporter compact` | **`82 / 82` passed (`52` baseline + `15` Phase 1 + `10` Phase 2 + `5` Phase 3; `0` failed, `0` skipped)** |
| Android Debug APK Build (Play Integrity + Kotlin Keystore) | `cd mobile && flutter build apk --debug --no-pub` | **Built cleanly (`77.5s`, `app-debug.apk`)** |
| Compiled APK Secret-Leakage Scan | PowerShell Zip/Latin1 scan (`319` entries) | **`0` API keys, `0` real private keys** (`1` benign Apache Tika MIME XML rule) |

---

## 2. Physical Android Device Regression Verification (`SM-S928B` / `R5CWC4KJJ2F`)

Executed after installing the Phase 3 `app-debug.apk` on `SM-S928B`:

1. **Phase 3 Hardware Security Probe (`ext.flashcard.verifyPhase3AndroidSecurity`):**
   - `keystore_info.key_security_level = "strongbox"`
   - `keystore_info.is_inside_secure_hardware = true`
   - `keystore_info.private_key_exportable = false`
   - `keystore_info.android_api_level = 37`
   - `ecdsa_signature_verified = true`, `ecdsa_tampered_rejected = true`
   - `play_integrity_invoked = true` (`error_code = -16 CLOUD_PROJECT_NUMBER_IS_INVALID` expected on unlinked sideloaded debug build)
   - `consent_blocked_before_grant = true`, `consent_allowed_after_grant = true`, `consent_blocked_after_revoke = true`
2. **Phase 1 & Phase 2 Regression Probe (`ext.flashcard.verifySqliteRuntime`):**
   - `sqlite_version = "3.52.0"`, `enable_fts5 = 1`, `fts5_bm25_parity_match = true`
   - `app_db_user_version = 4`, `app_db_journal_mode = "wal"`, `app_db_fk_violations = 0`
   - **Live User Data Preserved 100%:** `app_db_active_decks = 1`, `app_db_active_cards = 2` (zero data loss, zero FSRS-5 modification).
