# WP-C: Extraction Quality Benchmark Plan & Gate Specification

**Project:** Flashcard Quiz App (`E:\Flashcard Quiz App`)  
**Mode:** AUDIT ONLY (Zero code changes, zero fabricated benchmark numbers)

---

## 1. Inventory of Existing Test Fixtures vs Real Gaps

Inspecting `mobile/test/unit/phase1_golden_corpus_extraction_test.dart` and `mobile/test/integration/phase5_ocr_stt_and_benchmark_test.dart` shows:
- **What Exists:** Synthetic in-test builders constructing minimal UTF-8 `.md`, `.txt`, `.csv`, `.xlsx`, `.docx`, `.pptx`, minimal uncompressed/Flate uncompressed single-font `_buildMinimalPdf(...)` streams (ASCII text + a single 5-char `قواعد` CMap + synthetic `FFFD` garble + mock `/Subtype /Image`), and CER/WER calculators (`ocr_stt_benchmark.dart`).
- **What Does NOT Exist Yet in Repo (`MISSING CORPUS FIXTURES`):**
  1. Real Arabic multi-page digital PDF (e.g., exported from MS Word / Google Docs / XeLaTeX with `/ObjStm` compressed objects and `beginbfrange` arrays).
  2. Real English technical PDF with multi-column layout and mathematical equations.
  3. Real Mixed Arabic/English PDF with inline technical terms, numbers, and tables.
  4. Real PDF with custom subset fonts / Arabic Presentation Forms (`FB50–FEFF`) / reversed visual text or broken ASCII-mapped CMap mojibake.
  5. Real Scanned Arabic + Bilingual PDF (`>= 2` pages, skewed + clean).
  6. Real Arabic/English DOCX with localized heading styles (`عنوان 1`), numbered/bulleted lists (`numbering.xml`), `<mc:AlternateContent>` text boxes, and merged table cells (`w:gridSpan`).
  7. Real Arabic/English PPTX with SmartArt diagrams (`ppt/diagrams/data*.xml`), tables, and speaker notes.
  8. Real Arabic/English XLSX with banner titles, numeric/date cells, `<rPh>` runs, and uncached formulas.
  9. Arabic Windows-1256 (`CP1256`) and UTF-16LE TXT/CSV files.

> **Audit Policy Compliance:** Because real-world corpus files for items 1–9 are not yet checked into `mobile/test/fixtures/`, **no synthetic benchmark pass scores are fabricated here**.

---

## 2. Proposed Benchmark Dataset Structure (`mobile/test/fixtures/extraction_benchmark/`)

Each fixture pairs a binary input file (`input.*`) with a UTF-8 ground-truth manifest (`expected.json`) containing canonical plain text, expected headings, expected table rows, expected equations/lists, and source unit locators:

1. `ar_word_objstm.pdf` — Arabic Word-exported PDF 1.6 (`/ObjStm`, `/ToUnicode` array `beginbfrange`, RTL prose).
2. `en_twocol_equations.pdf` — English 2-column computer science paper (columns, `Tm` positioning, equations, references).
3. `bilingual_mixed_lecture.pdf` — Mixed AR/EN lecture slides/notes (`TCP`, `AES`, numbers, Arabic headings).
4. `ar_custom_font_garbled.pdf` — PDF with broken ASCII/Latin1-mapped CID font (MUST trigger quality rejection + OCR fallback, NOT green `extracted` status!).
5. `ar_presentation_forms_reversed.pdf` — PDF emitting `U+FB50–FEFF` glyphs or spaced detached Arabic (`ا ل ن ظ ا م`).
6. `ar_scanned_multipage.pdf` — 3-page scanned PDF (`needs_ocr` escalation test).
7. `bilingual_rich.docx` — Arabic/English Word doc with lists, `عنوان 1` headings, merged cells, textbox, embedded image.
8. `bilingual_lecture.pptx` — Arabic/English slides with SmartArt, table, speaker notes.
9. `bilingual_grades.xlsx` — Multi-sheet Arabic/English workbook with numeric dates, formulas, and banner header.
10. `ar_cp1256.csv` & `ar_utf16le.txt` — Non-UTF8 Arabic legacy encodings.

---

## 3. Proposed Quantitative Extraction Quality Metrics

Every extracted chunk & document should be scored deterministically against 9 quantitative metrics (compared to `expected.json` in benchmark tests, and intrinsic self-checks at runtime):

