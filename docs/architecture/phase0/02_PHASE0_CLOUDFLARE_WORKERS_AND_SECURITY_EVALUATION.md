# Phase 0 Report 02 — Cloudflare Workers Documented Feasibility & Android Play Integrity / Keystore Security Design

- **Date:** `2026-12-06` (Revision 3 — Keystore Security-Level Verification Added for Phase 3)
- **Target Platform:** **Android Only** (`com.flashcardquiz.flashcard_quiz_app`). Zero production backend code deployed or tested in Phase 0.

---

## Correction History (Audit Trail)

| Prior Claim (Rev 1) | Issue Identified in Audit | Corrected Status (Rev 2) |
|---|---|---|
| Marked Cloudflare Workers + D1/KV as **`VALIDATED`**. | No live Cloudflare Worker, D1 database, KV namespace, or SSE load test was deployed or executed in Phase 0. | Changed status to **`DOCUMENTED FEASIBILITY ONLY (Operational Validation Pending Phase 3)`**; explicitly separated documented limits from executed experiments (`0` executed). |
| Omitted D1 concurrency/race-condition and write-budget tests from Phase 3 acceptance criteria. | Per-install rate limiting on D1 requires atomic SQL updates and concurrency testing to prevent quota bypass or D1 daily write exhaustion. | Added mandatory Phase 3 tests: **D1 atomic quota updates, concurrent burst race-condition tests, and daily write-budget exhaustion tests**. |
| Example Play Integrity snippet checked `MEETS_BASIC_INTEGRITY` without separating it from `MEETS_DEVICE_INTEGRITY` or clarifying `PLAY_RECOGNIZED`. | `MEETS_BASIC_INTEGRITY` allows emulators/unlocked devices and is **not** equivalent to `MEETS_DEVICE_INTEGRITY`. | Defined strict verdict policy: Production requires **`PLAY_RECOGNIZED`** + **`MEETS_DEVICE_INTEGRITY`**; `MEETS_BASIC_INTEGRITY` alone is rejected in production. |
| Implied `flutter_secure_storage` generates non-exportable asymmetric keys in Android Keystore. | `flutter_secure_storage` only encrypts/stores key-value strings; it does **not** generate hardware-backed asymmetric keypairs or sign request nonces. | Specified exact native Android Kotlin `MethodChannel` implementation using `KeyPairGenerator("EC", "AndroidKeyStore")`, `KeyGenParameterSpec`, `StrongBox/TEE`, and `Signature("SHA256withECDSA")`. |
| Rev 3 Keystore Security Level Clarification | Did not require explicit runtime inspection of actual key security level (`StrongBox` vs `TEE` vs `Software`). | Added mandatory Phase 3 requirement to verify actual key security level via `KeyInfo.getSecurityLevel()` (API `>= 31`) / `KeyInfo.isInsideSecureHardware()` (API `24–30`) or Android Key Attestation before claiming hardware-backed protection (Phase 3 requirement, NOT a Phase 1 blocker). |

---

## 1. Cloudflare Workers + D1 + KV — Documented Feasibility vs. Executed Experiments

- **Executed Live Experiments in Phase 0:** **`NONE (0)`** — no Cloudflare account, Wrangler deployment, D1 database, or live load test was run.
- **Overall Phase 0 Status:** **`DOCUMENTED FEASIBILITY ONLY — OPERATIONAL VALIDATION PENDING PHASE 3`**.

| Component | Documented Platform Limits (Official Docs) | Architectural Implication | Operational Validation Status |
|---|---|---|---|
| **Workers Compute** | `100,000` req/day; **`10 ms` CPU time** per invocation; `128 MB` RAM; `50` subrequests; `6` concurrent outgoing connections | I/O wait (`fetch()`, D1 queries) does not count toward `10 ms` CPU. Feasible for a thin proxy only if synchronous JSON/crypto parsing stays minimal. | **Pending Phase 3** |
| **SSE Streaming** | Native Web Standard `ReadableStream` passthrough | Documented as supported without burning CPU during upstream wait; must avoid full-body buffering. | **Pending Phase 3** |
| **Workers KV** | `100,000` reads/day; **ONLY `1,000` writes/day**; `1 GB` storage | **Architecture Constraint:** KV MUST NOT be used for per-request rate limiting or usage logs. Restrict KV strictly to read-heavy caches (`provider_models`, OAuth access token cache). | **Documented Constraint** |
| **Cloudflare D1** | `5,000,000` rows read/day; **`100,000` rows written/day**; `500 MB`/DB; `50` queries/invocation | Candidate store for per-install quotas and `gateway_usage_logs`. Requires atomic SQL conditional updates (`UPDATE quotas SET used = used + ? WHERE install_id = ? AND used + ? <= limit`). | **Pending Phase 3** |
| **Durable Objects** | Paid Plan Only | Unavailable on Free Tier. | **Excluded on Free Tier** |

### Mandatory Phase 3 Operational Acceptance Criteria for Cloudflare Gateway
1. **D1 Atomic Quota Update Test:** Verify conditional `UPDATE` prevents negative/over-limit token consumption.
2. **Concurrency & Race-Condition Test:** Fire parallel burst requests for the same `install_id` right at the quota boundary and verify zero quota overshoot.
3. **D1 Write-Budget Accounting Test:** Measure exact D1 rows written per request (target `<= 2` writes/request so `100k` writes/day supports `>= 50k` daily requests).
4. **Live SSE Streaming & CPU Limit Test:** Stream long Arabic/English completions (`> 2,000` tokens) without triggering Worker `1102` CPU limit errors.
5. **Unverified Operational Risk — Large Audio Multipart Streaming:** Forwarding multi-megabyte audio files (`up to 25 MB`) through a `10 ms` CPU / `128 MB` RAM Worker remains an **UNVERIFIED OPERATIONAL RISK**. Must test pure `request.body` passthrough streaming in Phase 3; retain **Cloud Run** as fallback strictly for the audio endpoint if Worker limits are breached.

