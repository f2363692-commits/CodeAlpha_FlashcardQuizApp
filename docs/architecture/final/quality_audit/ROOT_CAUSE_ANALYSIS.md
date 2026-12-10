# WP-D: Detailed Root Cause Analysis (Confirmed vs Hypothesized)

**Project:** Flashcard Quiz App (`E:\Flashcard Quiz App`)  
**Mode:** AUDIT ONLY (Zero code changes made)

---

## PART I — Conversation & Markdown Rendering Root Causes

### RC-A1 [CONFIRMED — CRITICAL/HIGH]: Fixed Block `TextDirection` + `WidgetSpan` Inline Code Breaks Arabic/English Mixed Typography & Selection
- **File / Class / Function:** `mobile/lib/features/ai_chat/presentation/widgets/rich_markdown_message.dart` → `RichMarkdownMessage._buildBlock` (lines 46–135) & `_RichInlineText.build` (lines 312–384).
- **Current Behavior:** Every paragraph, heading, blockquote, and list item inherits the global locale `Directionality` without paragraph-level dominant direction detection. Inline code `` `token` `` is wrapped inside `WidgetSpan(child: Directionality(textDirection: TextDirection.ltr, child: Container(... child: Text(...))))`.
- **Proven Root Cause:**
  1. Mixed Arabic/English paragraphs without Unicode BiDi Isolate markers (`\u2068...\u2069` or `\u2066...\u2069`) or per-paragraph dominant script detection reorder punctuation and parenthesized English technical terms (`(AES)`, `:`, `-`).
  2. `WidgetSpan` disrupts baseline metrics relative to Arabic fonts and breaks continuous text copy-selection across multiple words/blocks in `SelectableText.rich`.
- **Evidence:** `rich_markdown_message.dart:335-382` + `modern_chat_and_markdown_test.dart:16-56` (no test validates Arabic/English paragraph switching inside opposite-locale UI or selection continuity across inline code).
- **Downstream Impact:** Confusing visual word/punctuation jumps, broken copy-paste selection across technical Arabic explanations, misaligned inline code badges in AI Chat and AI Study Assistant.
- **Proposed Fix:** Replace inline code `WidgetSpan` inside prose with styled monospace `TextSpan` runs wrapped in Unicode BiDi LRI/PDI isolates (`\u2066...\u2069`) + per-paragraph script detection (`detectParagraphDirection`) + message-wide `SelectionArea` wrapping plain `Text.rich`.
- **Risks:** `TextSpan` cannot draw rounded background boxes natively as easily as `Container`; mitigated cleanly using `Paint()` `background` with rounded borders or clean subtle monospace highlight color/backgroundPaint + `modern_chat_and_markdown_test.dart` assertion updates.
- **Required Tests:** Mixed AR-in-LTR, EN-in-RTL, inline code with parentheses (`(AES-256)`), colon ordering, selection continuity across paragraphs, narrow 320px/360px overflow check.

---

### RC-A2 [CONFIRMED — HIGH]: Broken Nested Inline Regex, Missing Nested List Indentation & Raw Unparsed Table Cells
- **File / Class / Function:** `mobile/lib/features/ai_chat/presentation/widgets/rich_markdown_message.dart` → `_parseBlocks` (lines 137–281), `_RichInlineText.build` (lines 322–324), `_MarkdownTableView.build` (lines 490–548).
- **Current Behavior:**
  1. Inline regex `r'(\`[^`\n]+\`|\*\*[^*\n]+\*\*|__[^_\n]+__|\*[^*\n]+\*)'` fails when bold contains inline code (e.g., `**شرح `SQL`:**`) and ignores `_italic_` & Markdown links `[text](url)`.
  2. List parser discards leading space count `m.group(1)`, flattening nested sub-lists, and uses fixed `SizedBox(width: 22)`.
  3. `_MarkdownTableView` uses plain `Text(...)` in `DataCell` with fixed `dataRowMaxHeight: 68`, ignoring bold/code formatting in cells and clipping multi-line cells.
  4. Paragraph lookahead ignores adjacent GFM tables and horizontal rules (`---`).
- **Proven Root Cause:** Non-recursive single-pass regex parser + `DataTable` `Text(...)` rendering + discarded list indentation depth.
- **Evidence:** Directly observed in `rich_markdown_message.dart:110-130, 185-206, 225-265, 322-324, 515, 535-540`.
- **Proposed Fix:** Replace regex inline splitter with a small recursive-descent/tokenizer inline parser (`bold`, `italic`, `code`, `links`, math delimiters), compute list indent level (`spaces ~/ 2`), use `_RichInlineText` inside flexible `Table`/`DataTable` cells (`dataRowMaxHeight: double.infinity`), and terminate paragraphs cleanly before tables and `---`.
- **Risks:** Must remain lightweight without heavy third-party packages and preserve copyability inside `SelectionArea`.

