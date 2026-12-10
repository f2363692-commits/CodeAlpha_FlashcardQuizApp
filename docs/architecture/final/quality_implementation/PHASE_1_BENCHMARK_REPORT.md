# Phase 1 Report — Real Extraction Benchmark (Before-Fix Baseline)

**Project:** Flashcard Quiz App (`E:\Flashcard Quiz App`)  
**Date:** 2026-12-08 (`AST`)  
**Scope:** Real multi-format corpus assembly & **BEFORE-FIX** quantitative baseline execution against the unmodified `UnifiedExtractionPipeline`.

---

## 1. Benchmark Corpus Built (`mobile/test/fixtures/extraction_benchmark/`)

All 13 test fixtures + `expected_ground_truth.json` were created from real workspace documents and genuine authoring engines (Microsoft Word 16.0, Microsoft PowerPoint 16.0 + OOXML SmartArt, Microsoft Edge Headless, PyMuPDF, `python-pptx`, `openpyxl`):

| File | Category | Source / Creation Method | Size (Bytes) |
|---|---|---|---|
| `01_arabic_word.pdf` | Arabic Digital PDF | Exported by Microsoft Word 16.0 from `Flashcard_Quiz_App_SRS_AR_v1_1.docx` (8 pages, `/ObjStm`, `/ToUnicode`) | `355,162` |
| `02_english_real.pdf` | English Digital PDF | Workspace document `App Development Tasks & Instructions — CodeAlpha M1.pdf` (2 pages) | `138,672` |
| `03_mixed_ar_en_edge.pdf` | Mixed AR/EN + Formula/Table PDF | Exported via Microsoft Edge Headless (`--print-to-pdf`, HarfBuzz/Skia PDF) | `51,548` |
| `04_custom_font_garbled.pdf` | Broken Font / Mojibake PDF | Valid PDF missing `/ToUnicode` emitting ASCII punctuation & Latin-1 UTF-8 mojibake | `479` |
| `04b_arabic_presentation_forms.pdf` | Arabic Presentation Forms PDF | PDF UTF-16BE emitting `U+FE8D..U+FEEE` Presentation Forms + `AES-256` | `526` |
| `05_scanned_arabic_mixed.pdf` | Scanned Multi-Page PDF | Rasterized JPEG pages (135 DPI, no text layer) rendered from `01_arabic_word.pdf` | `330,730` |
| `06_complex_arabic_real.docx` | Complex Arabic DOCX | Workspace document `Flashcard_Quiz_App_Complete_Analysis_AR.docx` (214 paras, 24 tables) | `57,093` |
| `06b_word_sdt_alternate_ar_en.docx` | Structured Word OOXML Edge DOCX | `<w:sdt>`, `<mc:AlternateContent>` (`Choice`+`Fallback`), localized heading `عنوان 1`, `numbering.xml`, table | `1,357` |
| `07_bilingual_slides.pptx` | Bilingual PPTX + Notes | Arabic/English slides, table, and Speaker Notes | `33,420` |
| `08_pptx_tables_smartart.pptx` | PPTX + SmartArt + Table | PowerPoint 16.0 deck + OOXML `ppt/diagrams/data1.xml` SmartArt + table | `35,951` |
| `09_bilingual_data.xlsx` | Bilingual XLSX | Arabic/English headers, numbers, formulas across 2 sheets | `5,726` |
| `10_cp1256_arabic.csv` | Windows-1256 Arabic CSV | Real `cp1256` encoded Arabic/English CSV rows | `144` |
| `11_utf16le_arabic.txt` | UTF-16LE Arabic/English TXT | Real `utf-16` (LE + BOM) Arabic/English notes | `356` |

---

## 2. Measured BEFORE-FIX Baseline Results

**Command Executed:**
```powershell
flutter test --no-pub -j 1 test/unit/extraction_quality_benchmark_test.dart
```

