# PHASE 1 FINAL ACCEPTANCE CRITERIA & READINESS VERDICT

- **Date:** `2026-12-06`
- **Target Platform:** **Android Only** (`Windows` strictly for local development and internal automated tests).
- **Authorization Status:** **NOT STARTED** — Documentation baseline awaiting explicit owner approval.

---

## 1. Strict Phase 1 Scope Boundary

### 1.1 IN SCOPE (Phase 1 Only — 100% Local & Offline-First)
1. **`AppDatabase` Migration (`v2 -> v3`) & User Data Preservation:**
   - Safe additive migration preserving all existing user `Decks`, `Flashcards`, `CardMediaItems`, `FsrsStates`, `ReviewLogs`, `StudySessions`, `SyncOutbox`, `SyncCursors`, and `BackupRecords`.
   - New local tables: `documents`, `document_sections`, `document_chunks`, `document_unit_reports`, `flashcard_metadata`, `card_source_links`, `privacy_consents`.
2. **`WAL` Mode & Real Android Runtime `FTS5`/`WAL` Verification:**
   - Enable `PRAGMA journal_mode = WAL` in `AppDatabase.migration.beforeOpen`.
   - Execute **actual Android physical-device runtime verification** (on `SM-S928B` / `R5CWC4KJJ2F`) proving `sqlite_compileoption_used('ENABLE_FTS5') == 1`, Arabic/English `FTS5` + `bm25()` execution, and active `WAL` mode (resolving Gap `E-02`).
3. **`DocumentStorageService`:**
   - App-private file storage under `appDocuments/documents/originals/`, `SHA-256` deduplication (preventing redundant re-extraction of identical files), and support for document/image/audio ingestion formats including **`.aac`** (`MP3 / WAV / M4A / AAC / OGG`).
   - [`MediaStorageService`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/media/data/media_storage_service.dart) and existing flashcard attachment limits (`5 MB` image / `15 MB` audio) remain **untouched**.
4. **`SyncDiagnosticsRepository.clearAllLocalData()` Update:**
   - Transactional deletion of all legacy + new tables (child-before-parent under `PRAGMA foreign_keys = ON`) plus recursive deletion of `documents/`, `media/`, and `backups/` directories with zero orphaned rows or files.
5. **`UnifiedExtractionPipeline` (Local Structural Extraction Only):**
   - Background `Isolate` execution for `TXT / Markdown`, `CSV`, `XLSX`, `DOCX`, `PPTX` (including Speaker Notes), and `Digital PDF` (native text layer).
   - Preserves **100% of original extractable content** without any classical NLP pruning or pre-filtering.

### 1.2 EXPLICITLY OUT OF SCOPE (Excluded from Phase 1)
- **NO** OCR engine selection or OCR plugin integration *(Deferred to Phase 5)*.
- **NO** live AI provider integration or API keys *(Deferred to Phase 3)*.
- **NO** Embeddings model selection or vector indexing *(Deferred to Phase 6)*.
- **NO** Cloudflare Workers Gateway creation or deployment *(Deferred to Phase 3)*.
- **NO** `AppShell` navigation refactoring — the `Decks / Statistics / Settings` UI access pattern remains **unresolved until the `AppShell` stage** and **does NOT block Phase 1**.
- **NO** Android Keystore `KeyInfo.getSecurityLevel()` implementation — this is a **Phase 3** security requirement, **NOT a Phase 1 blocker**.

---

## 2. Extraction Acceptance Dimensions (Strict Definitions)

To eliminate ambiguity, Phase 1 evaluates four orthogonal properties independently:

1. **Extraction Recall:**
   - Percentage of reference tokens, cells, or speaker-note tokens recovered from **supported extractable units** compared against each fixture's Golden Ground-Truth JSON (after whitespace normalization only; original text content, Arabic diacritics, numbers, and punctuation remain preserved in `raw_text`).
2. **Structural Fidelity:**
   - Exactness of document structure: reading order (`LCS Order Score`), nested heading hierarchy (`H1..H6`), table row/column grid alignment, workbook sheet names/boundaries, speaker-note-to-slide binding, and exact `source_locator_json` (`page`, `slide`, `sheet`, `row`, `char_start`, `char_end`).
