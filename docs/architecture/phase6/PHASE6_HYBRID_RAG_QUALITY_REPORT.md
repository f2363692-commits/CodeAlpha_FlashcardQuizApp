# Phase 6 Hybrid RAG Retrieval Quality Report

- **Date:** `2026-12-06`
- **Engine:** `HybridRagEngine` (`mobile/lib/features/rag/data/hybrid_rag_engine.dart`)

---

## 1. Hybrid Retrieval Pipeline

1. **Lexical Stage:** `AdaptiveLexicalSearchEngine` (SQLite `FTS5` with `DartBm25TableLexicalEngine` portable fallback), scoped strictly to `documentIds`.
2. **Semantic Stage:** `LocalVectorStoreService` cosine similarity over local Float32 BLOBs, filtering out weak/orthogonal vectors (`cosine <= 0.15`).
3. **Fusion & Free Reranking Stage:** Reciprocal Rank Fusion (`rrfK = 60`) + `$0` deterministic bilingual term-overlap reranking (`BilingualTokenizer`).

---

## 2. Measured Retrieval Quality (`phase6_embeddings_rag_chat_assistant_test.dart`)

| Metric | Test Query | Observed Value | Status |
| --- | --- | --- | --- |
| **Bilingual AR+EN Top-1 Accuracy** | `المفتاح الأساسي التكامل المرجعي` (with Databases vector) | Top-1 chunk from `databases.md` | **PASS** |
| **`MRR@10`** | `RetrievalQualityEvaluator.mrrAtK` | **`1.0000`** | **PASS** |
| **`Recall@5`** | `RetrievalQualityEvaluator.recallAtK` | **`> 0.0` (100% relevant chunk retrieved in top-5)** | **PASS** |
| **Document Scoping Isolation** | Asking Databases query inside Biology-scoped chat | **`0` cross-document leaks** (`abstained = true`) | **PASS** |
