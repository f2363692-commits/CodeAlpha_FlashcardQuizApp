# PHASE 0 FINAL EVIDENCE GAP AND PHASE 1 READINESS REPORT

- **Date:** `2026-12-06`
- **Audit Scope:** Strict evidence-by-evidence audit of every Phase 0 claim across SQLite, Vector Search, Cloudflare Workers, AI Providers (`Google AI Studio`, `OpenRouter`, `Groq`, `UnoRouter`), Android Play Integrity / Keystore, OCR, Embeddings, and Phase 1 Readiness.
- **Target Platform:** **Android Only** (`Windows` = dev/internal testing only).
- **Modification Audit:** Zero edits to `mobile/` production code, `pubspec.yaml`, database migrations, or backend deployments. Zero API keys stored or exposed.

---

## 1. Complete Claim-by-Claim Evidence & Gap Ledger

| ID | Claim / Component | Actual Evidence Observed | Actual Status | Remaining Verification Requirement & Target Phase |
|---|---|---|---|---|
| **E-01** | **Windows SQLite `FTS5` + `bm25()` + `WAL`** | Executed isolated Dart probe (`scratch/phase0/probe_fts5_windows.dart`) on Windows `sqlite3 3.51.0`: `WINDOWS_ENABLE_FTS5=1`, English & Arabic `MATCH` + `bm25()` succeeded, `PRAGMA journal_mode = WAL -> wal`. | **`COMPLETED (Windows Dev/Test Only)`** | None for Windows dev/test. |
| **E-02** | **Android SQLite `FTS5` + `WAL` Runtime** | Static ASCII inspection of `arm64-v8a/libsqlite3.so` (`1,526,536` bytes) in `app-debug.apk` found `ENABLE_FTS5=True` and `bm25=True`. **Zero Android runtime SQL queries executed.** | **`PARTIALLY COMPLETED (Android Runtime PENDING)`** | Execute live Android runtime test (`SM-S928B`) running `sqlite_compileoption_used('ENABLE_FTS5')`, Arabic/English `FTS5` + `bm25()`, and `PRAGMA journal_mode = WAL` in **Phase 1**. |
| **E-03** | **Bilingual Lexical Parity (`FTS5` vs `DartBm25TableLexicalEngine`)** | Executed isolated 5-document synthetic Arabic/English/Mixed test on **Windows only** (`5/5` Top-1 parity). | **`PARTIALLY COMPLETED (Windows Synthetic Only)`** | Run full corpus parity tests on both Windows and physical Android hardware in **Phase 2**. |
| **E-04** | **Pure Dart Float32 Vector Scan Benchmark (`Windows Host`)** | Measured raw in-memory `Float32List` dot-product on Windows CPU (`10,000` vectors): `15 ms` (`768d`), `28 ms` (`1536d`), `58 ms` (`3072d`). **Does NOT measure Android CPU, SQLite BLOB I/O, decoding, or RAM/GC.** | **`PARTIALLY COMPLETED (Windows Math Micro-Benchmark Only)`** | Measure end-to-end SQLite BLOB retrieval + decoding + Isolate transfer + peak RAM + scan latency on physical Android ARM64 hardware in **Phase 6**. |
| **E-05** | **Cloudflare Workers + D1 + KV + SSE Feasibility** | Official documentation review only (`10 ms` CPU, `100k req/day`, KV `1,000 writes/day`, D1 `100k rows written/day`, `ReadableStream` SSE). **Zero live Workers or D1/KV deployments executed.** | **`DOCUMENTED FEASIBILITY ONLY (Operational Validation PENDING)`** | Deploy staging Worker in **Phase 3** and pass: (1) D1 atomic quota update test, (2) concurrent burst race-condition test, (3) D1 write-budget accounting test, (4) live SSE streaming under `10 ms` CPU, (5) large audio passthrough streaming test (unverified operational risk; Cloud Run fallback retained). |
| **E-06** | **Google Play Integrity Verdicts & Native Android Keystore** | Official REST docs (`:decodeIntegrityToken` via Web Crypto) and Android SDK specs verified. Clarified **`PLAY_RECOGNIZED` + `MEETS_DEVICE_INTEGRITY`** required in production (`MEETS_BASIC_INTEGRITY` alone rejected), **`Kotlin MethodChannel` (`AndroidKeyStore` EC P-256 / StrongBox-TEE + `SHA256withECDSA`)** required because `flutter_secure_storage` alone does not generate/sign with non-exportable asymmetric keys, and **Phase 3 mandatory runtime verification of actual key security level** (`StrongBox` vs `TEE` vs `Software` via `KeyInfo.getSecurityLevel()` / `isInsideSecureHardware()` / Key Attestation; never claim hardware-backed protection without verification). | **`DESIGN COMPLETE / RUNTIME DEFERRED (Not a Phase 1 Blocker)`** | Implement Kotlin `MethodChannel`, runtime key security-level verification, and live Play Integrity staging/production verification on physical Android device (`SM-S928B`) in **Phase 3** (production verdict also requires Release Keystore + Play Console linkage). |
| **E-07** | **Google AI Studio (Gemini) Free Tier** | Official documentation verified: project-level dynamic `RPM/TPM/RPD`, no billing attached = Free Tier; **Free Tier prompts/responses may be reviewed by humans & used by Google to improve products**. Zero live API calls run. | **`DOCUMENTED ONLY (Live Verification PENDING)`** | Verify actual dashboard quotas, free model IDs, and mandatory Privacy Consent Gate 1 disclosure in **Phase 3**. |
| **E-08** | **OpenRouter Free Tier (`:free`)** | Official documentation verified: `20 RPM`, `50 RPD` (`< $10` lifetime credits) or `1,000 RPD` (`>= $10` lifetime credits). Direct fetch from workstation blocked by local SSL/proxy error. | **`DOCUMENTED ONLY (Live Catalog PENDING)`** | Fetch live `/api/v1/models` from Cloudflare Workers staging edge and verify `pricing == "0"` allowlist in **Phase 3**. |
| **E-09** | **Groq Whisper (`whisper-large-v3` / `turbo`) & LLMs** | Published paid pricing exists (`$0.111/hr` & `$0.04/hr`, `100 MB` max); secondary/console docs mention Free Plan limits (`20 RPM`, `2,000 RPD`, `25 MB` max, `28,800 ASD`). Rate limits alone do not prove free eligibility across accounts. | **`UNVERIFIED FOR STRICT FREE-MODE USE`** | Prove `$0` free-tier eligibility on an unbilled Groq account (zero credit card attached) via isolated live test before enabling in Free Mode (**Phase 3 / Phase 5**). |
| **E-10** | **UnoRouter (`UnoRouterAdapter`)** | Only third-party summaries seen; **no official documentation or live API call verified**. Previous `~1 RPM` figure removed as an architectural fact. | **`UNVERIFIED (Contract, Free Models, Pricing, Limits & Streaming ALL UNVERIFIED)`** | Obtain official UnoRouter docs + execute isolated live verification of endpoints, `:free` pricing, limits, and SSE before production integration (**Phase 3**). |
| **E-11** | **Arabic + English OCR (`ML Kit` vs `Tesseract` vs `Gemini Vision`)** | Confirmed via docs: `google_mlkit_text_recognition` does **NOT** support Arabic on-device; `Tesseract tessdata_fast` (`ara.traineddata`) is `~1.4–1.5 MB`. **Zero empirical `CER/WER` tests executed.** | **`DEFERRED TO PHASE 5`** | Execute real Android benchmark (`CER`, `WER`, latency, APK impact) on bilingual Arabic/English/Mixed textbook scans before choosing OCR engine (**Phase 5**). |
| **E-12** | **Gemini Embeddings & Manual L2 Normalization** | Docs describe `gemini-embedding-001` MRL (`128..3072`) and mention truncated dimensions (`768/1536`) are not auto-normalized. **Zero live API vectors inspected.** | **`DEFERRED TO PHASE 6 (L2 Rule = HYPOTHESIS)`** | Inspect live API responses to log exact returned `dimensions` and empirical Euclidean L2 norm `‖v‖₂`, plus run AR/EN `Recall@5` & `MRR@10` benchmarks before finalizing `active_space_id` and normalization rule (**Phase 6**). |
| **E-13** | **AppShell Navigation Access (`Decks`, `Statistics`, `Settings`)** | 5 primary sections approved (`Flashcards`, `AI Generator`, `Study Assistant`, `Interactive Quiz`, `AI Chat`); exact UI access pattern for `Decks`, `Statistics`, and `Settings` remains unresolved until `AppShell` implementation stage. | **`UNRESOLVED — DEFERRED TO APPSHELL STAGE (Not a Phase 1 Blocker)`** | Owner confirms preferred UI access pattern before `AppShell` implementation stage; does **not** block Phase 1 local DB or extraction work. |

