# WP-B: Technical Audit — Unified Extraction Pipeline & Document Quality

**Project:** Flashcard Quiz App (`E:\Flashcard Quiz App`)  
**Mode:** AUDIT ONLY (Zero code changes made)  
**Scope:** End-to-end audit of `UnifiedExtractionPipeline`, `DigitalPdfExtractor`, `DocxExtractor`, `PptxExtractor`, `XlsxExtractor`, `CsvExtractor`, `TxtMarkdownExtractor`, `HybridOcrService`, `HybridSttService`, `StructureAwareChunker`, `TextPreprocessor`, `ContentCoverageAnalyzer`, `DocumentKnowledgeRepository`, `DocumentStorageService`, and downstream RAG/Generator/Quiz/Professor consumers.

---

## 1. Pipeline Architecture & Findings Summary by Extractor

| Component / Format | Verdict | Critical Gaps Identified |
|---|---|---|
| **PDF (`DigitalPdfExtractor`)** | **HIGH RISK (Severe Gaps)** | Regex object parser misses PDF 1.5+ `/ObjStm` object streams, parent `/Pages /Resources` inheritance, nested `<<>>` dictionaries, `beginbfrange` arrays `[<...>...]`, 2-byte `/Identity-H` CID glyph decoding without `FEFF`, `Tm`/X-Y visual order / RTL reversal, Arabic Presentation Forms (`FB50–FEFF`), and garbled text with `<10%` `U+FFFD`. Zero PDF-to-OCR rasterization bridge. |
| **Text Normalization (`TextPreprocessor`)** | **HIGH RISK (Arabic Loss)** | Strips Presentation Forms (`U+FB50–U+FDFF`, `U+FE70–U+FEFF`) to whitespace during indexing and classifies such Arabic PDF text as `unknown`. |
| **DOCX (`DocxExtractor`)** | **MEDIUM-HIGH RISK** | Ignores `<w:sdt>`/`<w:txbxContent>` outside direct `body` paragraphs/tables, duplicates text inside `<mc:AlternateContent>` (`Choice` + `Fallback`), drops `word/numbering.xml` Arabic/English list prefixes, misses localized heading styles (`word/styles.xml`), ignores merged cells (`w:gridSpan`/`w:vMerge`), embeds entire `rows` JSON in `sourceLocatorJson`. |
| **PPTX (`PptxExtractor`)** | **MEDIUM RISK** | Misses SmartArt diagrams (`ppt/diagrams/data*.xml`) and duplicates `<mc:AlternateContent>` text across `Choice` and `Fallback`. |
| **XLSX (`XlsxExtractor`)** | **MEDIUM RISK** | Includes phonetic guide `<rPh>` `<t>` nodes inside shared strings; serial date values appear as raw integers; banner title rows override column header mapping. |
| **CSV & TXT/MD (`CsvExtractor`, `TxtMarkdownExtractor`)** | **MEDIUM RISK** | Strictly calls `utf8.decode(bytes, allowMalformed: false)`; Arabic Windows-1256 (`CP1256`) or UTF-16LE/BE files throw `FormatException` and fail import. |
| **OCR & STT (`HybridOcrService`, `HybridSttService`)** | **DESIGN SOLID / WIRING GAP** | Clean Zero Silent Drop, consent, `FREE_ONLY_MODE`, and timestamp/bbox design — **but `DocumentImportActions` only invokes OCR/STT on `.png/.jpg/.webp` and audio files, NEVER on scanned/garbled `.pdf` or DOCX embedded visuals**. `LocalOcrEngine` & `LocalSttEngine` in `providers.dart` are `_UnavailableLocalOcrEngine` / `_UnavailableLocalSttEngine` stubs returning empty output unless cloud consent is granted. |
| **Chunking (`StructureAwareChunker`)** | **GOOD (Minor Gaps)** | Preserves sentences, monotonic indices, `parent_unit_indices`, and split table headers cleanly. Note: `_countWords` splits solely on `\s+`, slightly miscounting unspaced symbols/formulas, and computed `overlapPrefix` (`line 54-69`) sets `'has_overlap_context': true` in locator metadata without actually prepending `overlapPrefix` into `combinedRaw`! |
| **Coverage & Downstream Gate (`ContentCoverageAnalyzer`, `DocumentKnowledgeRepository`)** | **CRITICAL SILENT ACCEPTANCE GAP** | Only checks `rawText.trim().isEmpty || tokenCountEst <= 0`. Non-empty garbled mojibake, reversed Arabic, or Presentation-Form soup gets stored as `extraction_status = 'extracted'`, shows a green success snackbar, and enters RAG, Quiz, Generator, and Professor Mode silently. |

---

## 2. Specific Technical Findings Across All 12 Verification Points

