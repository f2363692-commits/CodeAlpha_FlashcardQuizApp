# Phase 3B: Office, Legacy Encoding & Chunker Fixes Report

**Date:** 2026-12-08  
**Project:** Flashcard Quiz App (`E:\Flashcard Quiz App`)  
**Phase:** Phase 3B — DOCX, PPTX, XLSX, CP1256/UTF-16 Encoding & `StructureAwareChunker`  
**Status:** COMPLETED & VERIFIED

---

## 1. Summary of Format & Chunking Fixes

| Format / Module | File | Root Cause Fixed & Measured Impact |
|---|---|---|
| **Text / CSV Encoding** | [`text_normalizer.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/extraction/data/text_normalizer.dart), [`csv_extractor.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/extraction/data/csv_extractor.dart), [`txt_markdown_extractor.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/extraction/data/txt_markdown_extractor.dart) | Replaced crash-prone `utf8.decode(..., allowMalformed: false)` with `ExtractionTextHelper.decodeTextBytes()`: supports UTF-8 BOM, UTF-16LE/BE BOM & BOM-less heuristics, strict UTF-8, and full Windows-1256 (`CP1256`) fallback (`WARN_LEGACY_ENCODING_DECODED`). `10_cp1256_arabic.csv` moved from crash to **`3/3 extracted, 1.0 recall`**, and `11_utf16le_arabic.txt` moved from crash to **`1/1 extracted, 1.0 recall`**. |
| **DOCX Extractor** | [`docx_extractor.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/extraction/data/docx_extractor.dart) | Added recursive `<w:sdt>` / `<w:sdtContent>` body unfolding (`_collectBodyBlocks`), `<mc:Fallback>` exclusion inside `<mc:AlternateContent>` so `<mc:Choice>` text is never duplicated, and `word/styles.xml` parsing (`_parseStylesHeadingLevels`) supporting localized Word heading names (`العنوان 1`, `Titre 1`, `outlineLvl`, `basedOn`). `06b_word_sdt_alternate_ar_en.docx` improved from `sections=0, recall=0.8, duplicates=2` to **`sections=1, recall=1.0, unique_phrase_hits=1`**. |
| **PPTX Extractor** | [`pptx_extractor.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/extraction/data/pptx_extractor.dart) | Added `_findNonFallbackElements()` to skip `<mc:Fallback>` branches and `_extractSlideSmartArt()` to follow `diagramData` slide relationships into `ppt/diagrams/data*.xml` SmartArt nodes. `08_pptx_tables_smartart.pptx` improved from `0.833` to **`1.0 recall`**. |
| **XLSX Extractor** | [`xlsx_extractor.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/extraction/data/xlsx_extractor.dart) | Excluded `<rPh>` phonetic guide runs (`_extractRichTextWithoutPhonetics`) and added banner-row detection (`_detectHeaderRowIndex`) so multi-column tables below a single title cell map headers accurately. |
| **Structure-Aware Chunker** | [`structure_aware_chunker.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/nlp/domain/structure_aware_chunker.dart) | Fixed `flushPending()` so computed `overlapPrefix` (`_tailWords(output.last.rawText, config.overlapTokens)`) is actually prepended when `has_overlap_context: true`, preserving cross-chunk continuity cleanly. |

---

## 2. Automated Verification

- [`extraction_quality_benchmark_test.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/test/unit/extraction_quality_benchmark_test.dart): All 13 fixtures execute without exceptions (`0` crashes across all formats).
- [`phase1_golden_corpus_extraction_test.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/test/unit/phase1_golden_corpus_extraction_test.dart): `13/13` passed.
- [`pdf_ocr_and_formats_test.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/test/integration/pdf_ocr_and_formats_test.dart): `7/7` passed.
- `flutter analyze --no-pub lib/features/extraction lib/features/ocr_stt lib/features/knowledge_base lib/features/nlp lib/app/providers.dart`: `No issues found!`.