---

### RC-A3 [CONFIRMED — HIGH]: Truncated JSON Wrapper Leaks Into Rendered Markdown in Conversational RAG
- **File / Class / Function:** `mobile/lib/features/rag/data/hybrid_rag_engine.dart` → `_verifyAndBuildResponse` (lines 945–999) called from `answerConversational` (line 886).
- **Current Behavior:** When `maxTokens` truncates a JSON-formatted LLM response mid-string (or model writes unescaped quotes), `jsonDecode` throws and `allowUnformattedFallback: true` renders raw `{"abstained": false, "answer": "### ...` literally in `RichMarkdownMessage`.
- **Proven Root Cause:** `_verifyAndBuildResponse` jumps directly to `answer: cleaned` without first attempting partial JSON `"answer"` field extraction or stripping incomplete JSON envelopes when `allowUnformattedFallback == true`.
- **Evidence:** Directly observed in `hybrid_rag_engine.dart:867-868, 962-989`.
- **Proposed Fix:** Add targeted JSON-envelope recovery (`_tryRecoverPartialJsonAnswer(cleaned)` unescaping partial `"answer"` string) or switch `answerConversational` Scenario C to delimiter/stream-safe framing (`ANSWER:` + `CITATIONS_JSON:`) instead of wrapping full Markdown inside a fragile JSON string literal!
- **Risks:** Must preserve strict `answerGrounded()` rejection behavior (`allowUnformattedFallback: false`) so `phase6` hallucination/JSON-gate tests remain 100% green.

---

### RC-A4 [CONFIRMED — MEDIUM]: Citation Strings Scramble BiDi Punctuation & Unparsed Equations Clutter Prose
- **File / Class / Function:** `mobile/lib/features/professor/domain/professor_models.dart` (`ProfessorSourceFormatter.formatCitationLine`, lines 369–372) & `rich_markdown_message.dart` (no math/LaTeX block/inline formatting).
- **Current Behavior:** Arabic locators (`ص 3`), English filenames (`notes.pdf`), and quoted excerpts share one unisolated `Text(...)` string; `$$...$$` / `$...$` equations render literal `$` signs and raw `\frac`, `\sum` commands.
- **Proposed Fix:** Wrap `documentTitle`, locator badge, and `sourceQuote` with Unicode BiDi isolates (`\u2068...\u2069`) or separate UI `Chip`/`Text` widgets; style block equations cleanly (`selectable monospace/italic card`) and format inline Unicode math cleanly offline without adding LaTeX WebViews.

---

## PART II — Document Extraction & Quality Root Causes

### RC-B1 [CONFIRMED — CRITICAL]: False-Success Acceptance of Garbled Native-Text PDFs & Missing PDF-to-OCR Escalation
- **File / Class / Function:**
  - `mobile/lib/features/extraction/data/digital_pdf_extractor.dart` → `DigitalPdfExtractor._isGarbledFontText` (lines 675–691) & `extract` (lines 144–225)
  - `mobile/lib/features/knowledge_base/presentation/document_import_actions.dart` → `DocumentImportActions.pickAndImportFile` (lines 343–371)
  - `mobile/lib/features/knowledge_base/data/content_coverage_analyzer.dart` → `ContentCoverageAnalyzer.analyzeDocument` (lines 130–145)
- **Current Behavior:**
  1. `_isGarbledFontText` only checks `U+FFFD`, PUA (`U+E000–U+F8FF`), and `< 0x20` (`>= 10%` threshold). Mojibake mapped onto ASCII/Latin-1 codepoints (`!"#$%`, `ÃØÙ`), detached single Arabic characters (`ا ل ن ظ ا م`), and reversed RTL strings pass as `100%` valid `ExtractionUnitStatus.extractedText`!
  2. Even when `DigitalPdfExtractor` properly flags `needsOcr` (`WARN_SCANNED_PAGE_NEEDS_OCR` / `WARN_ARABIC_FONT_GARBLE`), `DocumentImportActions.pickAndImportFile` only checks `imageExtensions` / `audioExtensions` (`lines 343-355`) and shows `"Document imported, extracted, and indexed successfully!"` for `.pdf`!
  3. Downstream consumers (`HybridRagEngine`, `AiFlashcardGeneratorService`, `QuizGenerationService._loadFactPool`, `ProfessorModeService`) ingest low-quality/garbled chunks without filtering `extractionConfidence` or blocking unverified files.
