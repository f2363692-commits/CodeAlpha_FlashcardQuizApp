# Phase 6 Embeddings Benchmark Report (`FREE_ONLY_MODE`)

- **Date:** `2026-12-06`
- **Vector Storage Format:** Local SQLite `chunk_embeddings.vector_blob` (IEEE 754 `Float32List` little-endian, `4 bytes / dim`, 100% offline queryable once indexed).

---

## 1. Free Embedding Model Evaluation Matrix

| Composite Key `(provider_id, model_id)` | Arabic + English Multilingual | Pricing / `FREE_ONLY_MODE` Status | Empirical `dim` & `‖v‖₂` Handling | Decision |
| --- | --- | --- | --- | --- |
| `(google_ai_studio, gemini-embedding-001)` | **Yes** (100+ languages including Arabic) | **Verified `$0` Free Tier** (unbilled project + explicit consent) | Gateway `POST /v1/ai/embed` returns exact `observed_dimensions` and `observed_l2_norms` from the actual response; `Float32VectorCodec.normalizeIfNeeded` normalizes ONLY if `|‖v‖₂ - 1.0| > 1e-3`. | **APPROVED & ENABLED** |
| `(openrouter, openai/text-embedding-3-large)` | Yes | **Paid (`$0.13/1M`) — REJECTED** | Blocked client-side (`EmbeddingPolicyException`) and server-side (`403 PAID_MODEL_REJECTED_IN_FREE_ONLY_MODE`). | **REJECTED** |

---

## 2. Verified Technical Metrics

- **Empirical L2 Norm Verification (No Assumptions):** Verified on non-unit vector `[3.0, 4.0]` -> `observed_dimensions = 2`, `observed_l2_norm = 5.0`, `wasAlreadyUnit = false` -> normalized to `[0.6, 0.8]` (`‖v‖₂ = 1.000000`).
- **Zero-Downtime Space Reindexing:** Verified rebuilding from `4-dim` space to `8-dim` space while the prior active space remained queryable, followed by atomic space switch (`activateSpace`).
- **Offline Semantic Search:** `LocalVectorStoreService.semanticSearch(...)` executed with **`0` HTTP calls** after local Float32 BLOB persistence (`cosineScore > 0.95` on matching bilingual vector).
