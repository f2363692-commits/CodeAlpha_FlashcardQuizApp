# OCR & STT Test Results Report

**Date:** 2026-12-07  
**Suite:** `flutter test --no-pub -j 1` (**`105 / 105` passed**)

---

## Clear Distinction: Mock Engine Tests vs. Real SQLite/Storage Integration Tests

### A. Real File Ingestion, SQLite Storage, Splitting & Indexing Tests (`multimodal_import_ocr_stt_test.dart`)
Uses **real temporary PNG and MP3 files on disk**, **real `DocumentStorageService`**, **real `AppDatabase` (SQLite)**, **real `AudioSegmentSplitter`**, **real `OcrSttIngestionService`**, and **real `DartBm25TableLexicalEngine`**, paired with mock `LocalOcrEngine` / `LocalSttEngine` implementations so local extraction works offline deterministically without external native binaries:
1. **Image OCR End-to-End (`PASS`):** Imports a real PNG file -> executes OCR -> preserves original file on disk -> writes `ocr_page` chunk with `sourceLocatorJson` containing `"page":1` -> updates `extractionStatus = 'completed'` -> lexical search finds extracted bilingual Arabic/English text.
2. **Audio STT Multi-Segment, Failure & Idempotent Retry (`PASS`):** Imports a real MP3 file -> first STT run simulates failure (`extractionStatus = 'failed'`, original file preserved, NOT falsely marked completed) -> retry with `estimatedDurationMs: 125000` splits into multiple segments with `[start_ms, end_ms]` locators -> extracts Arabic & English transcript segments -> preserves **1** document record (no duplicate document) and exact segment chunk count (no duplicate chunks) -> sets `extractionStatus = 'completed'`.

### B. Policy, Consent Gate, Noise & Benchmark Tests (`phase5_ocr_stt_and_benchmark_test.dart`) — Mock Gateway / Engines (`MOCK ONLY` for cloud HTTP)
1. Bilingual AR/EN OCR + skewed/low-quality escalation with consent + multi-page Zero Silent Drop + paid model rejection (`PASS`).
2. Chunked `.aac` long audio STT with timestamps + high-noise warning + Groq Whisper rejection (`MultimodalPolicyViolationException`) + E2E Flashcard Generator integration (`PASS`).
3. Arabic, English, and Mixed CER/WER benchmark metrics (`PASS`).

### C. Honest Limitation Documented
- On-device native OCR (Tesseract/ML Kit) and on-device native STT (Whisper.cpp / SpeechRecognizer) are not bundled in APK; real extraction on customer devices uses `HybridOcrService` / `HybridSttService` cloud escalation via `https://flashcardquiz.dpdns.org/v1/ai/multimodal` (`google_ai_studio:gemini-3.5-flash-lite`) after explicit user consent. Real-phone interactive C–G acceptance tests are intentionally paused pending owner review.