- **Evidence:** Directly observed in `digital_pdf_extractor.dart:173-189, 675-691`, `document_import_actions.dart:343-370`, `quiz_generation_service.dart:419-422`.
- **Impact:** Directly explains the user's core issue #2 ("بعض الملفات ينتج عنها نص غير قابل للقراءة، ومع ذلك قد يتعامل التطبيق معه على أنه استخراج ناجح").
- **Proposed Fix:** Build `ExtractionQualityEvaluator` (multi-signal character validity + Arabic word integrity + mojibake signature + symbol ratio + avg token sanity), downgrade failed pages to `needsOcr` with explicit warning codes, add native Android `PdfRenderer` page-to-image bridge + cloud/local `HybridOcrService` flow for flagged PDF pages, show honest warning snackbars/banners in UI, and gate RAG/Quiz/Generator/Professor against `extractionConfidence < 0.5`.

---

### RC-B2 [CONFIRMED — CRITICAL]: Pure-Dart PDF Parser Misses Modern `/ObjStm`, Parent `/Resources`, Nested Dicts & Full CMap Ranges
- **File / Class / Function:** `mobile/lib/features/extraction/data/digital_pdf_extractor.dart` → `_parseObjects` (lines 228–263), `_pageHasImageXObject` (332–355), `_resolvePageFontCmaps` (377–402), `_parseCMap` (404–439), `_extractTextFromContentStream` (462–544), `_decodeHexString` (606–622).
- **Current Behavior & Proven Root Causes:**
  1. `_parseObjects` ignores `/Type /ObjStm` object streams used in PDF 1.5+ (Word, Google Docs, LaTeX), losing `/Font` & `/ToUnicode` definitions cleanly packed in object streams.
  2. `_resolvePageFontCmaps` & `_pageHasImageXObject` use `<<([^>]*)>>` regex that stops prematurely on nested `<<...>>` dictionaries and never walks parent `/Type /Pages` inherited `/Resources`.
  3. `_extractTextFromContentStream` uses an arbitrary `globalCmaps.values.first` fallback when per-page font lookup misses — applying the wrong font CMap to text!
  4. `_parseCMap` ignores `beginbfrange [<...> <...>]` destination arrays, and `_decodeHexString` fails 2-byte `/Identity-H` CID glyphs when `codeHexWidth` defaults to `2`.
  5. Form XObjects (`/Subtype /Form`) & PNG-predictor/ASCII85 streams are unsupported.
- **Proposed Fix:** Either upgrade PDF text extraction cleanly using a balanced dictionary parser + `/ObjStm` stream expansion + parent `/Resources` inheritance + full CMap `beginbfrange [...]` array support + Form XObject recursion, **OR** integrate an inspected native/Dart PDF text+render bridge (Android native `PdfRenderer` for OCR + PDFium/Syncfusion/fixed ISO parser — subject to user approval in WP-E!).

---

### RC-B3 [CONFIRMED — HIGH]: Unhandled Arabic Presentation Forms (`FB50–FEFF`), Missing Spatial/Visual RTL Reordering & Detached Arabic Glyphs
- **File / Class / Function:**
  - `mobile/lib/features/nlp/domain/text_preprocessor.dart` → `normalizeForSearch` (lines 44–53) & `_countScripts` (lines 79–93)
  - `mobile/lib/features/extraction/data/digital_pdf_extractor.dart` → `_extractTextFromContentStream` (471–541) & `_extractTjArray` (624–656)
- **Current Behavior:**
  1. `DigitalPdfExtractor` does not map Arabic Presentation Forms-A/B (`U+FB50–U+FEFF`, e.g., `ﻻ`, `ﻋ`, `ﺏ`) back to canonical Arabic `U+0621–U+064A` (NFKC/lookup).
  2. Worse: `TextPreprocessor.normalizeForSearch` strips everything matching `[^\u0600-\u06FFa-z0-9\-\s]`, **deleting all Presentation-Form Arabic characters cleanly to spaces during lexical indexing** and tagging such pages as `DetectedLanguage.unknown`!
  3. Stream-sequential `BT ... ET` extraction ignores `Tm` (`x, y`) positioning, scrambling multi-column PDFs and visual-order (LTR-reversed) Arabic runs, while `TJ` negative kerning threshold `-180` splits connected Arabic glyph chunks (`"ا ل م..."`).
- **Evidence:** Directly observed in `text_preprocessor.dart:40-92` and `digital_pdf_extractor.dart:471-541, 643-651`.
- **Proposed Fix:** Add deterministic Arabic Presentation Forms canonicalizer (`FB50–FEFF` -> base Arabic) + Tatweel stripping on PDF output + `(x, y)` `Tm`/`Td` line/column grouping + visual-to-logical Arabic order heuristic verified via quality gate + smarter `TJ` kerning word-break threshold for Arabic scripts!

---

