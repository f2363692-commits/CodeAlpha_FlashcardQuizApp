# Multimodal Import (OCR & STT) Implementation Report

**Date:** 2026-12-07  
**Scope:** Wired existing `HybridOcrService`, `HybridSttService`, `AudioSegmentSplitter`, and `OcrSttIngestionService` into `DocumentImportActions` with explicit Privacy Consent and idempotent retry — without duplicating OCR/STT services, adding external packages, modifying FSRS-5/Flashcards, or modifying the Cloudflare Gateway.

---

## 1. Architecture & Files Changed
1. **`mobile/lib/features/ocr_stt/data/ocr_stt_ingestion_service.dart`**
   - Added `processImageDocument(...)` for `.jpg`, `.jpeg`, `.png`, `.webp` using existing `HybridOcrService` (`FREE_ONLY_MODE`, preserves original file, stores `ocr_page` chunks with `source_locator_json` and `document_unit_reports`, and indexes into `LexicalSearchEngine`).
   - Added `processAudioDocument(...)` for `.mp3`, `.wav`, `.m4a`, `.aac`, `.ogg` using existing `AudioSegmentSplitter` + `HybridSttService` (chunk-by-chunk transcription with `[start_ms, end_ms]` source locators, `stt_transcript_segment` chunks, `document_unit_reports`, and lexical indexing).
   - Both methods clear previous OCR/STT chunks and unit reports for that `documentId` inside a transaction before inserting new outcomes, guaranteeing idempotent retries with zero duplicate documents or chunks.
2. **`mobile/lib/app/providers.dart`**
   - Added `hybridOcrServiceProvider` and `hybridSttServiceProvider` wired to `secureAiGatewayClientProvider` (verified `$0` `google_ai_studio:gemini-3.5-flash-lite`), alongside honest local fallback stubs (`supportsArabic=false, supportsEnglish=false` until an on-device native OCR/STT engine is bundled) so consent-gated cloud escalation handles both Arabic and English seamlessly.
3. **`mobile/lib/features/knowledge_base/presentation/document_import_actions.dart`**
   - Updated `pickAndImportFile()` to return `Future<String?>` (`documentId`) and automatically invoke `runMultimodalExtraction(...)` whenever an image (`.jpg`, `.jpeg`, `.png`, `.webp`) or audio file (`.mp3`, `.wav`, `.m4a`, `.aac`, `.ogg`) is imported.
   - Enforced explicit `PrivacyConsentService` dialog (`cloudOcrProcessing` / `cloudSttProcessing` + `aiProcessing` + `externalProviderSharing` + `googleAiStudioFreeTierDisclosure`) before any cloud upload. Declining consent saves the original file locally without any cloud network request.
   - Never marks extraction as successful solely because the file was saved; failures keep the original file intact and show an explicit SnackBar with a **Retry (`إعادة المحاولة`)** action.
4. **`mobile/lib/features/ai_generator/presentation/ai_generator_tab.dart` & `mobile/lib/features/interactive_quiz/presentation/interactive_quiz_tab.dart`**
   - Updated callers of `pickAndImportFile()` / `showPasteNotesDialog()` for the `Future<String?>` return type.
5. **Gateway Changes:** **None.** Existing `/v1/ai/multimodal` (`FREE_ONLY_MODE`) already supports image OCR and audio STT; Gateway tests remained `15/15` passing.
