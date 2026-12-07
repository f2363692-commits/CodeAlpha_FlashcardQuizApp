import 'dart:math' as math;

import 'sentence_segmenter.dart';
import 'text_preprocessor.dart';
import 'tokenizer.dart';

class RankedKeyphrase {
  const RankedKeyphrase({required this.phrase, required this.score});
  final String phrase;
  final double score;
}

/// Algorithm 9: RAKE (Rapid Automatic Keyword Extraction) for AR / EN / Mixed.
///
/// Splits text into candidate content phrases using punctuation and bilingual
/// stopwords, then scores each phrase by sum of `degree(w) / freq(w)`.
class RakeKeyphraseExtractor {
  const RakeKeyphraseExtractor({
    this.preprocessor = const TextPreprocessor(),
    this.tokenizer = const BilingualTokenizer(),
  });

  final TextPreprocessor preprocessor;
  final BilingualTokenizer tokenizer;

  List<RankedKeyphrase> extractKeyphrases(
    String text, {
    int maxWordsPerPhrase = 4,
    int limit = 15,
  }) {
    if (text.trim().isEmpty) return const [];

    // Split on sentence/clause punctuation first
    final clauses = text.split(RegExp(r'[.,;:!?؟؛،\n()\[\]{}"]+'));
    final candidatePhrases = <List<String>>[];

    for (final clause in clauses) {
      final norm = preprocessor.normalizeForSearch(clause);
      if (norm.isEmpty) continue;
      final words = norm.split(' ').where((w) => w.isNotEmpty).toList();
      var current = <String>[];
      for (final w in words) {
        final cleaned = w.replaceAll(RegExp(r'^-+|-+$'), '');
        if (cleaned.length < 2 || tokenizer.isStopword(cleaned)) {
          if (current.isNotEmpty) {
            candidatePhrases.add(List<String>.from(current));
            current = [];
          }
        } else {
          current.add(cleaned);
          if (current.length >= maxWordsPerPhrase) {
            candidatePhrases.add(List<String>.from(current));
            current = [];
          }
        }
      }
      if (current.isNotEmpty) {
        candidatePhrases.add(current);
      }
    }

    if (candidatePhrases.isEmpty) return const [];

    final wordFreq = <String, int>{};
    final wordDegree = <String, int>{};
    for (final phrase in candidatePhrases) {
      final deg = phrase.length - 1;
      for (final w in phrase) {
        wordFreq[w] = (wordFreq[w] ?? 0) + 1;
        wordDegree[w] = (wordDegree[w] ?? 0) + deg;
      }
    }

    final wordScore = <String, double>{};
    for (final entry in wordFreq.entries) {
      final freq = entry.value.toDouble();
      final totalDeg = (wordDegree[entry.key] ?? 0) + freq;
      wordScore[entry.key] = totalDeg / freq;
    }

    final phraseScores = <String, double>{};
    for (final phrase in candidatePhrases) {
      final key = phrase.join(' ');
      var score = 0.0;
      for (final w in phrase) {
        score += wordScore[w] ?? 0.0;
      }
      if (!phraseScores.containsKey(key) || score > phraseScores[key]!) {
        phraseScores[key] = score;
      }
    }

    final ranked = phraseScores.entries
        .map((e) => RankedKeyphrase(phrase: e.key, score: e.value))
        .toList()
      ..sort((a, b) {
        final cmp = b.score.compareTo(a.score);
        return cmp != 0 ? cmp : a.phrase.compareTo(b.phrase);
      });
    return ranked.take(limit).toList();
  }
}

class RankedSentence {
  const RankedSentence({
    required this.sentenceIndex,
    required this.text,
    required this.score,
    required this.charStart,
    required this.charEnd,
  });

  final int sentenceIndex;
  final String text;
  final double score;
  final int charStart;
  final int charEnd;
}

/// Algorithm 10: TextRank Graph-Based Sentence Centrality Analyzer.
///
/// Strictly analytical metadata — ranks salient sentences to highlight core
/// concepts for coverage & study insights without ever dropping low-ranked text.
class TextRankAnalyzer {
  const TextRankAnalyzer({
    this.segmenter = const SentenceSegmenter(),
    this.tokenizer = const BilingualTokenizer(),
  });

  final SentenceSegmenter segmenter;
  final BilingualTokenizer tokenizer;

  List<RankedSentence> rankSentences(
    String text, {
    double damping = 0.85,
    int maxIterations = 30,
    int? limit,
  }) {
    final sentences = segmenter.segmentSentences(text);
    if (sentences.isEmpty) return const [];
    if (sentences.length == 1) {
      final s = sentences.first;
      return [
        RankedSentence(
          sentenceIndex: s.index,
          text: s.text,
          score: 1.0,
          charStart: s.charStart,
          charEnd: s.charEnd,
        ),
      ];
    }

    final n = sentences.length;
    final tokenSets = sentences
        .map(
          (s) => tokenizer
              .tokenize(s.text, removeStopwords: true, minLength: 2)
              .toSet(),
        )
        .toList();

    final weights = List.generate(n, (_) => List<double>.filled(n, 0.0));
    final outSum = List<double>.filled(n, 0.0);

    for (var i = 0; i < n; i++) {
      for (var j = i + 1; j < n; j++) {
        final sim = _sentenceSimilarity(tokenSets[i], tokenSets[j]);
        if (sim > 0) {
          weights[i][j] = sim;
          weights[j][i] = sim;
          outSum[i] += sim;
          outSum[j] += sim;
        }
      }
    }

    var scores = List<double>.filled(n, 1.0 / n);
    for (var iter = 0; iter < maxIterations; iter++) {
      final next = List<double>.filled(n, (1.0 - damping) / n);
      var diff = 0.0;
      for (var i = 0; i < n; i++) {
        var sum = 0.0;
        for (var j = 0; j < n; j++) {
          if (i == j || outSum[j] == 0) continue;
          sum += (weights[j][i] / outSum[j]) * scores[j];
        }
        next[i] += damping * sum;
        diff += (next[i] - scores[i]).abs();
      }
      scores = next;
      if (diff < 1e-5) break;
    }

    final ranked = List<RankedSentence>.generate(
      n,
      (i) => RankedSentence(
        sentenceIndex: sentences[i].index,
        text: sentences[i].text,
        score: scores[i],
        charStart: sentences[i].charStart,
        charEnd: sentences[i].charEnd,
      ),
    )..sort((a, b) {
        final cmp = b.score.compareTo(a.score);
        return cmp != 0 ? cmp : a.sentenceIndex.compareTo(b.sentenceIndex);
      });

    return limit != null ? ranked.take(limit).toList() : ranked;
  }

  double _sentenceSimilarity(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0.0;
    final overlap = a.intersection(b).length;
    if (overlap == 0) return 0.0;
    final denom = math.log(a.length + 1) + math.log(b.length + 1);
    return denom == 0 ? 0.0 : overlap / denom;
  }
}