### RC-B4 [CONFIRMED — MEDIUM-HIGH]: DOCX Structural & Duplicate-Text Gaps (`mc:AlternateContent`, Localized Headings, Numbering, Merged Cells)
- **File / Class / Function:** `mobile/lib/features/extraction/data/docx_extractor.dart` → `extract` (lines 53–198), `_extractParagraphText` (lines 223–238), `_detectHeadingLevel` (lines 240–268).
- **Proven Root Causes:**
  1. `pEl.descendants` walks into both `<mc:Choice>` AND `<mc:Fallback>`, **duplicating text inside modern Word shapes/textboxes twice**.
  2. `<w:sdt>` structured content controls (used by Word TOCs/callouts) directly under `w:body` are skipped because `for (final child in body.childElements)` checks only `p` and `tbl`!
  3. `_detectHeadingLevel` checks only `r'^[Hh]eading\s*([1-6])$'` + `outlineLvl`, missing localized Word styles (`عنوان 1`, `Titre 1`) defined in `word/styles.xml`.
  4. `word/numbering.xml` / `w:numPr` list labels are dropped; `w:gridSpan`/`w:vMerge` table merges are unmapped; entire `rows` matrix duplicates payload inside `sourceLocatorJson`.
- **Note on DOCX Garbled Text (HYPOTHESIS needing user sample file verification):** Standard OOXML `.docx` is UTF-8 XML (`utf8.decode`), so `.docx` itself rarely produces mojibake unless the source document genuinely stored ASCII-mapped legacy Arabic fonts (e.g., `AXtManal` / `Bader` / `Traditional Arabic legacy symbol font`) or text stored inside embedded images (`w:drawing` / `WARN_EMBEDDED_VISUAL_NEEDS_VISION` never sent to OCR!). Both hypotheses should be checked once real failing user `.docx` files are added to the benchmark!

---

### RC-B5 [CONFIRMED — MEDIUM]: Legacy CP1256 / UTF-16 Failure on TXT/CSV, PPTX SmartArt & Chunker Overlap Metadata Mismatch
- **Files / Functions:**
  - `csv_extractor.dart:17` & `txt_markdown_extractor.dart:17` (`utf8.decode(bytes, allowMalformed: false)` fails completely on Windows-1256 CP1256 & UTF-16 Arabic files).
  - `pptx_extractor.dart:73-108` (`<mc:AlternateContent>` duplication + unextracted `ppt/diagrams/data*.xml` SmartArt text).
  - `xlsx_extractor.dart:230` (`<rPh>` phonetic text concatenated inside `<si>` shared strings; banner row header misuse).
  - `structure_aware_chunker.dart:54-78` (computes `overlapPrefix` and tags `has_overlap_context: true`, without prepending `overlapPrefix` into emitted `combinedRaw`).

---

## PART III — Explicit Separation of Proven Root Causes vs Hypotheses

| Item | Classification | Why |
|---|---|---|
| `WidgetSpan` + missing paragraph BiDi direction + broken bold/code regex + unparsed table cells + truncated JSON fallback leak | **PROVEN** | Observed directly in `rich_markdown_message.dart` & `hybrid_rag_engine.dart`. |
| Missing `/ObjStm`, broken `/Font <<>>` regex, missing parent `/Resources`, arbitrary `globalCmaps.first`, ignored `beginbfrange [...]`, `Presentation Forms` stripped by `TextPreprocessor`, `<10% FFFD` weak garble gate, no PDF->OCR hook | **PROVEN** | Observed directly in `digital_pdf_extractor.dart`, `text_preprocessor.dart`, `document_import_actions.dart`. |
| DOCX `<mc:AlternateContent>` duplication, skipped `<w:sdt>`, missing `styles.xml`/`numbering.xml`; PPTX SmartArt gap; CSV/TXT UTF-8-only crash on CP1256; Chunker overlap metadata mismatch | **PROVEN** | Observed directly in `docx_extractor.dart`, `pptx_extractor.dart`, `csv_extractor.dart`, `structure_aware_chunker.dart`. |
| Specific failing user DOCX producing garbled characters (legacy `AXt`/symbol font vs un-OCR'd inline `w:drawing` image vs malformed XML encoding) | **HYPOTHESIS (Needs Sample Inspection)** | Standard Word `.docx` saves UTF-8 XML; reproducing the exact user `.docx` failure requires inspecting a sample failing `.docx` file. |
| Visual LTR-reversed glyph ordering frequency across user's Arabic PDFs vs CID CMap failure frequency | **HYPOTHESIS (Needs Benchmark Corpus)** | Reproducibility percentages depend on inspecting actual user PDF generators (Word vs LaTeX vs PDF printers vs CamScanner). |