### 1) PDF `/ToUnicode`, Font Encoding & Custom Fonts (`digital_pdf_extractor.dart`)
- **Missing `/ObjStm` support (`_parseObjects`, lines 228–263):** PDF 1.5+ cross-reference streams pack font dictionaries and `/ToUnicode` streams inside compressed `/Type /ObjStm` objects. `_parseObjects` scans raw file text for `N 0 obj ... endobj`, completely skipping objects inside `/ObjStm`.
- **Broken Dictionary & Resource Inheritance (`_resolvePageFontCmaps`, lines 377–402):** Regex `r'/Font\s*<<([^>]*)>>'` truncates immediately on the first nested `>>` inside a `/Font` dictionary and never inherits `/Resources` from parent `/Type /Pages` nodes.
- **Wrong Global CMap Fallback (`_extractTextFromContentStream`, line 467–483):** If `pageFonts[fontKey]` misses, `activeCmap` falls back to `globalCmaps.values.first` (an arbitrary font CMap from anywhere in the PDF), remapping glyph IDs cleanly into completely wrong characters!
- **Incomplete CMap Parser (`_parseCMap`, lines 404–439 & `_decodeHexString`, lines 606–622):** Ignores `beginbfrange` destination arrays `<start> <end> [<u1> <u2> ...]`, handles 2-byte CID hex codes as 1-byte Latin-1 when `codeHexWidth` inference misses, and ignores `/Encoding /WinAnsiEncoding` / `/MacRomanEncoding` / `/Difference` arrays.

### 2) PDF Reading Order & Mixed RTL/LTR Direction
- Lines `471–541` concatenate `BT ... ET` blocks strictly in stream appearance order, ignoring `Tm` (`x, y` matrix) text coordinates and `Td` offsets. Multi-column layouts, headers/footers, margin notes, and visual-order Arabic PDFs (`RTL` text stored in LTR glyph order, e.g., `"دعاوق"` instead of `"قواعد"`, or numeric reversals) merge out of reading order.

### 3) Arabic Unicode Normalization (`text_preprocessor.dart`)
- PDFs frequently emit **Arabic Presentation Forms (`U+FB50–U+FDFF`, `U+FE70–U+FEFF`)** or ligatures (`ﻻ` `U+FEFB`). `DigitalPdfExtractor` does not fold Presentation Forms to canonical `U+0621–U+064A` Arabic letters, AND `TextPreprocessor._countScripts` / `normalizeForSearch` **excludes `FB50–FEFF`**, stripping such words completely during search indexing!

### 4) Detached or Missing Arabic Letters
- Detached space-separated Arabic glyphs (`"ا ل ق ا ن و ن"`) occur when PDF kerning shifts (`TJ` array negative values `<= -180`, `digital_pdf_extractor.dart:647`) inject ASCII spaces between connected glyph positionings used by Arabic justification/kashida! Because those characters are valid `U+0600–U+06FF`, `_isGarbledFontText` treats them as 100% healthy text.

### 5) Word/Number/English Term Order & Mixed Script
- Inside mixed RTL/LTR PDF streams, an English term or number positioned visually between Arabic chunks can appear swapped across adjacent `BT ... ET` runs if emitted by visual X-coordinate rather than logical order.

### 6) & 7) Scanned PDFs vs Garbled Native-Text PDFs & OCR Fallback (`document_import_actions.dart`)
- `_isGarbledFontText` (`digital_pdf_extractor.dart:675-691`) only rejects pages where `>= 10%` of runes are `0xFFFD`, PUA (`U+E000–U+F8FF`), or `< 0x20`. Missing `/ToUnicode` CID glyphs mapped to printable ASCII symbols (`!#$%`, `ÃØ§...`) pass with `0%` bad chars and get saved as `extractedText`.
- Furthermore, **`DocumentImportActions.pickAndImportFile` (`document_import_actions.dart:343-370`) only runs `runMultimodalExtraction` for image and audio extensions** — `.pdf` pages flagged `needsOcr` (`WARN_SCANNED_PAGE_NEEDS_OCR` or `WARN_ARABIC_FONT_GARBLE`) receive a green `"Document imported, extracted, and indexed successfully!"` toast (`lines 364-366`) without ever offering or invoking PDF page rasterization + `HybridOcrService`!

### 8) Multi-Column Tables (PDF, DOCX, PPTX, XLSX, CSV)
- PDF tables inside content streams are flattened by line-order `BT ... ET` extraction with zero X-column clustering (`Td`/`Tm`), destroying multi-column relationships.
- DOCX tables ignore `w:gridSpan` / `w:vMerge`, omit header-key row formatting, and serialize entire `rows` matrices inside `source_locator_json` (`docx_extractor.dart:175`).

### 9) DOCX & PPTX Structural Fidelity
- Text inside Word Content Controls (`<w:sdt>`), Text Boxes (`<w:txbxContent>`), Headers/Footers, and Word `word/numbering.xml` lists (`1.`, `أ.`) is partially skipped or loses list numbering; localized heading styles (`عنوان 1`, custom style IDs in `word/styles.xml`) are missed; `<mc:AlternateContent>` duplicates text across `<mc:Choice>` and `<mc:Fallback>` in both DOCX and PPTX; SmartArt (`ppt/diagrams/data*.xml`) text is unextracted.

### 10) Chunking & Source Traceability (`structure_aware_chunker.dart` & `document_storage_service.dart`)
- **Zero content pruning** confirmed in `StructureAwareChunker`, EXCEPT one subtle bug in `flushPending()` (`structure_aware_chunker.dart:54-69`): `overlapPrefix` is computed and `'has_overlap_context': true` is written to the locator, **yet `overlapPrefix` is never actually prepended to `combinedRaw`**, so consecutive text chunks across unit boundaries have `0` text overlap!
- Source traceability (`page`, `slide`, `sheet`, `row`, `block_index`, `char_start`, `char_end`, SHA-256 original file preservation in `DocumentStorageService`) is architecturally intact and `Zero Silent Drop` unit reporting is strictly preserved.
