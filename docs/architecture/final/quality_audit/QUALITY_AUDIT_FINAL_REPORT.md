# Quality Audit Final Report — Rendering & Extraction (Executive Summary)

**Project:** Flashcard Quiz App (`E:\Flashcard Quiz App`)  
**Audit Date:** 2026-12-08  
**Audit Mode:** **READ-ONLY AUDIT COMPLETED** (Zero source files, tests, DB schema, packages, or Gateway modified)

---

## 1. Issues Ranked by Severity

| Rank | Severity | Area | Summary |
|---|---|---|---|
| **1** | **CRITICAL** | Extraction Quality Gate (`WP-B`) | Garbled Arabic/ASCII mojibake PDFs & low-quality extractions with `<10% U+FFFD` pass `_isGarbledFontText` silently, receive green UI success messages, and flow directly into AI Generator, Hybrid RAG, Quiz, and Professor Mode. |
| **2** | **CRITICAL** | PDF Parsing Engine (`WP-B`) | Pure-Dart `DigitalPdfExtractor` misses `/ObjStm` streams, parent `/Resources`, nested `<<>>` dictionaries, `beginbfrange [...]` arrays, 2-byte `/Identity-H` glyphs, `Tm` spatial column order, RTL visual reversal, and uses an arbitrary `globalCmaps.first` fallback. Also zero `.pdf -> OCR` rasterization hook exists in `DocumentImportActions`. |
| **3** | **HIGH** | Arabic Presentation Forms Indexing (`WP-B`) | `TextPreprocessor` ignores/strips Arabic Presentation Forms (`U+FB50–U+FEFF`), causing clean-looking PDF text using Presentation Forms to vanish during lexical indexing (`DetectedLanguage.unknown`). |
| **4** | **HIGH** | Mixed AR/EN BiDi & Inline Code Rendering (`WP-A`) | `RichMarkdownMessage` lacks per-paragraph dominant script direction (`RTL`/`LTR`) and Unicode BiDi isolates; wrapping inline code in `WidgetSpan` breaks baseline alignment, parenthesized punctuation, and continuous text selection. |
| **5** | **HIGH** | RAG Truncated JSON Leak (`WP-A`) | On `allowUnformattedFallback: true`, broken/truncated JSON (`max_tokens` hit) in `HybridRagEngine._verifyAndBuildResponse` passes raw `{"abstained":false,"answer":...` strings directly to `RichMarkdownMessage`. |
| **6** | **MEDIUM-HIGH** | Markdown Tables, Nested Lists & Bold+Code (`WP-A`) | `_MarkdownTableView` renders raw unparsed `*` / `` ` `` inside cells and caps height at `68px`; nested list indents are flattened; nested bold+code (`**شرح `TLS`:**`) & adjacent tables/math fail parsing. |
| **7** | **MEDIUM-HIGH** | DOCX / PPTX / XLSX / Legacy Encodings (`WP-B`) | `<mc:AlternateContent>` duplicates text across `Choice` + `Fallback`; DOCX skips `<w:sdt>`, `numbering.xml`, localized headings (`عنوان 1`), & merged table cells; PPTX skips SmartArt XML; CSV/TXT fail on `CP1256`/UTF-16 Arabic; `StructureAwareChunker` marks `has_overlap_context: true` without prepending overlap text. |
| **8** | **MEDIUM** | BiDi Scrambling in Citations & No Equations (`WP-A`) | `ProfessorVerifiedCitationsBlock` mixes RTL labels, English filenames, and quotes in one unisolated `Text`; `$$...$$` math renders literal commands/delimiters. |

---

## 2. Proven Root Causes vs Hypotheses Requiring Sample Verification
- **Proven directly in code (`CONVERSATION_RENDERING_AUDIT.md`, `EXTRACTION_PIPELINE_AUDIT.md`, `ROOT_CAUSE_ANALYSIS.md`):**
  All 8 ranked issues above are **proven directly from source lines** in `rich_markdown_message.dart`, `hybrid_rag_engine.dart`, `professor_models.dart`, `digital_pdf_extractor.dart`, `text_preprocessor.dart`, `docx_extractor.dart`, `pptx_extractor.dart`, `xlsx_extractor.dart`, `csv_extractor.dart`, `txt_markdown_extractor.dart`, `structure_aware_chunker.dart`, `content_coverage_analyzer.dart`, and `document_import_actions.dart`.
- **Hypotheses needing real user fixture confirmation:**
  - Whether failing user `.docx` files stem specifically from legacy symbol Arabic fonts (`AXt` / non-Unicode encodings) or embedded un-OCR'd images (`WARN_EMBEDDED_VISUAL_NEEDS_VISION`), because standard Word `.docx` files save UTF-8 XML.
  - Exact distribution of visual-order RTL PDFs vs missing-ToUnicode PDFs across real user files (`test/fixtures/` currently lacks real multi-page Arabic binary PDFs/DOCXs).

---

## 3. Proposed Fixes & Execution Order (4 Phases)
1. **Phase 1 — Benchmark Corpus & Metrics Suite:** Add real anonymized AR/EN/Mixed PDF, DOCX, PPTX, XLSX, and CP1256 fixtures + quantitative evaluator suite (`WP-C`).
2. **Phase 2 — Extraction Quality Evaluator & Downstream Quarantine Gate:** Normalize Arabic Presentation Forms (`FB50–FEFF`), detect mojibake/detached/reversed text cleanly, block corrupted chunks from silently feeding RAG/Quiz/Generator/Professor Mode, and replace false-positive green import toasts cleanly (`ZERO` DB schema migration needed!).
3. **Phase 3 — Extractor Upgrades + Android `PdfRenderer -> HybridOcrService` Bridge:** Fix PDF `/ObjStm`/CMap/spatial `Tm`/Arabic `TJ` + DOCX/PPTX/XLSX/CP1256 bugs + wire `PdfRenderer` native page-to-PNG rasterization into `HybridOcrService` for scanned or garbled PDFs cleanly.
4. **Phase 4 — Conversation & Rich Markdown Renderer Overhaul:** Per-paragraph BiDi auto-direction, Unicode LRI/PDI isolated monospace `TextSpan`s inside `SelectionArea`, rich table cells with auto height, nested lists, bold+code + math formatting, BiDi citation isolation, and truncated-JSON recovery.

---

## 4. Required Tests & Verification Criteria
- All existing `113 / 113` Flutter tests + `15 / 15` Gateway tests MUST stay green (`0` regressions).
- New benchmark tests checking `Character Validity >= 0.98`, `Arabic Integrity >= 0.95`, `LCS Reading Order >= 0.90`, zero silent green acceptance on `ar_custom_font_garbled.pdf`, and quarantine verification across RAG/Quiz/Generator/Professor.
- New widget tests for `RichMarkdownMessage` covering AR-in-LTR, EN-in-RTL, parenthesized inline code (`(AES)`), nested `**تعريف `SQL`**`, multi-level lists, rich multi-line tables, truncated JSON recovery, and `SelectionArea` on `320px`/`360px` screens.

---

## 5. Estimated Change Scope
- **No DB Migration Needed (`v9` stays intact)** and **Zero Cloudflare Gateway Changes Needed**.
- **Estimated Modified/Added Code Files:** ~12 Dart files + ~1 tiny Android Kotlin `PdfRenderer` helper (~100 lines inside existing `MainActivity` or dedicated method channel handler) + 2–3 new test files + benchmark fixtures.
- **Protected Untouched Areas:** `FSRS-5`, `Backup`, `tables.dart`/`app_database.dart`, `gateway/`.

---

## 6. Decisions Requiring Your Approval Before Implementation
1. **PDF Architecture Choice (Phase 3):**
   - **Option A (Recommended — Zero Heavy External Dependencies, Offline + Native Android):** Upgrade our pure-Dart ISO-32000 PDF parser (`/ObjStm`, CMap arrays, `Tm` spatial ordering, Arabic Presentation-Form folding) **PLUS** add a tiny native Android `android.graphics.pdf.PdfRenderer` MethodChannel (`page -> PNG`) routing scanned or garbled pages directly to existing `HybridOcrService` (`FREE_ONLY_MODE` + Consent). Keeps APK size light and avoids new commercial/license dependencies.
   - **Option B (Third-party Dart PDF Package):** Evaluate adding an open-source Dart/Flutter PDFium FFI text extractor + renderer package (increases APK native `.so` binary size by ~15–25 MB per ABI, requires license & Android compatibility verification).
2. **Behavior When a PDF Is Low-Quality / Garbled While Offline (No Cloud Consent or No Internet):**
   - Quarantine low-confidence chunks with a clear UI warning banner + `"إعادة الاستخراج بـ OCR / Retry OCR"` action, blocking bad text from silent RAG/Quiz/Professor use (**Recommended**), rather than indexing unreadable gibberish silently.
3. **Math/Equations Rendering (`RichMarkdownMessage` Phase 4):**
   - Lightweight native Flutter styled equation blocks + Unicode math symbol rendering (`zero` WebView overhead, 100% offline/fast) (**Recommended**) vs adding a dedicated LaTeX widget library.

**Awaiting your explicit approval** (`Phase 1 → Phase 4` & choice on Decisions 1–3) before editing any code.

---

### Generated Deliverables (`docs/architecture/final/quality_audit/`)
1. `CONVERSATION_RENDERING_AUDIT.md`
2. `EXTRACTION_PIPELINE_AUDIT.md`
3. `EXTRACTION_BENCHMARK_PLAN.md`
4. `ROOT_CAUSE_ANALYSIS.md`
5. `QUALITY_FIX_IMPLEMENTATION_PLAN.md`
6. `QUALITY_AUDIT_FINAL_REPORT.md`
