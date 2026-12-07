# PHASE 2 — CONTENT COVERAGE ANALYZER REPORT

- **Implementation:** [`mobile/lib/features/knowledge_base/data/content_coverage_analyzer.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/knowledge_base/data/content_coverage_analyzer.dart)
- **Test Suite:** [`mobile/test/integration/phase2_coverage_search_and_jobs_test.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/test/integration/phase2_coverage_search_and_jobs_test.dart)

## Tracked Coverage & Integrity Dimensions
1. **Source Unit Accounting:** Compares `documents.totalUnits` against `document_unit_reports` indices (`1..totalUnits`) to detect any `missingUnitIndices`.
2. **Non-Extractable Visibility (`hasNonExtractableContent`):** Separately counts `extractedSourceUnits` vs `nonExtractableUnits` (`needs_ocr`, `needs_vision_ai`, `needs_stt`, `unsupported_or_failed`). **A coverage ratio NEVER implies missing/non-extractable content was preserved.**
3. **Section & Table Coverage:** Tracks `totalSections`, `coveredSections`, `uncoveredSectionIds`, `totalChunks`, and `tableChunksCount`.
4. **Language Slice Tracking:** Breaks down all chunks by `'ar'`, `'en'`, `'mixed'`, and `'unknown'`.
5. **Anomaly Detection (`isStructurallyConsistent`):**
   - `missingUnitIndices`: Unreported unit numbers.
   - `duplicateChunkIndices`: Duplicate `(rawText, sourceLocatorJson)` SHA-256 fingerprints.
   - `incompleteChunkIds`: Chunks with empty `rawText` or `tokenCountEst <= 0`.
   - `inconsistentLocatorChunkIds`: Chunks with empty or unparseable `sourceLocatorJson`.

## Verification Results
- Clean bilingual AR+EN Markdown document: `isStructurallyConsistent == true`, `hasNonExtractableContent == false`, `2/2` sections covered, both `ar` and `en` slices populated.
- Ingested `.png` image: `hasNonExtractableContent == true`, `nonExtractableUnits == 1` (explicitly prevents claiming full preservation).
- Deliberately injected duplicate chunk + empty/invalid-JSON locator chunk: all 3 anomalies accurately surfaced (`duplicateChunkIndices: [99]`, `incompleteChunkIds: ['bad-loc-chunk']`, `inconsistentLocatorChunkIds: ['bad-loc-chunk']`).