3. **Zero Silent Drop (`Accounting Invariant`):**
   - For every imported document:
     $$\text{total\_units} = N_{\text{extracted\_text}} + N_{\text{needs\_ocr}} + N_{\text{needs\_vision}} + N_{\text{intentionally\_empty}} + N_{\text{unsupported\_or\_failed}}$$
   - Every unit that cannot be extracted MUST have a persisted row in `document_unit_reports` preserving:
     - `unit_id` (UUID) & `unit_index` (exact page/slide/sheet/row number)
     - `unit_type` (`pdf_page`, `pptx_slide`, `pptx_notes`, `docx_section`, `xlsx_sheet`, etc.)
     - `source_locator_json`
     - `status` (`needs_ocr`, `needs_vision_ai`, `intentionally_empty`, `unsupported_or_failed`)
     - `warning_code` (e.g., `WARN_SCANNED_PAGE_NEEDS_OCR`, `WARN_ARABIC_FONT_GARBLE`, `WARN_EMBEDDED_VISUAL_NEEDS_VISION`, `WARN_UNIT_ENCRYPTED_OR_CORRUPT`, `WARN_FORMULA_NO_CACHED_VALUE`)
     - `error_detail` (human/diagnostic reason)
     - `is_recoverable` (`true` for OCR/Vision/user-password retry; `false` for truncated/corrupt binary streams)
4. **Explicitly Unsupported or Unrecoverable Content:**
   - Scanned raster PDF pages, embedded charts/images, encrypted/password-protected files, corrupted streams, and unsupported OLE objects are explicitly classified as non-extractable in Phase 1.
   - **Hard Rule:** **A warning MUST NEVER be treated as proof that content was successfully preserved.** Original content MUST be preserved wherever extraction is supported; warnings exist strictly to guarantee visibility and recoverability for content that Phase 1 local extractors cannot recover.

---

## 3. Measurement Granularity & Anti-Masking Rule

- **Enforcement Level:** Every metric below is enforced **PER INDIVIDUAL GOLDEN FILE (`Per-File`)** AND **PER LANGUAGE SLICE (`Arabic-only`, `English-only`, `Mixed AR+EN`)** within each format.
- **Anti-Masking Rule:** **Aggregate corpus averages are strictly forbidden from hiding any single-file failure.** If an English DOCX scores `100%` and an Arabic DOCX scores `94%` (average `97%`), the Phase 1 gate **FAILS**.

---

## 4. Per-Format Golden Corpus Acceptance Thresholds & Mandatory Test Cases

| Format | Extraction Recall (`Per-File`) | Structural Fidelity (`Per-File`) | Zero Silent Drop & Unsupported Handling | Mandatory Golden Test Fixtures |
|---|---|---|---|---|
| **`TXT / Markdown`** | `>= 99.5%` token recall (`raw_text` preserves original Arabic diacritics & punctuation) | **`100%`** nested heading levels (`#..######`) & list/paragraph order (`LCS >= 99.5%`) | `0` dropped lines/blocks; UTF-8 BOM & CRLF/LF normalized safely | 1) Arabic-only MD with nested headings (`H1`–`H4`) & Tashkeel.<br>2) English MD with code blocks & lists.<br>3) Mixed AR+EN TXT with RTL/LTR punctuation. |
| **`CSV`** | `>= 99.5%` cell value recall | **`100%`** exact row count, column count, & header-to-cell mapping | `0` dropped rows; malformed unclosed-quote rows logged with row index warning | 1) Quoted multiline fields (`"line1\nline2"`), embedded commas, escaped quotes (`""`).<br>2) UTF-8 BOM Arabic + English CSV. |
| **`XLSX`** | `>= 99.5%` non-empty cell recall | **`100%`** sheet count, sheet names, & header/row alignment | `0` dropped sheets/rows; formulas without cached values log `WARN_FORMULA_NO_CACHED_VALUE` while preserving formula expression string where supported | 1) Multi-sheet workbook (AR + EN sheets).<br>2) Cells containing formulas with cached values AND formulas without cached values. |
| **`DOCX`** | `>= 99.0%` paragraph, list, & table-cell token recall | `>= 99.0%` reading-order `LCS`; **`100%`** nested heading levels (`Heading 1`–`4`) & table grid alignment | `0` dropped paragraphs/tables; embedded images/charts flagged `WARN_EMBEDDED_VISUAL_NEEDS_VISION` | 1) Arabic DOCX with nested headings & RTL table.<br>2) English DOCX with multi-row table & bullet lists.<br>3) Mixed AR+EN DOCX with embedded chart. |
| **`PPTX`** | `>= 99.0%` slide body text token recall | **`100%`** `slide_index` locator accuracy; **`100%`** speaker notes (`ppt/notesSlides/*.xml`) extraction linked to parent slide | `0` dropped slides/notes; image-only slides flagged `WARN_SCANNED_PAGE_NEEDS_OCR` / `WARN_EMBEDDED_VISUAL_NEEDS_VISION` | 1) Bilingual AR+EN deck with slide titles, bullets, tables, & speaker notes.<br>2) Deck with image-only slide verifying warning logging. |
| **`Digital PDF`** | `>= 99.0%` token recall on supported native-text pages (per file: EN, AR, Mixed) | `>= 98.5%` page-ordered reading sequence (`LCS`) & **`100%`** exact 1-based `page` locator accuracy | **`100%`** accounting invariant across all pages; scanned, Arabic-garbled (`ToUnicode` CMap), encrypted, & damaged pages logged in `document_unit_reports` without crashing | 1) Clean English digital PDF (multi-page + headings/tables).<br>2) Clean Arabic digital PDF.<br>3) Hybrid PDF (digital text pages + scanned raster page).<br>4) Corrupted Arabic font encoding PDF -> `WARN_ARABIC_FONT_GARBLE`.<br>5) Password-protected & truncated/damaged PDF -> graceful `ExtractionException` / `WARN_UNIT_ENCRYPTED_OR_CORRUPT`. |

