# Phase 3A: PDF Engine & Android `PdfRenderer` OCR Bridge Report

**Date:** 2026-12-08  
**Project:** Flashcard Quiz App (`E:\Flashcard Quiz App`)  
**Phase:** Phase 3A — Pure-Dart PDF Engine Upgrade (`Decision 1: Option A`) & Android `PdfRenderer` Bridge  
**Status:** COMPLETED & VERIFIED (`0` analyzer issues; `32/32` extraction, golden, quarantine, and PDF-OCR tests pass)

---

## 1. Architectural Scope (`Decision 1: Option A`)

- **No heavy native PDF library added:** Preserved the pure-Dart ISO-32000 `DigitalPdfExtractor` without adding PDFium or external C++ binaries.
- **Native Android page rasterization:** Added a lightweight Android `PdfRenderer` MethodChannel (`com.flashcardquiz.flashcard_quiz_app/pdf_renderer`) wired directly into `HybridOcrService` via `OcrSttIngestionService` and `PdfPageRasterizer`.
- **Windows runnable compatibility:** `MethodChannelPdfPageRasterizerBridge` checks `Platform.isAndroid` and handles `MissingPluginException` cleanly with `PdfRasterizationUnavailableException`, ensuring Windows builds and desktop tests run with zero assumptions about Android `PdfRenderer`.

---

## 2. Root Causes Fixed in `DigitalPdfExtractor`

File: [`digital_pdf_extractor.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/extraction/data/digital_pdf_extractor.dart)

1. **Inline Property Dictionaries Breaking Hex Parsing:** Skia/Edge PDFs emit `/Span<</ActualText <FEFF...>>> BDC` inside `BT...ET`. The previous single-`<` check entered the second `<` of `<<` and threw `FormatException` in `int.parse`, causing false `WARN_UNIT_ENCRYPTED_OR_CORRUPT`. Fixed with `_skipBalancedDict()` tracking nested `<<...>>` depth properly.
2. **Stream Slicing Ending on `0x0A`:** Fixed `_parseObjects()` to find root dictionary close (`_findRootDictEnd`) before scanning `stream`, use declared direct/indirect `/Length` when valid, and fall back to untrimmed `ZLibDecoder` when the binary stream ends in `0x0A`.
3. **PDF 1.5+ `/ObjStm` & PNG Predictors:** Added `_unpackObjStm()` and `_unfilterPngPredictor()` so compressed object streams (`/Type /ObjStm`) and predictor-filtered `/FlateDecode` streams resolve cleanly.
4. **CMap `beginbfrange [...]` Arrays & Inherited `/Resources`:** Extended `_parseCMap()` to parse Microsoft Word 16+ array targets (`<start> <end> [<d1> <d2> ...]`) alongside scalar ranges, added `_extractBalancedDict()` for nested `/Resources`/`/Font`/`/XObject` dicts, inherited `/Parent` `/Resources` walking (`_collectPageResourceDicts`), CIDFont `/DescendantFonts`, and `/Subtype /Form` XObjects (`Do`).
5. **WinAnsi Font Switching Bug:** Isolated per-font CMaps (`declaredFontNames`) so switching via `Tf` onto a page's `WinAnsiEncoding` font no longer inherits the previous Arabic CIDFont CMap (eliminating `' '` -> `'ى'` corruption).
6. **Spatial `CTM * Tm` BiDi Reordering:** Applied affine matrix multiplication (`q`/`Q`/`cm`/`Tm`/`Td`/`TD`/`T*`), top-to-bottom line grouping, `/ReversedChars BMC..EMC` and visual-order Arabic reconstruction with atomic CMap ligature tagging and word-boundary spacing (keeping consecutive single-glyph `BT` runs joined cleanly and keeping `ة` word endings separated).

---

## 3. Android `PdfRenderer` Bridge & OCR Recovery Pipeline

| Component | File | Purpose |
|---|---|---|
| **Android Channel** | [`PdfRendererChannel.kt`](file:///E:/Flashcard%20Quiz%20App/mobile/android/app/src/main/kotlin/com/flashcardquiz/flashcard_quiz_app/PdfRendererChannel.kt) | Uses `android.graphics.pdf.PdfRenderer` on a background executor to render 1-based PDF pages onto opaque white bitmaps (max edge `2200px`, PNG format) and return `pageCount`. |
| **Android Registration** | [`MainActivity.kt`](file:///E:/Flashcard%20Quiz%20App/mobile/android/app/src/main/kotlin/com/flashcardquiz/flashcard_quiz_app/MainActivity.kt) | Registers `PdfRendererChannel` alongside `AttestationKeystoreChannel`. |
| **Dart Rasterizer** | [`pdf_page_rasterizer.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/ocr_stt/data/pdf_page_rasterizer.dart) | `PdfPageRasterizer` & `MethodChannelPdfPageRasterizerBridge` with `Platform.isAndroid` guard & clean `PdfRasterizationUnavailableException` fallback on Windows. |
| **OCR Merge Pipeline** | [`ocr_stt_ingestion_service.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/ocr_stt/data/ocr_stt_ingestion_service.dart) | Added `processPdfNeedsOcrPages()` to rasterize only `pdf_page` units marked `needs_ocr`, run `HybridOcrService`, evaluate recovered text via `ExtractionQualityEvaluator`, quarantine low-quality OCR (`confidence < 0.45`), preserve healthy native digital pages, clean up temp PNGs in `finally`, and reindex `LexicalSearchEngine`. |
| **DI & Import UI** | [`providers.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/app/providers.dart), [`document_import_actions.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/knowledge_base/presentation/document_import_actions.dart) | Added `pdfPageRasterizerProvider` and `DocumentImportActions.runPdfOcrRecovery()` with explicit `"Run OCR" / "تشغيل OCR"` action on Android `needs_ocr` PDF imports. |

---

## 4. Measured PDF Improvements (Real Corpus)

- **`01_arabic_word.pdf` (Word 16.0, 8 pages):** Before `0/8 (WARN_ARABIC_FONT_GARBLE, 0 chars, 0.0 recall)` → After **`8/8 extracted, 18,300 chars, 12,053 canonical Arabic chars, 1.0 char validity, 0.75 key-phrase recall, 0 warnings`**.
- **`02_english_real.pdf` (pypdf, 2 pages):** Before `0/2 (WARN_UNIT_ENCRYPTED_OR_CORRUPT, 0 chars)` → After **`2/2 extracted, 3,983 chars, 1.0 char validity, 0 warnings`**.
- **`03_mixed_ar_en_edge.pdf` (Edge/Chromium):** Before `0/1 (WARN_UNIT_ENCRYPTED_OR_CORRUPT, 0 chars)` → After **`1/1 extracted, 354 chars, 1.0 char validity, 0.714–0.857 recall, 0 warnings`**.
- **`04_custom_font_garbled.pdf`:** Quarantined `0/1` (`needs_ocr`, `WARN_ARABIC_FONT_GARBLE`).
- **`05_scanned_arabic_mixed.pdf`:** Correctly flagged `0/2` (`needs_ocr`, `WARN_SCANNED_PAGE_NEEDS_OCR`); verified end-to-end recovery via `processPdfNeedsOcrPages()` in [`pdf_ocr_and_formats_test.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/test/integration/pdf_ocr_and_formats_test.dart).
