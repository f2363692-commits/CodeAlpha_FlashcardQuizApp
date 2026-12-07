# Regression & Source Isolation Test Plan

**Status:** **PROPOSED TEST PLAN — AWAITING OWNER APPROVAL**  
**Test Data Policy:** 100% synthetic, uniquely tokenized test documents (`ALPHA_QUANTUM_991`, `BETA_BOTANY_882`, `GAMMA_SHARED_773`). Real user documents are **never** used in automated tests.

---

## 1. Mandatory Source Isolation Scenarios (Scenarios A–H)

| Scenario | Test Steps | Pass Criteria |
|---|---|---|
| **Scenario A** | Create Conversation A (`[]` initial sources). Upload synthetic `document_A` (token `ALPHA_QUANTUM_991`) inside A. Query A for `ALPHA_QUANTUM_991`. | A links ONLY `document_A` in `conversation_documents`; retrieval & citations return `document_A`. |
| **Scenario B** | Create Conversation B (`[]` initial sources). Upload synthetic `document_B` (token `BETA_BOTANY_882`) inside B. Query B for `BETA_BOTANY_882`. | B starts empty, then links ONLY `document_B`; retrieval returns `document_B` only (zero chunks from `document_A`). |
| **Scenario C** | Inside Conversation B, ask specifically for `ALPHA_QUANTUM_991` (exists only in `document_A`). | FTS5, BM25, Vector, and Hybrid RAG return `0` chunks from `document_A`; assistant answers generally without documents or abstains, with **0 citations to `document_A`**. |
| **Scenario D** | Detach `document_A` from Conversation A (and/or delete Conversation A). | Conversation B's link to `document_B` and messages are 100% unaffected; shared files remain on disk while other links exist. |
| **Scenario E** | Close `AppDatabase` and reopen (simulating full app restart). | Conversation A & B document links, titles, and messages persist with 100% isolation intact. |
| **Scenario F** | Independently invoke `SqliteFts5LexicalEngine.search()`, `DartBm25TableLexicalEngine.search()`, `LocalVectorStoreService.semanticSearch()`, and `HybridRagEngine.retrieve()` with (1) `documentIds = {docB}`, (2) `documentIds = {}` (empty set). | `{docB}` returns ONLY `docB` chunks; `{}` returns **`[]` (empty list)** — NEVER leaks global documents! |
| **Scenario G** | Explicitly share `document_C` (`GAMMA_SHARED_773`) into both Conversation A and Conversation B via `attachDocument(..., linkSource: 'explicit_share')`. Detach `document_C` from A. | Both A and B retrieve `document_C` after explicit share; detaching from A removes it from A ONLY while B still retrieves `document_C` and file stays intact. |
| **Scenario H** | Create Study Assistant session with `document_A` and Generator flow with `document_B`. | Study Assistant retrieves ONLY `document_A`; Generator targets ONLY the user-selected document; zero cross-leakage between Chat, Study Assistant, and Generator. |

---

## 2. Database Migration & Protection Tests
- **`v6 -> v7` Migration Test:** Seed a real `v6` SQLite DB containing Decks, Flashcards, FSRS-5 states, ReviewLogs, Documents, and ChatConversations (`selected_document_ids_json`), upgrade to `v7`, assert:
  - 100% of Decks, Flashcards, FSRS-5 states, and ReviewLogs unchanged.
  - `conversation_documents` backfilled cleanly for valid active document IDs only.
  - `PRAGMA foreign_key_check` returns 0 violations; `PRAGMA integrity_check` returns `ok`; WAL mode enabled.

---

## 3. Modern Chat & Study Assistant UX Widget Tests
- **RTL & LTR Layout:** Render AI Chat and Study Assistant in Arabic (`Locale('ar')`, `TextDirection.rtl`) and English (`Locale('en')`, `TextDirection.ltr`) at `320x568` (small phone) and `412x915` with zero `RenderFlex` overflow.
- **Dark & Light Theme:** Verify contrast and rendering in both `ThemeMode.light` and `ThemeMode.dark`.
- **Markdown & Code Blocks:** Verify headings, lists, pipe tables, fenced code blocks + Copy button, and per-message Copy/Regenerate/Stop controls.
- **Conversation Management:** Verify New Chat (0 sources), Auto-Title on first message, Rename dialog, Delete confirmation, and Source Chip preview/remove.
- **Study Assistant 5 Modes:** Verify all 5 chips (`Explain`, `Simplify`, `Ask Material`, `Compare`, `Summarize Section`), per-session source chips, and multi-turn history.

---

## 4. Full Regression Gate
- `flutter analyze --no-pub` → `0` issues.
- `flutter test --no-pub -j 1` → 100% pass (existing `99` tests + all new isolation, migration, and UX tests).
- Gateway `npx tsc --noEmit` & `npx vitest run` → `15/15` pass (unchanged).
