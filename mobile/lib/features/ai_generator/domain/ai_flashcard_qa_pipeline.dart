import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../nlp/domain/similarity_and_rules.dart';
import '../../nlp/domain/text_preprocessor.dart';
import '../../nlp/domain/tokenizer.dart';
import 'ai_flashcard_models.dart';

class AiQaPipelineResult {
  const AiQaPipelineResult({
    required this.acceptedDrafts,
    required this.rejections,
    required this.totalCandidates,
  });

  final List<AiFlashcardDraft> acceptedDrafts;
  final List<AiQaRejection> rejections;
  final int totalCandidates;
}

/// Mandatory 4-Gate AI Quality Assurance Pipeline:
/// 1. Schema Validation (strict JSON + 9 card types + required fields)
/// 2. Grounding Verification (chunk existence + quote & answer grounded in chunk)
/// 3. Deduplication (against existing deck cards & within generated batch)
/// 4. Contradiction Detection (source polarity & cross-card answer conflict)
class AiFlashcardQaPipeline {
  AiFlashcardQaPipeline({
    Uuid? uuid,
    TextPreprocessor? preprocessor,
    BilingualTokenizer? tokenizer,
    CosineSimilarityAnalyzer? cosineAnalyzer,
    JaccardSimilarityAnalyzer? jaccardAnalyzer,
  })  : _uuid = uuid ?? const Uuid(),
        _preprocessor = preprocessor ?? const TextPreprocessor(),
        _tokenizer = tokenizer ?? const BilingualTokenizer(),
        _cosine = cosineAnalyzer ?? const CosineSimilarityAnalyzer(),
        _jaccard = jaccardAnalyzer ?? const JaccardSimilarityAnalyzer();

  final Uuid _uuid;
  final TextPreprocessor _preprocessor;
  final BilingualTokenizer _tokenizer;
  final CosineSimilarityAnalyzer _cosine;
  final JaccardSimilarityAnalyzer _jaccard;

  static const Set<String> _trueTokens = <String>{
    'true',
    'yes',
    'correct',
    'صح',
    'صحيح',
    'نعم',
  };

  static const Set<String> _falseTokens = <String>{
    'false',
    'no',
    'incorrect',
    'خطا',
    'خاطئ',
    'لا',
  };

  static const Set<String> _negationTokens = <String>{
    'not',
    'no',
    'never',
    'cannot',
    'cant',
    'doesnt',
    'dont',
    'isnt',
    'arent',
    'without',
    'none',
    'لا',
    'ليس',
    'ليست',
    'غير',
    'بدون',
    'عدم',
    'لن',
    'لم',
  };

