import 'dart:math' as math;

import 'tokenizer.dart';

class ScoredTerm {
  const ScoredTerm({required this.term, required this.score});
  final String term;
  final double score;
}

/// Algorithm 7: TF-IDF Term Importance Analyzer.
///
/// Computes smooth IDF (`log((N + 1) / (df + 1)) + 1`) and TF-IDF vectors per
/// document/chunk strictly for analytical enrichment, topic discovery, and
/// cosine similarity — never for pruning source text.
class TfIdfAnalyzer {
  const TfIdfAnalyzer({this.tokenizer = const BilingualTokenizer()});

  final BilingualTokenizer tokenizer;

  List<Map<String, double>> computeCorpusVectors(List<String> documents) {
    if (documents.isEmpty) return const [];
    final tokenizedDocs = documents
        .map((d) => tokenizer.tokenize(d, removeStopwords: true, minLength: 2))
        .toList();

    final df = <String, int>{};
    for (final tokens in tokenizedDocs) {
      for (final uniqueTerm in tokens.toSet()) {
        df[uniqueTerm] = (df[uniqueTerm] ?? 0) + 1;
      }
    }

    final n = documents.length;
    final vectors = <Map<String, double>>[];
    for (final tokens in tokenizedDocs) {
      if (tokens.isEmpty) {
        vectors.add(const {});
        continue;
      }
      final tf = <String, int>{};
      for (final t in tokens) {
        tf[t] = (tf[t] ?? 0) + 1;
      }
      final vec = <String, double>{};
      final len = tokens.length.toDouble();
      for (final entry in tf.entries) {
        final termFreq = entry.value / len;
        final idf = math.log((n + 1) / ((df[entry.key] ?? 0) + 1)) + 1.0;
        vec[entry.key] = termFreq * idf;
      }
      vectors.add(vec);
    }
    return vectors;
  }

  List<ScoredTerm> topTerms(Map<String, double> vector, {int limit = 10}) {
    final entries = vector.entries.toList()
      ..sort((a, b) {
        final cmp = b.value.compareTo(a.value);
        return cmp != 0 ? cmp : a.key.compareTo(b.key);
      });
    return entries
        .take(limit)
        .map((e) => ScoredTerm(term: e.key, score: e.value))
        .toList();
  }
}

class NGramFrequency {
  const NGramFrequency({required this.ngram, required this.count});
  final String ngram;
  final int count;
}

/// Algorithm 8: N-gram Frequency & Collocation Analyzer (bigrams / trigrams).
class NGramAnalyzer {
  const NGramAnalyzer({this.tokenizer = const BilingualTokenizer()});

  final BilingualTokenizer tokenizer;

  List<NGramFrequency> extractNGrams(
    String text, {
    int n = 2,
    int minCount = 1,
    int limit = 20,
    bool removeStopwords = true,
  }) {
    if (n < 2) return const [];
    final tokens = tokenizer.tokenize(
      text,
      removeStopwords: removeStopwords,
      minLength: 2,
    );
    if (tokens.length < n) return const [];

    final counts = <String, int>{};
    for (var i = 0; i <= tokens.length - n; i++) {
      final gram = tokens.sublist(i, i + n).join(' ');
      counts[gram] = (counts[gram] ?? 0) + 1;
    }

    final list = counts.entries
        .where((e) => e.value >= minCount)
        .map((e) => NGramFrequency(ngram: e.key, count: e.value))
        .toList()
      ..sort((a, b) {
        final cmp = b.count.compareTo(a.count);
        return cmp != 0 ? cmp : a.ngram.compareTo(b.ngram);
      });
    return list.take(limit).toList();
  }
}