---

## 2. Phase 1 Readiness Assessment & Strict Scope Gate

### Why Phase 1 Can Proceed Safely Despite Pending Cloud / OCR / Embeddings Verifications
Every `UNVERIFIED` or `DEFERRED` item above (`E-05` through `E-12`) belongs strictly to **Phase 3 (Gateway & Providers)**, **Phase 5 (OCR & STT)**, or **Phase 6 (Embeddings & RAG)**.

**Phase 1 is 100% local, offline-first, and self-contained:**
1. **Included in Phase 1:**
   - `AppDatabase` migration `v2 -> v3` + `PRAGMA journal_mode = WAL` + **live Android runtime verification of `FTS5` and `WAL` on `SM-S928B` (`E-02`)**.
   - Local schema tables: `documents`, `document_sections`, `document_chunks`, `document_unit_reports`, `flashcard_metadata`, `card_source_links`, `privacy_consents`.
   - Update `SyncDiagnosticsRepository.clearAllLocalData()` to include all new tables and `documents/` storage.
   - `DocumentStorageService` (SHA-256 deduplication, app-private `documents/originals/`, `.aac` audio storage support) while keeping `MediaStorageService` unchanged.
   - `UnifiedExtractionPipeline` for local structural extraction (`TXT/MD`, `CSV`, `XLSX`, `DOCX`, `PPTX + Speaker Notes`, `Digital PDF`) in background `Isolates`, preserving **100% of original extractable text**, enforcing **`Zero Silent Drop`**, and passing **per-format Golden Corpus acceptance metrics** (`>= 99.5%` TXT/MD/CSV/XLSX, `>= 99.0%` DOCX/PPTX/Digital PDF + `100%` speaker notes & scanned/corrupt page warning logging).
2. **Explicitly Excluded from Phase 1:**
   - No OCR engine selection or OCR plugin installation.
   - No live AI provider integration or API keys.
   - No Embeddings model selection or vector indexing.
   - No Cloudflare Workers Gateway creation or deployment.

### Readiness Verdict
- **Phase 0 Documentation & Evidence Audit:** **COMPLETE (Audited & Corrected)**.
- **Phase 1 Go/No-Go Status:** **READY FOR EXPLICIT OWNER APPROVAL** under the strict local-only Phase 1 scope above.

**STOPPED — No edits made to `mobile/` and Phase 1 has NOT started. Awaiting explicit approval.**