| # | Metric | Formula / Signal | Target Threshold (Benchmark) | Runtime Gate Signal |
|---|---|---|---|---|
| 1 | **Character Validity Ratio** | `1 - (badRunes / nonSpaceRunes)` checking `U+FFFD`, PUA `E000–F8FF`, control chars, impossible Latin-1 mojibake runs (`ÃØÙ`) | `>= 0.98` | `< 0.92` -> Flag Garbled |
| 2 | **Arabic Text Integrity** | Ratio of valid normalized Arabic words (`len >= 2`) vs single detached Arabic glyphs (`"ا ل ن"`), unnormalized `FB50–FEFF`, & reversed-ending heuristics (`ة` mid-word / `ال` trailing!) | `>= 0.95` | `< 0.75` -> Flag Arabic Garble/Reversed |
| 3 | **Mixed-Script Integrity** | Proper spacing/separation and valid token boundaries at AR/Latin/Digit transitions; zero missing runs of either script vs source | Token Recall `>= 0.95` | Intrinsic script sanity check |
| 4 | **Reading Order Fidelity** | Word-level Longest Common Subsequence (`LCS / expectedLen`) matching `_lcsOrderScore` | `>= 0.90` | Spatial X/Y clustering for PDF |
| 5 | **Text Coverage** | Extracted chars / expected golden chars across all extractable units (`CER` <= 0.05, `WER` <= 0.10 for OCR) | `>= 0.95` (`CER <= 0.05`) | Unit accounting `totalUnits == reports.length` |
| 6 | **Structural Preservation** | Heading F1, list item preservation %, table row/column cell alignment score | `>= 0.90` | `sections` + `table` locator verification |
| 7 | **OCR Confidence** | Mean & min unit `confidence` from `HybridOcrService` / `DocumentChunks.extractionConfidence` | Mean `>= 0.85` | `< 0.72` escalates or warns user |
| 8 | **Chunk Continuity** | Zero dropped sentences across split chunks, valid monotonic `chunkIndex`, non-empty `overlap` where configured | `1.00` | `ContentCoverageAnalyzer` check |
| 9 | **Source Locator Accuracy** | % of retrieved/generated citations resolving to exact actual `page`, `slide`, `sheet`, `row`, or `block_index` | `>= 0.98` | `inconsistentLocatorChunkIds == []` |

---

## 4. Garbled Text Detection & Downstream Quarantine Gate

To stop unreadable extracted text from silently entering **AI Generator, Hybrid RAG, Interactive Quiz, and Professor Mode**:

1. **Multi-Signal Quality Scorer (`ExtractionQualityEvaluator` running inside `DocumentKnowledgeRepository` after extraction):**
   Computes per-chunk and document-level scores on:
   - Control / `U+FFFD` / PUA ratio
   - Latin-1 / CP1252 UTF-8 mojibake signatures (`Ã`, `Ù`, `Ø` interleaved at high frequency)
   - ASCII-symbol-soup density inside prose (e.g., `> 30%` non-alphanumeric punctuation outside formulas/code blocks)
   - Detached single-letter Arabic sequences (e.g., `>= 4` consecutive 1-char Arabic tokens separated by spaces: `م ح م د`)
   - High ratio of unnormalized Arabic Presentation Forms (`FB50–FEFF`) or trailing-`ال` reversed Arabic words
   - Average word length collapse (`avgWordLen < 2.2` over `>= 20` tokens) or bloat (`avgWordLen > 18` over `>= 5` tokens without URLs)
2. **Quarantine Status & Honest UI Reporting:**
   - Flag low-quality PDF units with `ExtractionUnitStatus.needsOcr` (`WARN_LOW_QUALITY_GARBLED_TEXT` / `WARN_ARABIC_FONT_GARBLE`), set chunk `extractionConfidence < 0.4`, and set document `extractionStatus = 'needs_ocr'` or `'low_quality_partial'`.
   - Update `DocumentImportActions` so the UI NEVER shows a green `"extracted successfully"` snackbar when `extractionStatus != 'extracted'` or `nonExtractableUnits > 0`; instead show clear warning + **"Retry with OCR / Retry Cloud Extraction"** button!
3. **Downstream Consumption Guard (`extraction_confidence >= 0.5` filter):**
   - `HybridRagEngine`, `AiFlashcardGeneratorService`, `QuizGenerationService`, and `ProfessorModeService` MUST filter out chunks with `extractionConfidence < 0.5` (unless none pass, in which case they explicitly disclose low/unextracted source quality rather than generating hallucinated quizzes/explanations from mojibake!).
