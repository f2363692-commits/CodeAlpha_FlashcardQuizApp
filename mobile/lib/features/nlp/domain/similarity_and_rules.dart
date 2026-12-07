import 'dart:math' as math;

import '../../knowledge_base/domain/document_models.dart';
import 'rake_and_textrank.dart';
import 'sentence_segmenter.dart';
import 'structure_aware_chunker.dart';
import 'text_preprocessor.dart';
import 'tfidf_and_ngrams.dart';
import 'tokenizer.dart';

/// Algorithm 11A: Cosine Similarity Analyzer over TF-IDF sparse vectors.
class CosineSimilarityAnalyzer {
  const CosineSimilarityAnalyzer();

  double similarity(Map<String, double> a, Map<String, double> b) {
    if (a.isEmpty || b.isEmpty) return 0.0;
    var dot = 0.0;
    var normA = 0.0;
    var normB = 0.0;
    for (final v in a.values) {
      normA += v * v;
    }
    for (final v in b.values) {
      normB += v * v;
    }
    if (normA == 0 || normB == 0) return 0.0;
    final smaller = a.length <= b.length ? a : b;
    final larger = a.length <= b.length ? b : a;
    for (final entry in smaller.entries) {
      final other = larger[entry.key];
      if (other != null) dot += entry.value * other;
    }
    return dot / (math.sqrt(normA) * math.sqrt(normB));
  }
}

/// Algorithm 11B: Jaccard Similarity Analyzer for lexical/near-duplicate checks.
class JaccardSimilarityAnalyzer {
  const JaccardSimilarityAnalyzer({this.tokenizer = const BilingualTokenizer()});

  final BilingualTokenizer tokenizer;

  double similarity(String a, String b) {
    final setA = tokenizer.tokenize(a, removeStopwords: false, minLength: 1).toSet();
    final setB = tokenizer.tokenize(b, removeStopwords: false, minLength: 1).toSet();
    if (setA.isEmpty && setB.isEmpty) return 1.0;
    if (setA.isEmpty || setB.isEmpty) return 0.0;
    final inter = setA.intersection(setB).length;
    final union = setA.union(setB).length;
    return union == 0 ? 0.0 : inter / union;
  }
}

class RuleExtractedPattern {
  const RuleExtractedPattern({
    required this.patternType,
    required this.subject,
    required this.detail,
  });

  /// 'definition' | 'enumeration' | 'acronym_concept'
  final String patternType;
  final String subject;
  final String detail;
}

/// Algorithm 12: Bilingual Regex & Rule-Based Concept / Definition Extractor.
///
/// Clearly scoped to deterministic rule-based spotting (definitions, lists,
/// technical acronyms/concepts) — does not claim neural NER capabilities.
class RegexRuleExtractor {
  const RegexRuleExtractor();

  static final RegExp _enDef = RegExp(
    r'^([A-Za-z][A-Za-z0-9\-\s]{1,40}?)\s+(?:is defined as|refers to|means)\s+(.+)$',
    caseSensitive: false,
  );
  static final RegExp _arDef = RegExp(
    r'^(?:يُ?عرّ?ف|يعني|هو)\s+(.+?)\s+(?:بأنه|بانه|بأنها|بانها|على أنه)\s+(.+)$',
  );
  static final RegExp _colonDef = RegExp(
    r'^([^\n:]{2,45}):\s+(.{6,})$',
  );
  static final RegExp _acronym = RegExp(r'\b([A-Z]{2,}(?:-\d+)?)\b');
  static final RegExp _listItem = RegExp(r'^\s*(?:[-•*]|\d+[.)])\s+(.+)$');

  List<RuleExtractedPattern> extractPatterns(String text) {
    final results = <RuleExtractedPattern>[];
    final seenAcronyms = <String>{};

    for (final rawLine in text.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      final enMatch = _enDef.firstMatch(line);
      if (enMatch != null) {
        results.add(
          RuleExtractedPattern(
            patternType: 'definition',
            subject: enMatch.group(1)!.trim(),
            detail: enMatch.group(2)!.trim(),
          ),
        );
        continue;
      }

      final arMatch = _arDef.firstMatch(line);
      if (arMatch != null) {
        results.add(
          RuleExtractedPattern(
            patternType: 'definition',
            subject: arMatch.group(1)!.trim(),
            detail: arMatch.group(2)!.trim(),
          ),
        );
        continue;
      }

      final listMatch = _listItem.firstMatch(line);
      if (listMatch != null) {
        results.add(
          RuleExtractedPattern(
            patternType: 'enumeration',
            subject: 'list_item',
            detail: listMatch.group(1)!.trim(),
          ),
        );
        continue;
      }

      final colonMatch = _colonDef.firstMatch(line);
      if (colonMatch != null && !line.startsWith('http')) {
        results.add(
          RuleExtractedPattern(
            patternType: 'definition',
            subject: colonMatch.group(1)!.trim(),
            detail: colonMatch.group(2)!.trim(),
          ),
        );
      }
    }

    for (final m in _acronym.allMatches(text)) {
      final acr = m.group(1)!;
      if (seenAcronyms.add(acr)) {
        results.add(
          RuleExtractedPattern(
            patternType: 'acronym_concept',
            subject: acr,
            detail: acr,
          ),
        );
      }
    }

    return results;
  }
}

