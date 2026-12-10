# WP-E: Phased Quality Fix Implementation Plan (Post-Approval Roadmap)

**Project:** Flashcard Quiz App (`E:\Flashcard Quiz App`)  
**Mode:** PLAN ONLY — Awaiting Explicit Approval Before Any Code Edit

---

## Phase 1: Extraction Quality Benchmark & Real Corpus Integration (Foundational Safety First)
- **Objective:** Establish ground-truth fixtures and quantitative quality tests (`Character Validity`, `Arabic Integrity`, `LCS Reading Order`, `Table Alignment`) before changing extractors so regressions are impossible.
- **Files to Create:**
  - `mobile/test/fixtures/extraction_benchmark/` (real sample fixtures + `expected.json`)
  - `mobile/test/unit/extraction_quality_benchmark_test.dart`
- **Action:** Collect/generate real anonymized PDF (AR/EN/Mixed/CustomFont/Scanned), DOCX (AR/EN/Lists/Merged Tables), PPTX, XLSX, and CP1256 CSV/TXT samples cleanly.

---

## Phase 2: Arabic Unicode & Quality Gate (`ExtractionQualityEvaluator` + Quarantine)
- **Objective:** Immediately stop unreadable/garbled text from being falsely marked `"extracted"` or polluting AI Generator, Hybrid RAG, Interactive Quiz, and Professor Mode.
- **Files to Modify / Add:**
  - Create `mobile/lib/features/extraction/data/extraction_quality_evaluator.dart` (scores character validity, Presentation-Form density, Arabic detached/reversed heuristics, mojibake density, symbol soup).
  - Modify `mobile/lib/features/nlp/domain/text_preprocessor.dart`: canonicalize Arabic Presentation Forms (`U+FB50–U+FDFF`, `U+FE70–U+FEFF` -> canonical `U+0621–U+064A`) in both `normalizeForSearch` and `_countScripts` while keeping `rawText` loss-free.
  - Modify `mobile/lib/features/knowledge_base/data/document_knowledge_repository.dart`: run quality evaluator on extracted chunks before indexing; downgrade garbled chunks (`extractionConfidence < 0.4`, trigger `needsOcr` unit status when PDF/visual); emit explicit `warningsJson`.
  - Modify `mobile/lib/features/knowledge_base/data/content_coverage_analyzer.dart`: expose `garbledChunkIds` & intrinsic quality score on `ContentCoverageReport`.
  - Modify `mobile/lib/features/rag/data/hybrid_rag_engine.dart`, `mobile/lib/features/ai_generator/data/ai_flashcard_generator_service.dart`, `mobile/lib/features/interactive_quiz/data/quiz_generation_service.dart`, and `mobile/lib/features/professor/data/professor_mode_service.dart`: exclude quarantined low-confidence garbled chunks (`extractionConfidence < 0.45`) and return explicit low-quality/needs-OCR disclosure.
  - Modify `mobile/lib/features/knowledge_base/presentation/document_import_actions.dart`: never show green `"extracted successfully"` toast when `extractionStatus != 'extracted'`; surface warning + retry OCR action.

---

## Phase 3: PDF, DOCX, PPTX, XLSX & Legacy Text Extractor Upgrades + PDF OCR Bridge
- **Objective:** Dramatically raise native Arabic & bilingual extraction accuracy and enable true OCR recovery on scanned or font-garbled PDF pages.
- **Files to Modify:**
  - `mobile/lib/features/extraction/data/digital_pdf_extractor.dart`:
    - Add `/ObjStm` decompression + balanced `<<...>>` dictionary parser + parent `/Pages /Resources` inheritance + Form XObject traversal.
    - Remove arbitrary `globalCmaps.values.first` cross-font CMap corruption.
    - Support `beginbfrange [...]` array mappings, multi-codepoint ligatures, UTF-16BE / 2-byte CID widths, Arabic Presentation-Form canonicalization, `(x, y)` `Tm`/`Td` spatial line/column reconstruction, and Arabic `TJ` kerning guard (no mid-word spacing on connected Arabic glyphs).
    - Expand `_isGarbledFontText` via `ExtractionQualityEvaluator`.
  - `mobile/android/app/src/main/...` + `mobile/lib/features/ocr_stt/data/hybrid_ocr_service.dart` & `document_import_actions.dart`:
    - Add lightweight Android native `PdfRenderer` MethodChannel rasterizer (`pageIndex -> PNG bytes`) so scanned/garbled PDF pages route seamlessly into existing `HybridOcrService` (`FREE_ONLY_MODE` + Privacy Consent!).
  - `mobile/lib/features/extraction/data/docx_extractor.dart`:
    - Filter `<mc:Fallback>` inside `<mc:AlternateContent>` (stop duplicate text), traverse `<w:sdt>` & `w:txbxContent`, parse `word/styles.xml` localized heading levels (`عنوان 1`, `outlineLvl`), resolve `word/numbering.xml` list prefixes, handle `w:gridSpan`/`w:vMerge` cleanly, and drop duplicate full `rows` bloat from `sourceLocatorJson`.
  - `mobile/lib/features/extraction/data/pptx_extractor.dart` & `xlsx_extractor.dart`:
    - Filter `<mc:Fallback>` in PPTX, extract `ppt/diagrams/data*.xml` SmartArt text cleanly, skip `<rPh>` phonetic runs in XLSX shared strings, detect banner headers cleanly.
  - `mobile/lib/features/extraction/data/csv_extractor.dart` & `txt_markdown_extractor.dart`:
    - Add safe UTF-16LE/BE & Windows-1256 (`CP1256`) decoding fallback for Arabic legacy CSV/TXT files.
  - `mobile/lib/features/nlp/domain/structure_aware_chunker.dart`:
    - Actually prepend computed `overlapPrefix` cleanly when emitting consecutive text chunks (or remove misleading `has_overlap_context` flag) and count CJK/Arabic/formula tokens reliably.