  /// Parses raw AI model JSON output and filters every candidate through all 4 QA gates.
  AiQaPipelineResult evaluateRawJson({
    required String rawModelOutput,
    required Map<String, SourceChunkContext> chunksById,
    List<ExistingCardSignature> existingCards = const <ExistingCardSignature>[],
  }) {
    final cleaned = _stripCodeFences(rawModelOutput);
    dynamic decoded;
    try {
      decoded = jsonDecode(cleaned);
    } catch (e) {
      return AiQaPipelineResult(
        acceptedDrafts: const <AiFlashcardDraft>[],
        rejections: <AiQaRejection>[
          AiQaRejection(
            candidateIndex: -1,
            gate: AiQaGate.schema,
            reasonCode: 'SCHEMA_MALFORMED_JSON',
            detail: 'Model output is not valid JSON: $e',
          ),
        ],
        totalCandidates: 0,
      );
    }

    final List<dynamic> rawList;
    if (decoded is List) {
      rawList = decoded;
    } else if (decoded is Map<String, dynamic> && decoded['cards'] is List) {
      rawList = decoded['cards'] as List<dynamic>;
    } else {
      return const AiQaPipelineResult(
        acceptedDrafts: <AiFlashcardDraft>[],
        rejections: <AiQaRejection>[
          AiQaRejection(
            candidateIndex: -1,
            gate: AiQaGate.schema,
            reasonCode: 'SCHEMA_INVALID_ROOT',
            detail: 'Expected JSON array or object with "cards" array.',
          ),
        ],
        totalCandidates: 0,
      );
    }

    final accepted = <AiFlashcardDraft>[];
    final rejections = <AiQaRejection>[];

    for (var i = 0; i < rawList.length; i++) {
      final item = rawList[i];
      if (item is! Map<String, dynamic>) {
        rejections.add(
          AiQaRejection(
            candidateIndex: i,
            gate: AiQaGate.schema,
            reasonCode: 'SCHEMA_ITEM_NOT_OBJECT',
            detail: 'Card item at index $i is not a JSON object.',
          ),
        );
        continue;
      }

      // Gate 1: Schema Validation
      final schemaCheck = _validateSchema(i, item, chunksById);
      if (schemaCheck.rejection != null) {
        rejections.add(schemaCheck.rejection!);
        continue;
      }
      final draft = schemaCheck.draft!;
      final chunk = chunksById[draft.chunkId]!;

      // Gate 2: Grounding Verification
      final groundingRejection = _verifyGrounding(i, draft, chunk);
      if (groundingRejection != null) {
        rejections.add(groundingRejection);
        continue;
      }

      // Gate 4 (Part A): Source-vs-Answer Contradiction Check
      final sourceContra = _checkSourceContradiction(i, draft, chunk);
      if (sourceContra != null) {
        rejections.add(sourceContra);
        continue;
      }

      // Gate 4 (Part B): Cross-Card Contradiction Check (before dedupe so opposing
      // answers for the same question are classified accurately as contradictions!)
      final crossContra = _checkCrossCardContradiction(
        i,
        draft,
        existingCards,
        accepted,
      );
      if (crossContra != null) {
        rejections.add(crossContra);
        continue;
      }

      // Gate 3: Deduplication Check
      final dedupeRejection = _checkDuplicate(
        i,
        draft,
        existingCards,
        accepted,
      );
      if (dedupeRejection != null) {
        rejections.add(dedupeRejection);
        continue;
      }

      accepted.add(draft);
    }

    return AiQaPipelineResult(
      acceptedDrafts: accepted,
      rejections: rejections,
      totalCandidates: rawList.length,
    );
  }