---

## 2. Android-Only Security Model: Play Integrity Verdicts & Native Android Keystore

### 2.1 Exact Google Play Integrity API Verdict Policy (`com.flashcardquiz.flashcard_quiz_app`)
Server-side decoding uses Google's official REST endpoint (`POST https://playintegrity.googleapis.com/v1/com.flashcardquiz.flashcard_quiz_app:decodeIntegrityToken`) with Web Crypto OAuth2 (`web-auth-library`).

| Verdict Field | Production Accepted Value | Rejected in Production | Role & Security Meaning |
|---|---|---|---|
| `requestDetails.requestPackageName` | Exact match: `com.flashcardquiz.flashcard_quiz_app` | Any mismatch | Prevents tokens from another app being replayed against our Gateway. |
| `requestDetails.nonce` | Exact match to server-issued challenge bound to `install_public_key_sha256` | Missing, reused, or mismatched | Prevents replay attacks and binds device integrity to this install's hardware keypair. |
| `requestDetails.timestampMillis` | Fresh within `<= 120 seconds` | Stale / future timestamps | Blocks captured token reuse. |
| `appIntegrity.appRecognitionVerdict` | **`PLAY_RECOGNIZED`** | `UNRECOGNIZED_VERSION`, `UNEVALUATED` | Proves the APK/AAB binary and signing certificate match the official Google Play release. *(Note: `UNRECOGNIZED_VERSION` is permitted ONLY on an isolated non-production Staging Worker for debug builds, never Production).* |
| `deviceIntegrity.deviceRecognitionVerdict` | Must contain **`MEETS_DEVICE_INTEGRITY`** *(or stronger: `MEETS_STRONG_INTEGRITY`)* | **`MEETS_BASIC_INTEGRITY` alone** or empty list | **`MEETS_BASIC_INTEGRITY` is NOT equivalent to `MEETS_DEVICE_INTEGRITY`.** `MEETS_BASIC_INTEGRITY` can pass on rooted/unlocked/emulated environments, whereas `MEETS_DEVICE_INTEGRITY` verifies a certified Android device passing Play Protect system integrity checks. |
| `accountDetails.appLicensingVerdict` | Informational (`LICENSED` expected for Play installs; optional enforcement) | — | Optional secondary signal. |

### 2.2 Native Android Keystore Implementation (Why `flutter_secure_storage` Alone Is Insufficient)

> **Architectural Clarification:** `flutter_secure_storage` is strictly an encrypted key-value storage wrapper (caching the Short-Lived Gateway JWT and metadata). It does **NOT** generate non-exportable asymmetric signing keys or perform hardware-backed request signing.

To implement non-exportable asymmetric install keys and per-request nonce signing (`Proof-of-Possession`), Phase 3 will include a minimal **Android-Only Kotlin `MethodChannel`** (`com.flashcardquiz.flashcard_quiz_app/attestation_keystore`) using standard Android SDK APIs (`minSdk 24` compatible):
1. **Keypair Generation (Non-Exportable Hardware/TEE):**
   - `KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore")`
   - `KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_SIGN)`
     - `.setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))` (`P-256` / `ES256`)
     - `.setDigests(KeyProperties.DIGEST_SHA256)`
     - On API `>= 28`: attempt `.setIsStrongBoxBacked(true)` with explicit catch on `StrongBoxUnavailableException` falling back to standard TEE-backed `AndroidKeyStore`.
   - Public key exported in SPKI/DER format (`keyPair.public.encoded`) to register with the Gateway during Play Integrity attestation; **private key material is hardware-bound and non-exportable**.
2. **Per-Request Nonce Signing:**
   - `Signature.getInstance("SHA256withECDSA")` initialized with `keyStore.getKey(KEY_ALIAS, null) as PrivateKey` signs `sha256(method + path + timestamp + nonce + body_hash)`.
   - Gateway verifies the signature against the registered `install_public_key` using Web Crypto `crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, ...)` alongside the Short-Lived JWT (`15–30 min` TTL cached in `flutter_secure_storage`).
3. **Mandatory Phase 3 Key Security-Level Verification (`Not a Phase 1 Blocker`):**
   - **Never claim hardware-backed protection unless verified at runtime.**
   - After key generation, the native Kotlin layer MUST query the actual backing security level via `KeyFactory.getInstance(key.algorithm, "AndroidKeyStore").getKeySpec(privateKey, KeyInfo::class.java)`:
     - **Android API `>= 31`:** Inspect `keyInfo.securityLevel` and classify explicitly as **`StrongBox-backed`** (`SECURITY_LEVEL_STRONGBOX`), **`TEE-backed`** (`SECURITY_LEVEL_TRUSTED_ENVIRONMENT` / `SECURITY_LEVEL_UNKNOWN_SECURE`), or **`Software-backed`** (`SECURITY_LEVEL_SOFTWARE`).
     - **Android API `24–30`:** Inspect `keyInfo.isInsideSecureHardware` (and optionally request an Android Key Attestation certificate chain via `setAttestationChallenge(...)` for server-side verification).
   - Expose the verified security level (`strongbox | tee | software`) to telemetry/diagnostics and enforce explicit Gateway policy for software-backed fallbacks during Phase 3 security testing.
