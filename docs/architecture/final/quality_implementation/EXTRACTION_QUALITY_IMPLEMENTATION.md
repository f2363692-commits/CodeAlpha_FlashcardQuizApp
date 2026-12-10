# Phase 2: Extraction Quality Gate & Per-Unit Quarantine Report

**Date:** 2026-12-08  
**Project:** Flashcard Quiz App (`E:\Flashcard Quiz App`)  
**Phase:** Phase 2 — Quality Evaluator, Per-Unit Quarantine & Arabic Presentation Forms Normalization  
**Status:** COMPLETED & VERIFIED (`24/24` targeted extraction/quarantine tests pass)

---

## 1. Objectives & Architectural Guarantees

1. **Original File Integrity:** Always preserve raw files on disk (`DocumentStorageService`) and raw extracted text (`document_chunks.raw_text`) for diagnostics without mutating user-imported sources or introducing schema migrations (`schemaVersion = 9` unchanged).
2. **Per-Unit Quarantine (`confidence < 0.45`):** Damaged or garbled pages/chunks are flagged and downgraded rather than falsely marked `extracted`, while healthy units in the same document remain searchable and usable.
3. **Consumer Isolation:** Quarantined units (`extractionConfidence < 0.45`) are excluded from lexical indexing, vector embedding indexing, Hybrid RAG retrieval/fallback, AI Flashcard Generation, Interactive Quiz generation, and Professor Mode profiles.
4. **Canonical Search for Arabic Presentation Forms:** Unicode Arabic Presentation Forms (`U+FB50–U+FDFF`, `U+FE70–U+FEFF`) are counted accurately as Arabic script and canonicalized inside search normalization (`normalized_text`) without destructive global NFKC on `raw_text`.
5. **Honest Import UX:** Partial / `needs_ocr` / `low_quality` / failed documents show an explicit warning `SnackBar` instead of a false green success message.

---

## 2. Implemented Changes