  String _stripCodeFences(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('```')) {
      final firstNewline = trimmed.indexOf('\n');
      final lastFence = trimmed.lastIndexOf('```');
      if (firstNewline != -1 && lastFence > firstNewline) {
        return trimmed.substring(firstNewline + 1, lastFence).trim();
      }
    }
    return trimmed;
  }

  ({AiFlashcardDraft? draft, AiQaRejection? rejection}) _validateSchema(
    int index,
    Map<String, dynamic> item,
    Map<String, SourceChunkContext> chunksById,
  ) {
    final cardType = AiCardType.tryParse(item['card_type'] as String?);
    if (cardType == null) {
      return (
        draft: null,
        rejection: AiQaRejection(
          candidateIndex: index,
          gate: AiQaGate.schema,
          reasonCode: 'SCHEMA_INVALID_CARD_TYPE',
          detail: 'Unsupported card_type "${item['card_type']}".',
        ),
      );
    }

    final question = (item['question'] as String?)?.trim() ?? '';
    final answer = (item['answer'] as String?)?.trim() ?? '';
    final explanation = (item['explanation'] as String?)?.trim() ?? '';
    final chunkId = (item['source_chunk_id'] as String?)?.trim() ?? '';
    final sourceQuote = (item['source_quote'] as String?)?.trim() ?? '';
    final difficultyRaw =
        ((item['difficulty'] as String?)?.trim().toLowerCase()) ?? 'medium';
    final difficulty =
        const <String>{'easy', 'medium', 'hard'}.contains(difficultyRaw)
            ? difficultyRaw
            : 'medium';
    final languageRaw =
        ((item['language'] as String?)?.trim().toLowerCase()) ?? 'mixed';
    final language =
        const <String>{'ar', 'en', 'mixed'}.contains(languageRaw)
            ? languageRaw
            : 'mixed';

    if (question.isEmpty ||
        answer.isEmpty ||
        explanation.isEmpty ||
        chunkId.isEmpty ||
        sourceQuote.isEmpty) {
      return (
        draft: null,
        rejection: AiQaRejection(
          candidateIndex: index,
          gate: AiQaGate.schema,
          reasonCode: 'SCHEMA_MISSING_REQUIRED_FIELD',
          detail:
              'question, answer, explanation, source_chunk_id, and source_quote are all required.',
        ),
      );
    }

    final options = <String>[];
    if (item['options'] is List) {
      for (final opt in item['options'] as List<dynamic>) {
        if (opt is String && opt.trim().isNotEmpty) {
          options.add(opt.trim());
        }
      }
    }

    if (cardType == AiCardType.mcq) {
      final uniqueOpts = options.map((o) => o.toLowerCase()).toSet();
      final normAns = answer.toLowerCase();
      if (uniqueOpts.length < 2 || !uniqueOpts.contains(normAns)) {
        return (
          draft: null,
          rejection: AiQaRejection(
            candidateIndex: index,
            gate: AiQaGate.schema,
            reasonCode: 'SCHEMA_INVALID_MCQ_OPTIONS',
            detail:
                'MCQ requires >= 2 distinct options and answer must match one option.',
          ),
        );
      }
    }

    if (cardType == AiCardType.trueFalse) {
      final truth = _parseTruthPolarity(answer);
      if (truth == null) {
        return (
          draft: null,
          rejection: AiQaRejection(
            candidateIndex: index,
            gate: AiQaGate.schema,
            reasonCode: 'SCHEMA_INVALID_TRUE_FALSE',
            detail: 'true_false answer must be True/False or صح/خطأ.',
          ),
        );
      }
    }

    if (cardType == AiCardType.fillBlank) {
      final hasBlank = question.contains('___') ||
          question.contains('[...]') ||
          question.contains('____');
      if (!hasBlank) {
        return (
          draft: null,
          rejection: AiQaRejection(
            candidateIndex: index,
            gate: AiQaGate.schema,
            reasonCode: 'SCHEMA_MISSING_BLANK_MARKER',
            detail: 'fill_blank question must contain a blank marker (___).',
          ),
        );
      }
    }

    final chunk = chunksById[chunkId];
    if (chunk == null) {
      return (
        draft: null,
        rejection: AiQaRejection(
          candidateIndex: index,
          gate: AiQaGate.grounding,
          reasonCode: 'GROUNDING_UNKNOWN_CHUNK',
          detail: 'source_chunk_id "$chunkId" does not exist in source document.',
        ),
      );
    }

    return (
      draft: AiFlashcardDraft(
        draftId: _uuid.v4(),
        cardType: cardType,
        question: question,
        answer: answer,
        explanation: explanation,
        options: options,
        difficulty: difficulty,
        language: language,
        documentId: chunk.documentId,
        chunkId: chunk.chunkId,
        documentTitleSnapshot: chunk.documentTitle,
        documentSha256Snapshot: chunk.documentSha256,
        sourceLocatorJson: chunk.sourceLocatorJson,
        sourceQuote: sourceQuote,
      ),
      rejection: null,
    );
  }

  AiQaRejection? _verifyGrounding(
    int index,
    AiFlashcardDraft draft,
    SourceChunkContext chunk,
  ) {
    final normChunk = _preprocessor.normalizeForSearch(chunk.rawText);
    final normQuote = _preprocessor.normalizeForSearch(draft.sourceQuote);

    if (normQuote.isEmpty) {
      return AiQaRejection(
        candidateIndex: index,
        gate: AiQaGate.grounding,
        reasonCode: 'GROUNDING_EMPTY_QUOTE',
        detail: 'source_quote normalized to empty text.',
      );
    }

    final chunkTokens = _tokenizer
        .tokenize(chunk.rawText, removeStopwords: true)
        .toSet();
    final quoteTokens = _tokenizer
        .tokenize(draft.sourceQuote, removeStopwords: true)
        .toSet();

    final exactSubstring = normChunk.contains(normQuote);
    final quoteOverlap = quoteTokens.isEmpty
        ? 0.0
        : quoteTokens.intersection(chunkTokens).length / quoteTokens.length;

    if (!exactSubstring && quoteOverlap < 0.75) {
      return AiQaRejection(
        candidateIndex: index,
        gate: AiQaGate.grounding,
        reasonCode: 'GROUNDING_QUOTE_NOT_IN_SOURCE',
        detail:
            'source_quote is not grounded in chunk ${chunk.chunkId} (overlap=${quoteOverlap.toStringAsFixed(2)}).',
      );
    }

    // Verify answer concepts (or question concepts for true_false) are supported by chunk
    final checkText = draft.cardType == AiCardType.trueFalse
        ? draft.question
        : draft.answer;
    final targetTokens = _tokenizer
        .tokenize(checkText, removeStopwords: true)
        .where((t) => !_negationTokens.contains(t))
        .toSet();

    if (targetTokens.isNotEmpty) {
      final supported = targetTokens.intersection(chunkTokens).length;
      final ratio = supported / targetTokens.length;
      if (ratio < 0.45) {
        return AiQaRejection(
          candidateIndex: index,
          gate: AiQaGate.grounding,
          reasonCode: 'GROUNDING_UNSUPPORTED_HALLUCINATION',
          detail:
              'Answer/claim concepts are not supported by source chunk (supportRatio=${ratio.toStringAsFixed(2)}).',
        );
      }
    }

    return null;
  }

  AiQaRejection? _checkSourceContradiction(
    int index,
    AiFlashcardDraft draft,
    SourceChunkContext chunk,
  ) {
    final quoteNegated = _hasNegation(draft.sourceQuote);
    final questionNegated = _hasNegation(draft.question);

    if (draft.cardType == AiCardType.trueFalse) {
      final truth = _parseTruthPolarity(draft.answer);
      if (truth != null) {
        // If quote and question have opposite polarity (one negated, one affirmative),
        // then claiming "True" contradicts the source! Conversely, if both have the same
        // polarity, claiming "False" contradicts the source!
        final polarityMatches = quoteNegated == questionNegated;
        if (polarityMatches != truth) {
          return AiQaRejection(
            candidateIndex: index,
            gate: AiQaGate.contradiction,
            reasonCode: 'CONTRADICTION_WITH_SOURCE',
            detail:
                'true_false answer ("${draft.answer}") contradicts source_quote polarity.',
          );
        }
      }
    } else {
      // For non-boolean cards, check if answer directly flips the polarity of source_quote
      // when sharing high lexical overlap with the quote.
      final ansNegated = _hasNegation(draft.answer);
      if (quoteNegated != ansNegated) {
        final qTokens = _tokenizer
            .tokenize(draft.sourceQuote, removeStopwords: true)
            .where((t) => !_negationTokens.contains(t))
            .toSet();
        final aTokens = _tokenizer
            .tokenize(draft.answer, removeStopwords: true)
            .where((t) => !_negationTokens.contains(t))
            .toSet();
        final overlap = aTokens.isEmpty
            ? 0.0
            : aTokens.intersection(qTokens).length / aTokens.length;
        if (overlap >= 0.65) {
          return AiQaRejection(
            candidateIndex: index,
            gate: AiQaGate.contradiction,
            reasonCode: 'CONTRADICTION_WITH_SOURCE',
            detail:
                'Answer negates/flips the polarity of the grounded source_quote.',
          );
        }
      }
    }

    return null;
  }

  AiQaRejection? _checkCrossCardContradiction(
    int index,
    AiFlashcardDraft draft,
    List<ExistingCardSignature> existingCards,
    List<AiFlashcardDraft> acceptedSoFar,
  ) {
    final normQ = _preprocessor.normalizeForSearch(draft.question);
    final draftQTokens = _tokenizer.tokenize(draft.question, removeStopwords: true);
    final draftTruth = _parseTruthPolarity(draft.answer);
    final draftNeg = _hasNegation(draft.answer);

    final peers = <ExistingCardSignature>[
      ...existingCards,
      ...acceptedSoFar.map(
        (d) => ExistingCardSignature(question: d.question, answer: d.answer),
      ),
    ];

    for (final peer in peers) {
      final peerNormQ = _preprocessor.normalizeForSearch(peer.question);
      final peerQTokens = _tokenizer.tokenize(peer.question, removeStopwords: true);
      final qSim = normQ == peerNormQ
          ? 1.0
          : _cosine.similarity(
              _toFreqMap(draftQTokens),
              _toFreqMap(peerQTokens),
            );

      if (qSim < 0.78) continue;

      // Same question -> check if answers directly contradict each other
      final peerTruth = _parseTruthPolarity(peer.answer);
      if (draftTruth != null && peerTruth != null && draftTruth != peerTruth) {
        return AiQaRejection(
          candidateIndex: index,
          gate: AiQaGate.contradiction,
          reasonCode: 'CONTRADICTION_CROSS_CARD',
          detail:
              'Opposing boolean answers for the same question ("${draft.answer}" vs "${peer.answer}").',
        );
      }

      final peerNeg = _hasNegation(peer.answer);
      if (draftNeg != peerNeg) {
        return AiQaRejection(
          candidateIndex: index,
          gate: AiQaGate.contradiction,
          reasonCode: 'CONTRADICTION_CROSS_CARD',
          detail:
              'Opposing affirmative/negated answers for the same question.',
        );
      }
    }

    return null;
  }

  AiQaRejection? _checkDuplicate(
    int index,
    AiFlashcardDraft draft,
    List<ExistingCardSignature> existingCards,
    List<AiFlashcardDraft> acceptedSoFar,
  ) {
    final normQ = _preprocessor.normalizeForSearch(draft.question);
    final draftTokens = _tokenizer.tokenize(
      '${draft.question} ${draft.answer}',
      removeStopwords: true,
    );

    final peers = <ExistingCardSignature>[
      ...existingCards,
      ...acceptedSoFar.map(
        (d) => ExistingCardSignature(question: d.question, answer: d.answer),
      ),
    ];

    for (final peer in peers) {
      final peerNormQ = _preprocessor.normalizeForSearch(peer.question);
      if (normQ == peerNormQ) {
        return AiQaRejection(
          candidateIndex: index,
          gate: AiQaGate.deduplication,
          reasonCode: 'DUPLICATE_CARD_DETECTED',
          detail: 'Exact duplicate question already exists.',
        );
      }

      final peerTokens = _tokenizer.tokenize(
        '${peer.question} ${peer.answer}',
        removeStopwords: true,
      );
      final cos = _cosine.similarity(
        _toFreqMap(draftTokens),
        _toFreqMap(peerTokens),
      );
      final jac = _jaccard.similarity(
        '${draft.question} ${draft.answer}',
        '${peer.question} ${peer.answer}',
      );
      if (cos >= 0.85 || jac >= 0.78) {
        return AiQaRejection(
          candidateIndex: index,
          gate: AiQaGate.deduplication,
          reasonCode: 'DUPLICATE_CARD_DETECTED',
          detail:
              'Near-duplicate card detected (cosine=${cos.toStringAsFixed(2)}, jaccard=${jac.toStringAsFixed(2)}).',
        );
      }
    }

    return null;
  }

  bool? _parseTruthPolarity(String answer) {
    final norm = _preprocessor.normalizeForSearch(answer);
    if (_trueTokens.contains(norm)) return true;
    if (_falseTokens.contains(norm)) return false;
    return null;
  }

  bool _hasNegation(String text) {
    final tokens = _tokenizer.tokenize(text, removeStopwords: false);
    return tokens.any(_negationTokens.contains);
  }

  Map<String, double> _toFreqMap(List<String> tokens) {
    final map = <String, double>{};
    for (final t in tokens) {
      map[t] = (map[t] ?? 0.0) + 1.0;
    }
    return map;
  }
}