---

## 5. Database, Storage & Regression Acceptance Criteria (Phase 1)

1. **Migration Safety (`v2 -> v3`):** Open a real pre-populated `v2` SQLite database containing decks, flashcards, media rows, FSRS states, and review logs -> upgrade to `v3` -> assert `0%` row loss, `PRAGMA foreign_key_check` returns `0` violations, and all `52` existing automated tests continue passing (`0` regressions).
2. **Android Runtime `FTS5` & `WAL` Verification:** Run physical Android device check (`SM-S928B`) proving `PRAGMA journal_mode` == `wal`, `sqlite_compileoption_used('ENABLE_FTS5') == 1`, and successful Arabic + English `FTS5` `MATCH` + `bm25()`.
3. **Deduplication & Retention:** Importing the exact same file twice computes identical `SHA-256` and avoids duplicate extraction/storage; deleting a document cascades sections/chunks/unit-reports and disk file while preserving approved `flashcards` and `card_source_links` snapshots (`ON DELETE SET NULL`).
4. **`clearAllLocalData()` Completeness:** Executing `clearAllLocalData()` empties every legacy + new SQLite table (`0` rows) and removes `documents/`, `media/`, and `backups/` directories cleanly.
5. **Static Analysis & Isolate Offloading:** `flutter analyze --no-pub` passes with `0` issues; extraction runs inside background `Isolate` without blocking the main UI thread.

---

## 6. Final Phase 1 Readiness Verdict & Remaining Risks

### Readiness Verdict: **`READY FOR OWNER APPROVAL TO START PHASE 1`**
All Phase 0 documentation integrity defects are resolved (`0` broken Markdown tables, `0` broken links, clear evidence boundaries, explicit per-file/per-format Phase 1 acceptance contract).

### Remaining Risks (Tracked Transparently — Non-Blocking for Phase 1 Except Item 1)

| Risk | Severity | Blocking Phase 1? | Tracking Phase & Mitigation |
|---|---|---|---|
| **1. Android Runtime `FTS5` / `WAL` Behavior** | Medium | **Verified inside Phase 1** | Executed on physical `SM-S928B` as a mandatory Phase 1 gate; portable `DartBm25TableLexicalEngine` fallback exists if `FTS5` ever fails. |
| **2. Arabic PDF Extraction Quality (Ligatures / RTL Order / CMap)** | High | **Addressed inside Phase 1** | Mitigated via Arabic Golden PDF fixtures, `WARN_ARABIC_FONT_GARBLE` detection, and escalating garbled/scanned pages to `needs_ocr` (Phase 5). |
| **3. Cloudflare Workers Operational Limits (`10 ms` CPU, D1 Concurrency, Large Audio Streaming)** | Medium–High | **No (Phase 3)** | Deferred to Phase 3 live staging tests (D1 atomic quota + race-condition + write-budget + SSE + audio streaming; Cloud Run fallback retained). |
| **4. Unverified Free-Mode Providers (`Groq Whisper`, `UnoRouter`) & Live `OpenRouter`/`Gemini` Quotas** | High | **No (Phase 3 / 5)** | Marked `UNVERIFIED`; strictly excluded from Phase 1 and gated behind isolated live unbilled-account tests before enabling in Free Mode. |
| **5. Android Keystore Security-Level Verification (`StrongBox` / `TEE` / `Software`) & Play Integrity Release Keystore** | Medium–High | **No (Phase 3)** | Mandatory Phase 3 `KeyInfo.getSecurityLevel()` / Key Attestation verification; Release Keystore remains required before Play Store production. |
| **6. Bilingual `OCR` (`Tesseract` vs `Gemini Vision`) & `Embeddings` (`dim`, `‖v‖₂` Hypothesis, Android BLOB Performance)** | Medium | **No (Phase 5 / 6)** | Deferred to Phase 5 & Phase 6 live bilingual benchmarks on physical Android hardware. |
| **7. `AppShell` UI Access Pattern (`Decks / Statistics / Settings`)** | Low | **No (`AppShell` stage)** | Remains unresolved until `AppShell` implementation stage; does not affect Phase 1 local DB or extraction work. |

**STOPPED — Awaiting explicit owner approval before beginning Phase 1 implementation.**