| Component | File | Change Summary |
|---|---|---|
| **Quality Evaluator** | [`extraction_quality_evaluator.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/extraction/data/extraction_quality_evaluator.dart) | Added `ExtractionQualityEvaluator` (`quarantineThreshold = 0.45`) & `ExtractionQualityAssessment` checking: `>= 3%` PUA/FFFD/control chars (`>= 2` chars -> `WARN_LOW_CHAR_VALIDITY`), UTF-8/Latin-1 mojibake (`WARN_ENCODING_MOJIBAKE`), unreadable symbol soup (`WARN_UNREADABLE_SYMBOL_SOUP`), missing script (`WARN_NO_READABLE_SCRIPT`), detached Arabic glyph runs (`WARN_DETACHED_ARABIC_GLYPHS`), reversed visual Arabic non-final `ة` (`WARN_REVERSED_ARABIC_ORDER`), Presentation Forms diagnostics (`WARN_ARABIC_PRESENTATION_FORMS`), and OCR confidence blending. |
| **Arabic Normalization** | [`text_preprocessor.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/nlp/domain/text_preprocessor.dart) | Added `canonicalizeArabicPresentationForms()` using isolated form canonicalization (`U+FB50–U+FEFF`) strictly for normalized search/script classification while keeping `rawText` loss-free; updated `_countScripts` to include Presentation Forms. |
| **PDF Garble Detector** | [`digital_pdf_extractor.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/extraction/data/digital_pdf_extractor.dart) | Delegated `_isGarbledFontText()` to `ExtractionQualityEvaluator` so ASCII symbol-soup/mojibake PDF streams (such as `04_custom_font_garbled.pdf`) are flagged `WARN_ARABIC_FONT_GARBLE` / `needs_ocr` instead of falsely emitted as extracted chunks. |
| **Repository Quality Gate** | [`document_knowledge_repository.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/knowledge_base/data/document_knowledge_repository.dart) | Evaluated every chunk before DB persistence, persisted downgraded `extractionConfidence < 0.45` and `needsVisualAi = true`, added `WARN_QUARANTINED_UNIT`, updated document `extractionStatus` (`needs_ocr` / `low_quality` / `partial`) and `extractedUnits`, and returned the updated `UnifiedExtractionResult` in `DocumentImportOutcome`. |
| **Coverage Diagnostics** | [`content_coverage_analyzer.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/knowledge_base/data/content_coverage_analyzer.dart) | Added `garbledChunkIds` to `ContentCoverageReport` tracking chunks with `extractionConfidence < 0.45` or quarantined text. |
| **Lexical & Vector Search** | [`sqlite_fts5_lexical_engine.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/search/data/sqlite_fts5_lexical_engine.dart), [`dart_bm25_table_lexical_engine.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/search/data/dart_bm25_table_lexical_engine.dart), [`local_vector_store_service.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/rag/data/local_vector_store_service.dart) | Skipped `extractionConfidence < 0.45` chunks during FTS5, BM25, and semantic vector indexing. |
| **RAG / AI Study Assistant** | [`hybrid_rag_engine.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/rag/data/hybrid_rag_engine.dart) | Filtered out `chunk.extractionConfidence < 0.45` in both `retrieve()` and `_arabicAndOverviewFallback()`. |
| **AI Flashcard Generator** | [`ai_flashcard_generator_service.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/ai_generator/data/ai_flashcard_generator_service.dart), [`ai_generator_tab.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/ai_generator/presentation/ai_generator_tab.dart) | Restricted generation & regeneration to healthy chunks (`extractionConfidence >= 0.45`) with explicit `StateError` when all units are quarantined. |
| **Interactive Quiz** | [`interactive_quiz_repository.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/interactive_quiz/data/interactive_quiz_repository.dart), [`quiz_generation_service.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/interactive_quiz/data/quiz_generation_service.dart) | Skipped `extractionConfidence < 0.45` chunks, delegated `_isMostlyGarbled` to `ExtractionQualityEvaluator`, and removed raw `<String>[text]` garbled fallback when no healthy sentences exist. |
| **Professor Mode** | [`professor_mode_service.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/professor/data/professor_mode_service.dart) | Built `ProfessorDocumentProfile` domains, key concepts, and technical hints from healthy chunks only, while surfacing `WARN_QUARANTINED_UNIT` warnings. |
| **Import UX** | [`document_import_actions.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/knowledge_base/presentation/document_import_actions.dart) | Replaced misleading success banner with explicit warning `SnackBar` for `needs_ocr`, `low_quality`, `partial`, and `failed` outcomes. |

---

## 3. Verification Results

Command run in `e:\Flashcard Quiz App\mobile`:
```powershell
flutter test --no-pub -j 1 test/integration/extraction_quarantine_test.dart test/unit/phase1_golden_corpus_extraction_test.dart test/integration/phase2_coverage_search_and_jobs_test.dart
```

- **Result:** `24/24` passed (`All tests passed!`).
- **Key Verified Outcomes:**
  - `04_custom_font_garbled.pdf`: no longer reports `status="extracted"`; reports `0/1` extracted units (`needs_ocr`, `WARN_ARABIC_FONT_GARBLE`), `0` hits in lexical search & RAG, and cleanly throws `StateError` when invoked for quiz or AI flashcard generation.
  - `04b_arabic_presentation_forms.pdf`: preserves raw glyphs in `rawText`, canonicalizes `normalizedText` to `"قواعد البيانات aes-256"`, and retrieves via canonical Arabic search queries.
  - Per-unit mixed document test (`chunk-healthy-1` + `chunk-garbled-2`): `ContentCoverageAnalyzer` isolates `chunk-garbled-2` in `garbledChunkIds`, while Search, Hybrid RAG, Quiz Generation, and Professor Mode serve `chunk-healthy-1` exclusively and expose `WARN_QUARANTINED_UNIT`.
