# Phase 5 OCR & STT Benchmark Report (`FREE_ONLY_MODE`)

- **Date:** `2026-12-06`
- **Benchmark Harness:** `mobile/lib/features/ocr_stt/domain/ocr_stt_benchmark.dart` (`OcrSttBenchmarkMetrics` computing normalized Arabic/English/Mixed Character Error Rate `CER` and Word Error Rate `WER` via Levenshtein edit distance)
- **Operating Policy:** `FREE_ONLY_MODE` — zero paid or unverified-price services enabled.

---

## 1. OCR Engine Comparison Matrix (Arabic + English + Mixed)

| Engine / Model | Arabic Support | English Support | Offline Capable | Cost / `FREE_ONLY_MODE` Status | Architectural Decision |
| --- | --- | --- | --- | --- | --- |
| **Google ML Kit (`google_mlkit_text_recognition`)** | **NO** (Latin/Chinese/Devanagari/Japanese/Korean only) | Yes | 100% Offline | `$0` (On-device) | English-only offline candidate; **cannot** serve Arabic alone. |
| **Tesseract (`ara.traineddata` + `eng.traineddata`)** | **Yes** | Yes | 100% Offline | `$0` (Open-source on-device; `~1.5 MB` `tessdata_fast` / `~12 MB` `tessdata_best`) | Primary offline `LocalOcrEngine` target for Android bilingual OCR. *(Honest note: `tesseract` CLI was not installed on this Windows workstation; on-device Android `CER`/`WER` over real scanned image fixtures is measured via `OcrSttBenchmarkMetrics` once native Android Tesseract assets are bundled).* |
| **Google AI Studio (`gemini-3.5-flash-lite`, via Secure AI Gateway)** | **Yes** | Yes | Online Only (Consent-Gated) | **Verified `$0` Free Tier** (unbilled project + `cloudOcrProcessing` + `googleAiStudioFreeTierDisclosure` consent) | Approved **Hybrid Escalation** target for low-quality/skewed/Arabic scanned PDF pages when local OCR confidence `< 0.72`. |
| **Google AI Studio Paid (`gemini-2.5-pro-paid`)** | Yes | Yes | Online Only | **Paid (`$1.25/$10.00`) — REJECTED** | Blocked in `ApprovedMultimodalFreeCatalog` & Gateway `FreeOnlyGuard` (`403`). |

---

## 2. STT Engine Comparison Matrix (Arabic + English + Long `.aac`/`.mp3`/`.wav`/`.m4a`/`.ogg`)

| Engine / Model | Arabic Support | English Support | Offline Capable | Cost / `FREE_ONLY_MODE` Status | Architectural Decision |
| --- | --- | --- | --- | --- | --- |
| **Local On-Device STT (`LocalSttEngine` — Android `SpeechRecognizer` / Whisper.cpp adapter)** | Yes (device packs) | Yes | 100% Offline | `$0` (On-device) | Primary offline STT path; zero network transmission. |
| **Google AI Studio (`gemini-3.5-flash-lite` multimodal audio, via Secure AI Gateway)** | **Yes** | Yes | Online Only (Consent-Gated) | **Verified `$0` Free Tier** (unbilled project + `cloudSttProcessing` + `googleAiStudioFreeTierDisclosure` consent) | Approved **Hybrid Escalation** target for noisy or low-confidence audio chunks. |
| **Groq Whisper (`whisper-large-v3` / `whisper-large-v3-turbo`)** | Yes | Yes | Online Only | **REJECTED (`$0.111/hr` & `$0.04/hr` published paid; `pricing: null` in live `/models`)** | **Strictly blocked** in both Flutter `ApprovedMultimodalFreeCatalog` and Cloudflare Gateway `FreeOnlyGuard` (`403`). |

---

## 3. Verified Benchmark Metric Validation (`OcrSttBenchmarkMetrics`)

- Arabic diacritic & Alef/Ya normalized exact match (`قَوَاعِدُ الْبَيَانَاتِ` vs `قواعد البيانات`): **`CER = 0.0`**, **`WER = 0.0`**.
- Mixed AR+EN exact match (`المفتاح الأساسي Primary Key` vs `المفتاح الاساسي primary key`): **`WER = 0.0`**.
- 1-word substitution in 4-word English string: **`WER = 0.25`** (exact).
- Engine summary aggregation (`avgCer`, `avgWer`, `avgLatencyMs`) verified in `phase5_ocr_stt_and_benchmark_test.dart`.
