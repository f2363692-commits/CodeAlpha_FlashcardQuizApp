import 'dart:math' as math;

import '../../nlp/domain/text_preprocessor.dart';

class BenchmarkSampleScore {
  const BenchmarkSampleScore({
    required this.sampleId,
    required this.language,
    required this.condition,
    required this.cer,
    required this.wer,
    required this.latencyMs,
  });

  final String sampleId;
  final String language; // 'ar' | 'en' | 'mixed'
  final String condition; // 'clean' | 'low_quality_skewed' | 'noisy' | 'long_chunked'
  final double cer;
  final double wer;
  final int latencyMs;
}

class EngineBenchmarkSummary {
  const EngineBenchmarkSummary({
    required this.engineId,
    required this.modality,
    required this.offlineCapable,
    required this.supportsArabic,
    required this.zeroCostVerified,
    required this.avgCer,
    required this.avgWer,
    required this.avgLatencyMs,
    required this.sampleScores,
  });

  final String engineId;
  final String modality; // 'ocr' | 'stt'
  final bool offlineCapable;
  final bool supportsArabic;
  final bool zeroCostVerified;
  final double avgCer;
  final double avgWer;
  final double avgLatencyMs;
  final List<BenchmarkSampleScore> sampleScores;
}

/// Deterministic CER / WER evaluation metrics for Arabic, English, and Mixed OCR/STT benchmarks.
class OcrSttBenchmarkMetrics {
  const OcrSttBenchmarkMetrics({
    TextPreprocessor? preprocessor,
  }) : _preprocessor = preprocessor ?? const TextPreprocessor();

  final TextPreprocessor _preprocessor;

  /// Character Error Rate = Levenshtein(refChars, hypChars) / refChars.length
  double computeCer(String reference, String hypothesis) {
    final ref = _preprocessor.normalizeForSearch(reference).replaceAll(' ', '');
    final hyp = _preprocessor.normalizeForSearch(hypothesis).replaceAll(' ', '');
    if (ref.isEmpty) return hyp.isEmpty ? 0.0 : 1.0;
    final dist = _levenshtein(ref.runes.toList(), hyp.runes.toList());
    return dist / ref.runes.length;
  }

  /// Word Error Rate = Levenshtein(refWords, hypWords) / refWords.length
  double computeWer(String reference, String hypothesis) {
    final ref = _preprocessor
        .normalizeForSearch(reference)
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();
    final hyp = _preprocessor
        .normalizeForSearch(hypothesis)
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();
    if (ref.isEmpty) return hyp.isEmpty ? 0.0 : 1.0;
    final dist = _levenshtein(ref, hyp);
    return dist / ref.length;
  }

  int _levenshtein<T>(List<T> a, List<T> b) {
    final m = a.length;
    final n = b.length;
    var prev = List<int>.generate(n + 1, (j) => j);
    var curr = List<int>.filled(n + 1, 0);

    for (var i = 1; i <= m; i++) {
      curr[0] = i;
      for (var j = 1; j <= n; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        curr[j] = math.min(
          math.min(prev[j] + 1, curr[j - 1] + 1),
          prev[j - 1] + cost,
        );
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev[n];
  }

  EngineBenchmarkSummary summarize({
    required String engineId,
    required String modality,
    required bool offlineCapable,
    required bool supportsArabic,
    required bool zeroCostVerified,
    required List<BenchmarkSampleScore> scores,
  }) {
    if (scores.isEmpty) {
      return EngineBenchmarkSummary(
        engineId: engineId,
        modality: modality,
        offlineCapable: offlineCapable,
        supportsArabic: supportsArabic,
        zeroCostVerified: zeroCostVerified,
        avgCer: 1.0,
        avgWer: 1.0,
        avgLatencyMs: 0.0,
        sampleScores: const <BenchmarkSampleScore>[],
      );
    }
    final avgCer =
        scores.fold<double>(0.0, (s, x) => s + x.cer) / scores.length;
    final avgWer =
        scores.fold<double>(0.0, (s, x) => s + x.wer) / scores.length;
    final avgLat =
        scores.fold<int>(0, (s, x) => s + x.latencyMs) / scores.length;
    return EngineBenchmarkSummary(
      engineId: engineId,
      modality: modality,
      offlineCapable: offlineCapable,
      supportsArabic: supportsArabic,
      zeroCostVerified: zeroCostVerified,
      avgCer: double.parse(avgCer.toStringAsFixed(4)),
      avgWer: double.parse(avgWer.toStringAsFixed(4)),
      avgLatencyMs: double.parse(avgLat.toStringAsFixed(1)),
      sampleScores: scores,
    );
  }
}
