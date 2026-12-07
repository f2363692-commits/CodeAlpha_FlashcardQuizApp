# Post-Fix Physical Device Acceptance Report (Samsung SM-S928B)

**Date:** 2026-12-07  
**Physical Device:** Samsung Galaxy S24 Ultra — `SM-S928B` (Serial: `R5CWC4KJJ2F`, Android API `37`)  
**Package:** `com.flashcardquiz.flashcard_quiz_app`  
**APK Artifact:** [app-debug.apk](file:///E:/Flashcard%20Quiz%20App/mobile/build/app/outputs/flutter-apk/app-debug.apk)  
**Raw Probe Evidence:** [sm_s928b_probe_result.json](file:///E:/Flashcard%20Quiz%20App/scratch/postfix/sm_s928b_probe_result.json)

---

## 1. Live Device Runtime & Non-Destructive DB Check

Executed directly on `SM-S928B` (`R5CWC4KJJ2F`) with Wi-Fi and mobile data disabled (`ping -c 1 -W 2 8.8.8.8` → `connect: Network is unreachable`), then connectivity restored immediately after probe completion:

| Metric | Expected | Actual on `SM-S928B` | Status |
|---|---|---|---|
| `platform` | `android` | `android` | **PASS** |
| `live_db.user_version` | `6` | `6` | **PASS** |
| `live_db.journal_mode` | `wal` | `wal` | **PASS** |
| `live_db.fk_violations` | `0` | `0` | **PASS** |
| `live_db.review_logs` delta | `0` (`before == after`) | `0 -> 0` | **PASS** |
| `probe_review_logs_count` | `0` | `0` | **PASS** |
| `logcat` (`flutter:E`, `AndroidRuntime:E`) | `0` errors | `0` errors | **PASS** |

---

## 2. Consolidated Acceptance Matrix (Tests A–E)

| Test ID | Category | Exact Input / Scenario | Expected Result | Actual Result | Pass / Fail |
|---|---|---|---|---|---|
| **A1** | Arabic Retrieval (`ال` stripped) | `"ما هو تمثيل ضوئي؟"` | Retrieve photosynthesis passage from `الأحياء الخلوية`; `abstained = false` | `retrieved_count = 1`, `abstained = false`, excerpt: `"التمثيل الضوئي عملية حيوية تحدث في البلاستيدات الخضراء..."`, `citations = 1` | **PASS** |
| **A2** | Arabic Prefixes/Suffixes (`ب`/`ل` + plural) | `"ماذا يحدث بالبلاستيدات لإنتاج الجلوكوز؟"` | Retrieve chloroplast/glucose passage; `abstained = false` | `retrieved_count = 2`, `abstained = false`, `citations = 2` | **PASS** |
| **A3** | Arabic Hamza & Ta-Marbuta (`أ`/`إ`→`ا`, `ة`→`ه`) | `"احماض نوويه ومعلومات وراثيه"` | Retrieve DNA/RNA nucleic acids passage; `abstained = false` | `retrieved_count = 1`, `abstained = false`, excerpt: `"الأحماض النووية (DNA و RNA) تخزن المعلومات الوراثية..."`, `citations = 1` | **PASS** |
| **A4** | Negative Abstention (Absent Answer) | `"ما هي عاصمة البرازيل في أمريكا الجنوبية؟"` | `retrieved_count = 0`, `abstained = true`, `citations = 0` | **Initial run FAILED** (`retrieved_count = 2` due to Arabic stopwords `"هي"`/`"في"` in FTS5 OR query). **Fixed** in [hybrid_rag_engine.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/rag/data/hybrid_rag_engine.dart) → **Re-run on SM-S928B PASSED**: `retrieved_count = 0`, `abstained = true`, `citations = 0` | **PASS** (after fix) |
| **B1** | General Document Intent | `"لخص المستند"` | Grounded passages from uploaded doc; `abstained = false` | `retrieved_count = 3`, `abstained = false`, `top_doc_title = "الأحياء الخلوية"`, `citations = 3`, `follow_ups = 3` | **PASS** |
| **B2** | General Document Intent | `"اشرح لي الملف"` | Grounded passages from uploaded doc; `abstained = false` | `retrieved_count = 3`, `abstained = false`, `top_doc_title = "الأحياء الخلوية"`, `citations = 3`, `follow_ups = 3` | **PASS** |
| **B3** | General Document Intent | `"ما أهم النقاط؟"` | Grounded passages from uploaded doc; `abstained = false` | `retrieved_count = 3`, `abstained = false`, `top_doc_title = "الأحياء الخلوية"`, `citations = 3`, `follow_ups = 3` | **PASS** |
| **B4** | General Document Intent | `"استخرج أهم المفاهيم"` | Grounded passages & key terms from uploaded doc; `abstained = false` | `retrieved_count = 3`, `abstained = false`, `citations = 3`, `key_terms` extracted via RAKE | **PASS** |
| **C1** | Offline Chat & Restart Persistence | Wi-Fi & Mobile Data disabled (`Network is unreachable`); ask `"اشرح لي دور البلاستيدات الخضراء في التمثيل الضوئي"`; close & reopen SQLite DB | User message + offline assistant reply + citations persist across DB close/reopen | `persisted_messages_count = 2`, `roles = ["user", "assistant"]`, `user_message_preserved = true`, `assistant_reply_preserved = true`, `assistant_citations_count = 1` | **PASS** |
| **D1–D2** | Pre-Upload Conversation Auto-Link | Create chat before upload (`0` docs) → upload `biology_arabic.md` → auto-link | `linked_docs_before_upload = 0` → `linked_docs_after_auto_link = 1`; chat retrieves from doc | `linked_docs_before_upload = 0`, `linked_docs_after_auto_link = 1`, retrieval succeeded | **PASS** |
| **D3** | Multi-Doc Scoping (Positive) | Upload `history_arabic.md` (`الحضارة الأندلسية`); query `"قرطبة الأندلسية ومكتباتها"` scoped to `{doc2}` | Returns only `الحضارة الأندلسية`; `abstained = false` | `retrieved_count = 2`, `top_doc_title = "الحضارة الأندلسية"`, `abstained = false`, `citations = 2` | **PASS** |
| **D4** | Multi-Doc Scoping (Isolation) | Query `"البلاستيدات الخضراء ATP"` scoped strictly to `{doc2}` | Returns `0` hits; `abstained = true` (must not leak `doc1`) | `retrieved_count = 0`, `abstained = true`, `citations = 0` | **PASS** |
| **E1** | Arabic RTL UI & Mixed AR/EN Rendering | `Locale('ar')` on compact `360x780` viewport across all 5 primary tabs (`البطاقات`, `المولّد`, `المساعد`, `اختبار`, `المحادثة`) + `SM-S928B` live launch | `TextDirection.rtl`, zero RenderFlex overflow, zero clipped/broken mixed AR+EN layout | Verified in [phase7_quiz_and_appshell_test.dart](file:///E:/Flashcard%20Quiz%20App/mobile/test/integration/phase7_quiz_and_appshell_test.dart) (`TextDirection.rtl` confirmed, `0` overflow exceptions) and live launch on `SM-S928B` (`0` `flutter:E` errors) | **PASS** |

---

## 3. Defect Discovered & Corrected During Verification

- **Finding:** On the initial `SM-S928B` probe run, **A4** (`"ما هي عاصمة البرازيل في أمريكا الجنوبية؟"`) returned `retrieved_count = 2` instead of abstaining because `HybridRagEngine.retrieve(...)` passed unfiltered Arabic stopwords (`"ما"`, `"هي"`, `"في"`) into `SqliteFts5LexicalEngine`, which builds an `OR` query over all tokens.
- **Surgical Fix:** Filtered query tokens through `_tokenizer.tokenize(trimmed, removeStopwords: true)` inside [hybrid_rag_engine.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/rag/data/hybrid_rag_engine.dart) before invoking `_lexical.search(...)` (without modifying `FSRS-5`, repositories, or Phase 2 search parity).
- **Re-Verification:** Rebuilt APK, reinstalled on `SM-S928B`, re-ran the full offline probe → **A4** returned `retrieved_count = 0`, `abstained = true`, `citations_count = 0`, and all `96 / 96` Flutter + `14 / 14` Gateway tests passed.