class ChunkRelationshipEdge {
  const ChunkRelationshipEdge({
    required this.fromChunkIndex,
    required this.toChunkIndex,
    required this.relationType,
    required this.cosineScore,
    required this.jaccardScore,
  });

  final int fromChunkIndex;
  final int toChunkIndex;

  /// 'duplicate' | 'near_duplicate' | 'related_topic'
  final String relationType;
  final double cosineScore;
  final double jaccardScore;
}

class DocumentNlpAnalysis {
  const DocumentNlpAnalysis({
    required this.detectedLanguage,
    required this.chunks,
    required this.topTfIdfTerms,
    required this.keyphrases,
    required this.bigrams,
    required this.salientSentences,
    required this.extractedPatterns,
    required this.chunkRelationships,
  });

  final DetectedLanguage detectedLanguage;
  final List<ExtractedChunkRecord> chunks;
  final List<ScoredTerm> topTfIdfTerms;
  final List<RankedKeyphrase> keyphrases;
  final List<NGramFrequency> bigrams;
  final List<RankedSentence> salientSentences;
  final List<RuleExtractedPattern> extractedPatterns;
  final List<ChunkRelationshipEdge> chunkRelationships;
}

/// Unified Classical NLP Processor uniting all 12 classical algorithms.
///
/// Strict Zero-Pruning Guarantee: original `rawText` and all source units are
/// preserved untouched; analytical outputs enrich metadata without discarding text.
class ClassicalNlpProcessor {
  const ClassicalNlpProcessor({
    this.preprocessor = const TextPreprocessor(),
    this.segmenter = const SentenceSegmenter(),
    this.tokenizer = const BilingualTokenizer(),
    this.chunker = const StructureAwareChunker(),
    this.tfidf = const TfIdfAnalyzer(),
    this.ngrams = const NGramAnalyzer(),
    this.rake = const RakeKeyphraseExtractor(),
    this.textRank = const TextRankAnalyzer(),
    this.cosine = const CosineSimilarityAnalyzer(),
    this.jaccard = const JaccardSimilarityAnalyzer(),
    this.rules = const RegexRuleExtractor(),
  });

  final TextPreprocessor preprocessor;
  final SentenceSegmenter segmenter;
  final BilingualTokenizer tokenizer;
  final StructureAwareChunker chunker;
  final TfIdfAnalyzer tfidf;
  final NGramAnalyzer ngrams;
  final RakeKeyphraseExtractor rake;
  final TextRankAnalyzer textRank;
  final CosineSimilarityAnalyzer cosine;
  final JaccardSimilarityAnalyzer jaccard;
  final RegexRuleExtractor rules;

  DocumentNlpAnalysis analyzeUnits(List<ExtractedChunkRecord> sourceUnits) {
    final chunked = chunker.chunkUnits(sourceUnits);
    final combinedRaw = sourceUnits.map((u) => u.rawText).join('\n\n');
    final lang = preprocessor.identifyLanguage(combinedRaw);

    final chunkTexts = chunked.map((c) => c.rawText).toList();
    final vectors = tfidf.computeCorpusVectors(chunkTexts);

    // Aggregate corpus-level TF-IDF max score per term
    final mergedTfIdf = <String, double>{};
    for (final v in vectors) {
      for (final e in v.entries) {
        if (!mergedTfIdf.containsKey(e.key) || e.value > mergedTfIdf[e.key]!) {
          mergedTfIdf[e.key] = e.value;
        }
      }
    }

    final relationships = <ChunkRelationshipEdge>[];
    for (var i = 0; i < chunked.length; i++) {
      for (var j = i + 1; j < chunked.length; j++) {
        final cos = cosine.similarity(vectors[i], vectors[j]);
        final jac = jaccard.similarity(chunked[i].rawText, chunked[j].rawText);
        if (jac >= 0.90 || cos >= 0.95) {
          relationships.add(
            ChunkRelationshipEdge(
              fromChunkIndex: chunked[i].chunkIndex,
              toChunkIndex: chunked[j].chunkIndex,
              relationType: 'duplicate',
              cosineScore: cos,
              jaccardScore: jac,
            ),
          );
        } else if (jac >= 0.60 || cos >= 0.70) {
          relationships.add(
            ChunkRelationshipEdge(
              fromChunkIndex: chunked[i].chunkIndex,
              toChunkIndex: chunked[j].chunkIndex,
              relationType: 'near_duplicate',
              cosineScore: cos,
              jaccardScore: jac,
            ),
          );
        } else if (cos >= 0.25) {
          relationships.add(
            ChunkRelationshipEdge(
              fromChunkIndex: chunked[i].chunkIndex,
              toChunkIndex: chunked[j].chunkIndex,
              relationType: 'related_topic',
              cosineScore: cos,
              jaccardScore: jac,
            ),
          );
        }
      }
    }

    return DocumentNlpAnalysis(
      detectedLanguage: lang,
      chunks: chunked,
      topTfIdfTerms: tfidf.topTerms(mergedTfIdf, limit: 15),
      keyphrases: rake.extractKeyphrases(combinedRaw, limit: 15),
      bigrams: ngrams.extractNGrams(combinedRaw, n: 2, limit: 15),
      salientSentences: textRank.rankSentences(combinedRaw, limit: 5),
      extractedPatterns: rules.extractPatterns(combinedRaw),
      chunkRelationships: relationships,
    );
  }
}
