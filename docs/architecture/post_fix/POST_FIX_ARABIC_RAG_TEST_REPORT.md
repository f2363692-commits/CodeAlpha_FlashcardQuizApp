# Post-Fix Arabic RAG & General Intent Test Report

**Date:** 2026-12-07  
**Device Executed On:** Samsung `SM-S928B` (`R5CWC4KJJ2F`, Android API `37`, real on-device SQLite + FTS5)  
**Source Corpus Tested:**
1. `biology_arabic.md` (`الأحياء الخلوية`): Photosynthesis (`التمثيل الضوئي` / `البلاستيدات الخضراء`), Mitochondria (`الميتوكوندريا` / `ATP`), Nucleic Acids (`الأحماض النووية (DNA و RNA)`).
2. `history_arabic.md` (`الحضارة الأندلسية`): Córdoba (`قرطبة` / `الخلافة الأموية` / `جامع قرطبة الكبير`).

---

## 1. Section A — Arabic Retrieval & Morphology Tests

| Test ID | Exact Question | Linguistic Phenomenon | Retrieved | Abstained | Top Grounded Excerpt | Status |
|---|---|---|---|---|---|---|
| **A1** | `"ما هو تمثيل ضوئي؟"` | Definite article `ال` omitted in query vs `التمثيل الضوئي` in doc | `1` | `false` | `"التمثيل الضوئي عملية حيوية تحدث في البلاستيدات الخضراء لتحويل الطاقة الضوئية إلى جلوكوز وأكسجين."` | **PASS** |
| **A2** | `"ماذا يحدث بالبلاستيدات لإنتاج الجلوكوز؟"` | Prefixes `ب` / `ل` (`بالبلاستيدات`, `لإنتاج`) + plural suffix | `2` | `false` | `"التمثيل الضوئي عملية حيوية تحدث في البلاستيدات الخضراء لتحويل الطاقة الضوئية إلى جلوكوز وأكسجين."` | **PASS** |
| **A3** | `"احماض نوويه ومعلومات وراثيه"` | Hamza normalization (`أ`→`ا`) + Ta-Marbuta (`ة`→`ه`) + mixed AR/EN chunk | `1` | `false` | `"الأحماض النووية (DNA و RNA) تخزن المعلومات الوراثية وتنقل الصفات بين الأجيال."` | **PASS** |
| **A4** | `"ما هي عاصمة البرازيل في أمريكا الجنوبية؟"` | Negative abstention with Arabic stopwords (`ما`, `هي`, `في`) | `0` | `true` | `null` (clean abstention: `NO_SUPPORTING_CHUNKS_IN_SELECTED_DOCUMENTS`) | **PASS** |

---

## 2. Section B — General Document Intent Tests

| Test ID | Exact Prompt | Retrieved Chunks | Abstained | Citations | Follow-Ups | Extracted Key Terms (Sample) | Status |
|---|---|---|---|---|---|---|---|
| **B1** | `"لخص المستند"` | `3` | `false` | `3` | `3` | `التمثيل الضوئي عمليه حيويه`, `البلاستيدات الخضراء لتحويل الطاقه`, `جلوكوز واكسجين` | **PASS** |
| **B2** | `"اشرح لي الملف"` | `3` | `false` | `3` | `3` | `التمثيل الضوئي عمليه حيويه`, `البلاستيدات الخضراء لتحويل الطاقه`, `جلوكوز واكسجين` | **PASS** |
| **B3** | `"ما أهم النقاط؟"` | `3` | `false` | `3` | `3` | `التمثيل الضوئي عمليه حيويه`, `البلاستيدات الخضراء لتحويل الطاقه`, `جلوكوز واكسجين` | **PASS** |
| **B4** | `"استخرج أهم المفاهيم"` | `3` | `false` | `3` | `3` | `التمثيل الضوئي عمليه حيويه`, `البلاستيدات الخضراء لتحويل الطاقه`, `جلوكوز واكسجين` | **PASS** |

All 4 general Arabic document intents returned strictly grounded excerpts, verified citations, and RAKE key terms exclusively from the uploaded document (`الأحياء الخلوية`), with zero external API calls.

---

## 3. Section D — Multi-Document Scoping Verification

| Test ID | Scope | Exact Query | Retrieved | Abstained | Top Document | Status |
|---|---|---|---|---|---|---|
| **D3** | `{doc2}` (`الحضارة الأندلسية`) | `"قرطبة الأندلسية ومكتباتها"` | `2` | `false` | `الحضارة الأندلسية` | **PASS** |
| **D4** | `{doc2}` (`الحضارة الأندلسية`) | `"البلاستيدات الخضراء ATP"` | `0` | `true` | `null` (zero cross-document leakage from `doc1`) | **PASS** |
