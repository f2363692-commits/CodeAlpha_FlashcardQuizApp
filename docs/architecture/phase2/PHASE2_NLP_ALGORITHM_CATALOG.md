# PHASE 2 — CLASSICAL NLP ALGORITHM CATALOG (12 ALGORITHMS)

- **Zero-Pruning Guarantee:** Every algorithm operates strictly on analytical views or produces enrichment metadata. Original `rawText` is NEVER altered, filtered, or discarded.
- **Language Support Scope:** Explicitly scoped to deterministic rule/lexical processing for **Arabic (`ar`)**, **English (`en`)**, and **Mixed (`mixed`)** text. No unsupported neural NER or deep syntactic parsing is claimed.

| # | Algorithm | Implementation Class & File | Language Support | Verified Test Case |
|---|---|---|---|---|
| 1 | **Text Preprocessing & Language ID** | `TextPreprocessor` (`text_preprocessor.dart`) | AR (Tashkeel/Tatweel/Alef/Ta-Marbuta normalization for search only), EN (lowercase), Mixed script ratio detection | `phase2_classical_nlp_test.dart` — Test 1 |
| 2 | **Sentence & Paragraph Segmentation** | `SentenceSegmenter` (`sentence_segmenter.dart`) | AR (`؟`, `؛`), EN (`.`, `!`, `?`, abbreviations `Dr.`, decimals `3.14`), exact `[charStart, charEnd]` offsets | `phase2_classical_nlp_test.dart` — Test 2 |
| 3 | **Bilingual Tokenization** | `BilingualTokenizer` (`tokenizer.dart`) | AR + EN + technical tokens (`FSRS-5`, `1NF`, `UTF-8`); optional AR/EN stopword filter strictly for analytics | `phase2_classical_nlp_test.dart` — Test 3 |
| 4 | **Text Chunking** | `StructureAwareChunker` (`structure_aware_chunker.dart`) | Deterministic word-budget chunking preserving `rawText` and `parent_unit_indices` | `phase2_classical_nlp_test.dart` — Test 4–6 |
| 5 | **Hierarchical Section-Aware Chunking** | `StructureAwareChunker` (`structure_aware_chunker.dart`) | Respects section boundaries (`sectionLocalKey`), preserves headings & tables (splits oversized tables strictly on full row boundaries with header) | `phase2_classical_nlp_test.dart` — Test 4–6 |
| 6 | **Overlapping Chunks** | `StructureAwareChunker` (`structure_aware_chunker.dart`) | Deterministic sentence-boundary overlap for oversized units with exact `char_start`/`char_end` offsets and `is_oversized_split: true` | `phase2_classical_nlp_test.dart` — Test 4–6 |
| 7 | **TF-IDF Term Weighting** | `TfIdfAnalyzer` (`tfidf_and_ngrams.dart`) | Smooth IDF corpus vectorization for AR, EN, & Mixed chunks | `phase2_classical_nlp_test.dart` — Test 7–8 |
| 8 | **N-Gram Extraction** | `NGramAnalyzer` (`tfidf_and_ngrams.dart`) | Bigram & trigram frequency extraction for AR, EN, & Mixed text | `phase2_classical_nlp_test.dart` — Test 7–8 |
| 9 | **RAKE Keyphrase Extraction** | `RakeKeyphraseExtractor` (`rake_and_textrank.dart`) | Clause splitting + AR/EN stopword boundaries + `degree/freq` phrase ranking | `phase2_classical_nlp_test.dart` — Test 9–10 |
| 10 | **TextRank Sentence Centrality** | `TextRankAnalyzer` (`rake_and_textrank.dart`) | Lexical similarity graph + damped PageRank (`d = 0.85`); ranks all sentences without dropping any | `phase2_classical_nlp_test.dart` — Test 9–10 |
| 11 | **Cosine & Jaccard Similarity** | `CosineSimilarityAnalyzer`, `JaccardSimilarityAnalyzer` (`similarity_and_rules.dart`) | Sparse TF-IDF vector cosine + token-set Jaccard for duplicate & near-duplicate detection | `phase2_classical_nlp_test.dart` — Test 11–12 |
| 12 | **Regex Rule Extraction & Cross-Chunk Analysis** | `RegexRuleExtractor`, `ClassicalNlpProcessor` (`similarity_and_rules.dart`) | EN/AR definition rules (`is defined as`, `يُعرّف ... بأنه`, `Term: Def`), enumerations, acronyms, and cross-chunk relationship edges (`duplicate`, `near_duplicate`, `related_topic`) | `phase2_classical_nlp_test.dart` — Test 11–12 |
