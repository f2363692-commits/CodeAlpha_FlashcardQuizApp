# Source Isolation Test Results (Scenarios A–H)

**Date:** 2026-12-07  
**Suite:** `flutter test --no-pub -j 1` (**`105 / 105` passed**)  
**Data Policy:** 100% synthetic uniquely tokenized documents (`ALPHA_QUANTUM_991`, `BETA_BOTANY_882`, `GAMMA_SHARED_773`) in an isolated temporary on-disk SQLite DB (`test/integration/source_isolation_and_migration_v7_test.dart` & `test/widget/modern_chat_and_markdown_test.dart`). Zero real user data touched.

---

## Results Matrix (Real On-Disk SQLite, FTS5, BM25, Float32 Vector Store & Hybrid RAG)

| Scenario | Description | Result | Observed Evidence |
|---|---|---|---|
| **Scenario A** | Conv A starts empty despite existing docs; uploads `docA`; retrieves `docA` | **PASS** | `getConversationDocumentIds(convA)` was `[]` before attach, `[docA]` after attach; RAG + Float32 vector returned only `docA`. |
| **Scenario B** | Conv B starts empty; uploads `docB`; retrieves ONLY `docB` | **PASS** | `getConversationDocumentIds(convB)` was `[docB]`; RAG hits all belonged to `docB`. |
| **Scenario C** | Ask in Conv B for `ALPHA_QUANTUM_991` (only in `docA`, even with `docA` queryVector) | **PASS** | Cross-query hits referencing `docA` = `0` (`isEmpty`). |
| **Scenario D** | Detach `docA` & delete Conv A | **PASS** | Conv B retained `[docB, docC]` and `docB` untouched. |
| **Scenario E** | Close SQLite DB & reopen (full restart simulation) | **PASS** | Conv A remained deleted; Conv B kept `[docB, docC]`; Study Session kept `[docA]`. |
| **Scenario F** | Empty-set `{}` test independently on FTS5, BM25, Vector Search & Hybrid RAG | **PASS** | All 4 engines returned `[]` (zero global leaks!) when given `documentIds = []/{}`. |
| **Scenario G** | Explicit user share of `docC` into A & B, then detach from A | **PASS** | Both retrieved `docC`; after detaching from A, B still linked `docC`, `deleteDocumentIfUnreferenced(docC)` returned `false`, and file remained on disk. |
| **Scenario H** | Study Assistant session isolation (`sessionType: 'study_assistant'`) vs Chat & Generator | **PASS** | Study session kept isolated `[docA]`; `listConversations(sessionType: 'chat')` excluded it; Widget test verified New Chat starts with 0 sources even with `global-doc-999` in DB. |
| **Migration v6 → v7** | Real on-disk v6 -> v7 upgrade preserving FSRS-5 & excluding polluted JSON | **PASS** | `conv-polluted` got `0` links; `conv-cited` got `doc-1` only; FK check & integrity check `ok`. |