| Fixture File | Baseline Status | Units (`Extracted / Total`) | Needs OCR | Chunks | Sections | Canonical AR Chars | Pres. Forms | Phrase Recall | Observed Issue / Behavior |
|---|---|---|---|---|---|---|---|---|---|
| `01_arabic_word.pdf` | `partial` | `0 / 8` | `8` | `0` | `0` | `0` | `0` | **`0.000`** | Failed all 8 pages (`WARN_ARABIC_FONT_GARBLE`); 0 readable text extracted. |
| `02_english_real.pdf` | `partial` | `0 / 2` | `0` | `0` | `0` | `0` | `0` | **`0.000`** | Failed both pages (`WARN_UNIT_ENCRYPTED_OR_CORRUPT: corrupted content stream`). |
| `03_mixed_ar_en_edge.pdf` | `partial` | `0 / 1` | `0` | `0` | `0` | `0` | `0` | **`0.000`** | Failed completely (`WARN_UNIT_ENCRYPTED_OR_CORRUPT: corrupted content stream`). |
| `04_custom_font_garbled.pdf` | **`extracted`** | **`1 / 1`** | `0` | `1` | `0` | `0` | `0` | N/A | **CRITICAL FALSE SUCCESS:** Extracted `!\"#$%... Ã˜§Ã™...` cleanly with `0` warnings! |
| `04b_arabic_presentation_forms.pdf` | `extracted` | `1 / 1` | `0` | `1` | `0` | **`0`** | **`13`** | N/A | Emitted `13` Presentation Form glyphs (`ﻗﻮﺍﻋﺪ...`) with `0` canonical Arabic chars (lost in search!). |
| `05_scanned_arabic_mixed.pdf` | `partial` | `0 / 2` | `2` | `0` | `0` | `0` | `0` | N/A | Flagged `WARN_SCANNED_PAGE_NEEDS_OCR`, but `.pdf` has zero Android OCR rasterizer bridge. |
| `06_complex_arabic_real.docx` | `extracted` | `211 / 211` | `0` | `211` | `49` | `16,902` | `0` | `1.000` | Clean paragraph/table recall (`25,225` chars), though locator bloats JSON with raw rows. |
| `06b_word_sdt_alternate_ar_en.docx` | `extracted` | `4 / 4` | `0` | `4` | **`0`** | `103` | `0` | **`0.800`** | Missed localized `عنوان 1` heading (`0` sections), skipped `<w:sdt>`, **duplicated `<mc:AlternateContent>` (`unique_phrase_hits = 2`)**! |
| `07_bilingual_slides.pptx` | `extracted` | `1 / 1` | `0` | `2` | `1` | `126` | `0` | `1.000` | Preserved slide + table + speaker notes cleanly. |
| `08_pptx_tables_smartart.pptx` | `extracted` | `1 / 1` | `0` | `1` | `1` | `59` | `0` | **`0.833`** | Extracted table cleanly, but **missed SmartArt diagram nodes** in `ppt/diagrams/data1.xml`. |
| `09_bilingual_data.xlsx` | `partial` | `2 / 2` | `0` | `6` | `2` | `166` | `0` | `1.000` | Extracted rows & logged `WARN_FORMULA_NO_CACHED_VALUE` cleanly. |
| `10_cp1256_arabic.csv` | **`EXCEPTION`** | Crash | — | — | — | — | — | `0.000` | `FormatException: Missing extension byte (at offset 1)` — import fails completely. |
| `11_utf16le_arabic.txt` | **`EXCEPTION`** | Crash | — | — | — | — | — | `0.000` | `FormatException: Invalid UTF-8 byte (at offset 0)` — import fails completely. |

---

## 3. Baseline Validation Conclusions (Entering Phase 2)
1. **100% of real-world PDFs (`01_arabic_word.pdf`, `02_english_real.pdf`, `03_mixed_ar_en_edge.pdf`) achieved `0.000` phrase recall** on the unmodified extractor!
2. **Broken-font PDF (`04_custom_font_garbled.pdf`) was falsely marked `"extracted"` (`0` warnings)** — proving exact reproduction of User Problem #2.
3. **DOCX edge features (`<w:sdt>`, `<mc:AlternateContent>`, `عنوان 1`), PPTX SmartArt, and CP1256/UTF-16 text/CSV** reproduced every root cause identified in WP-B.

Ready to proceed sequentially to **Phase 2: Quality Evaluation & Per-Unit Quarantine**.