---

## Phase 4: Conversation & Rich Markdown Rendering Overhaul (`WP-A`)
- **Objective:** Crisp Arabic/English BiDi readability, intact tables, reliable bold/code/equation formatting, seamless selection, and zero raw JSON leakage.
- **Files to Modify:**
  - `mobile/lib/features/ai_chat/presentation/widgets/rich_markdown_message.dart`:
    - Wrap full message cleanly in `SelectionArea` using cohesive `Text.rich` blocks (preserving drag-selection across paragraphs/lists).
    - Per-block & per-line dominant script detection (`TextDirection.rtl` / `TextDirection.ltr`) independent of app locale.
    - Replace `WidgetSpan` inline code with monospace styled `TextSpan` wrapped in Unicode BiDi LRI/PDI isolates (`\u2066...\u2069`) so parentheses/colons and baseline alignment stay rock-solid in Arabic prose.
    - Upgrade inline parser for nested bold+code (`**تعريف `TLS`:**`), `_italic_`, links `[text](url)`, inline/block equations, horizontal rules `---`, and adjacent tables without blank lines.
    - Support multi-level indented nested lists cleanly with auto-width markers.
    - Render `_MarkdownTableView` cells using `_RichInlineText` with automatic multi-line row height (`dataRowMaxHeight: double.infinity`).
  - `mobile/lib/features/professor/domain/professor_models.dart` & `professor_mode_controls.dart`:
    - Wrap citation filename, locator badge, and quote cleanly in separate BiDi-isolated runs/widgets.
  - `mobile/lib/features/rag/data/hybrid_rag_engine.dart`:
    - Add `_recoverTruncatedJsonAnswer()` guard before raw fallback in `_verifyAndBuildResponse` so broken/truncated JSON envelopes never leak raw `{"abstained":...` syntax into `RichMarkdownMessage`.

---

## Files Explicitly Protected (Must NOT Be Modified)
- `mobile/lib/features/spaced_repetition/**` (`FSRS-5` untouched)
- `mobile/lib/features/backup/**`
- `mobile/lib/core/database/tables.dart` & `app_database.dart` (**Zero DB migration needed!** Every field — `extractionConfidence`, `warningsJson`, `sourceLocatorJson`, `extractionStatus` — ALREADY exists in schema `v9`!)
- `gateway/**` (Zero Cloudflare Worker changes needed)

---

## Compatibility & Non-Regression Assessment
1. **Database Compatibility (`v9`):** 100% compatible with zero schema bump required; `extractionConfidence` (`RealColumn`) and `document_unit_reports` already exist cleanly in `v9`.
2. **Performance & Memory:** Streaming `/ObjStm` & single-page PDF rasterization (`PdfRenderer` rendering one flagged page at a time at bounded 150–200 DPI JPEG/PNG) keeps mobile RAM bounded cleanly inside existing Isolate architecture.
3. **Offline-First:** Native PDF extraction upgrades, Arabic normalization, quality evaluator, and BiDi Markdown renderer work 100% offline. Cloud OCR escalation runs ONLY on user-consented flagged pages when offline OCR cannot recover text.
4. **AI & RAG Regression Safeguard:** After every phase, run full `flutter analyze --no-pub`, all existing `113+` tests (`phase1`..`phase7`, `smart_quiz`, `professor_mode`, `source_isolation`, `open_ended_arabic_routing`), plus new benchmark & BiDi rendering tests.
