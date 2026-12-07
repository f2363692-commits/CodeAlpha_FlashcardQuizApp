# Phase 6 Test & Regression Report

- **Date:** `2026-12-06`

---

## 1. Automated Verification Summary

| Suite | Command | Result |
| --- | --- | --- |
| Cloudflare Workers Gateway (`FREE_ONLY_MODE` + `/v1/ai/embed`) | `cd gateway && npm run typecheck && npm test` | **`0` TS errors; `14 / 14` passed in `workerd` + D1 + KV** |
| Flutter Static Analysis | `cd mobile && flutter analyze --no-pub` | **`No issues found!` (`6.4s`)** |
| Flutter Full Regression + Phase 6 Suite | `cd mobile && flutter test --no-pub --reporter compact` | **`93 / 93` passed (`52` baseline + `15` Phase 1 + `10` Phase 2 + `5` Phase 3 + `6` Phase 4 + `3` Phase 5 + `2` Phase 6; `0` failed, `0` skipped)** |

---

## 2. Phase 6 Scenarios Verified End-to-End

- Arabic + English Embeddings (`dim` & `‖v‖₂` empirical measurement, Float32 BLOB offline search, Zero-Downtime Reindexing, paid & missing-consent rejection with `0` HTTP calls).
- Hybrid RAG (`Recall@5` & `MRR@10`, document-scoped isolation, pre-LLM abstention with `0` LLM calls, post-LLM fabricated-citation rejection).
- AI Chat (multiple conversations, strict document scoping, **full SQLite close-and-reopen restart persistence**, rename, cascading delete).
- AI Study Assistant (all 5 grounded modes + read-only `FSRS-5` insights).
- Full backward regression across Phases 1–5 (`AppDatabase v2 -> v5` migration, `FSRS-5`, `FlashcardRepository`, `AiFlashcardGeneratorService`, OCR/STT).
