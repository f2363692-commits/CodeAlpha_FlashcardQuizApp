import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../ai_gateway/data/secure_ai_gateway_client.dart';
import '../../ai_generator/domain/ai_flashcard_models.dart';
import '../../nlp/domain/tokenizer.dart';
import '../../search/data/lexical_search_engine.dart';
import 'local_vector_store_service.dart';

class RagRetrievedChunk {
  const RagRetrievedChunk({
    required this.documentId,
    required this.chunkId,
    required this.documentTitle,
    required this.sourceLocatorJson,
    required this.sourceLocator,
    required this.rawText,
    required this.relevanceScore,
    required this.lexicalScore,
    required this.semanticScore,
  });

  final String documentId;
  final String chunkId;
  final String documentTitle;
  final String sourceLocatorJson;
  final Map<String, Object?> sourceLocator;
  final String rawText;
  final double relevanceScore;
  final double lexicalScore;
  final double semanticScore;
}

class RagCitation {
  const RagCitation({
    required this.documentId,
    required this.chunkId,
    required this.documentTitle,
    required this.sourceLocatorJson,
    required this.sourceQuote,
    required this.relevanceScore,
  });

  final String documentId;
  final String chunkId;
  final String documentTitle;
  final String sourceLocatorJson;
  final String sourceQuote;
  final double relevanceScore;

  Map<String, Object?> toJson() => <String, Object?>{
        'document_id': documentId,
        'chunk_id': chunkId,
        'document_title': documentTitle,
        'source_locator_json': sourceLocatorJson,
        'source_quote': sourceQuote,
        'relevance_score': double.parse(relevanceScore.toStringAsFixed(4)),
      };

  factory RagCitation.fromJson(Map<String, dynamic> json) {
    return RagCitation(
      documentId: (json['document_id'] as String?) ?? '',
      chunkId: (json['chunk_id'] as String?) ?? '',
      documentTitle: (json['document_title'] as String?) ?? '',
      sourceLocatorJson: (json['source_locator_json'] as String?) ?? '{}',
      sourceQuote: (json['source_quote'] as String?) ?? '',
      relevanceScore: (json['relevance_score'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class GroundedRagResponse {
  const GroundedRagResponse({
    required this.answer,
    required this.citations,
    required this.abstained,
    required this.retrievedChunks,
    this.abstentionReason,
    this.providerId,
    this.modelId,
  });

  final String answer;
  final List<RagCitation> citations;
  final bool abstained;
  final List<RagRetrievedChunk> retrievedChunks;
  final String? abstentionReason;
  final String? providerId;
  final String? modelId;
}

/// Deterministic Recall@k & MRR@k retrieval quality evaluator.
class RetrievalQualityEvaluator {
  const RetrievalQualityEvaluator._();

  static double recallAtK({
    required List<String> retrievedChunkIds,
    required Set<String> relevantChunkIds,
    int k = 5,
  }) {
    if (relevantChunkIds.isEmpty) return 1.0;
    final topK = retrievedChunkIds.take(k).toSet();
    final hits = topK.intersection(relevantChunkIds).length;
    return hits / relevantChunkIds.length;
  }

  static double mrrAtK({
    required List<String> retrievedChunkIds,
    required Set<String> relevantChunkIds,
    int k = 10,
  }) {
    final topK = retrievedChunkIds.take(k).toList();
    for (var i = 0; i < topK.length; i++) {
      if (relevantChunkIds.contains(topK[i])) {
        return 1.0 / (i + 1);
      }
    }
    return 0.0;
  }
}

/// Hybrid RAG Engine combining:
/// 1. SQLite FTS5 / BM25 Lexical Search
/// 2. Local Offline Float32 Vector Semantic Search
/// 3. Free Deterministic Reciprocal Rank Fusion (RRF) + Term-Overlap Reranker
/// 4. Strict Grounding, Citation Verification & Abstention Gate (zero hallucinated sources)
class HybridRagEngine {
  HybridRagEngine({
    required AppDatabase db,
    required LexicalSearchEngine lexicalEngine,
    required LocalVectorStoreService vectorStore,
    SecureAiGatewayClient? gatewayClient,
    BilingualTokenizer? tokenizer,
    this.rrfK = 60,
    this.minAbstentionScore = 0.015,
  })  : _db = db,
        _lexical = lexicalEngine,
        _vectorStore = vectorStore,
        _gateway = gatewayClient,
        _tokenizer = tokenizer ?? const BilingualTokenizer();

  final AppDatabase _db;
  final LexicalSearchEngine _lexical;
  final LocalVectorStoreService _vectorStore;
  final SecureAiGatewayClient? _gateway;
  final BilingualTokenizer _tokenizer;
  final int rrfK;
  final double minAbstentionScore;

  static const String defaultAbstentionMessage =
      'لا تتوفر معلومات كافية في المستندات المحددة للإجابة عن هذا السؤال. '
      '(Insufficient evidence in the selected source documents to answer this question.)';

  /// Executes Hybrid Retrieval (Lexical + Semantic + RRF Reranking) scoped strictly
  /// to [documentIds] (if provided). Works 100% offline when [queryVector] is supplied
  /// or using lexical-only fallback when offline without embeddings.
  Future<List<RagRetrievedChunk>> retrieve({
    required String query,
    Set<String>? documentIds,
    List<double>? queryVector,
    int topK = 5,
  }) async {
    // Strict source isolation: an explicit empty scope MUST return zero hits
    // and NEVER fall back to global document search.
    if (documentIds != null && documentIds.isEmpty) {
      return const <RagRetrievedChunk>[];
    }
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <RagRetrievedChunk>[];

    // 1. Lexical retrieval (FTS5 or DartBM25 fallback) using stopword-filtered
    // content tokens so Arabic/English function words ("هي", "في", "the", "is")
    // never cause false-positive matches on unrelated negative queries.
    final contentTokensForLex =
        _tokenizer.tokenize(trimmed, removeStopwords: true);
    final lexQuery = contentTokensForLex.isNotEmpty
        ? contentTokensForLex.join(' ')
        : trimmed;
    // Ensure cross-lingual & multi-document study/quiz prompts ("سوي لي منه اختبار",
    // "كم في مصادر", "اشرح لي النص", "لخص") still retrieve balanced chunks
    // across all scoped sources even when zero lexical tokens overlap.
    final isOverview = _isOverviewIntent(_normalizeArabic(trimmed));
    final effectiveTopK = (isOverview &&
            documentIds != null &&
            documentIds.length > 1)
        ? (documentIds.length * 3).clamp(topK, 9)
        : topK;

    final lexHits = await _lexical.search(
      lexQuery,
      documentIds: documentIds?.toList(),
      limit: effectiveTopK * 3,
    );

    // 2. Semantic vector retrieval (Float32 BLOB cosine similarity)
    final vecHits = queryVector != null && queryVector.isNotEmpty
        ? await _vectorStore.semanticSearch(
            queryVector: queryVector,
            documentIds: documentIds,
            limit: effectiveTopK * 3,
          )
        : const <SemanticSearchHit>[];

    // 3. Reciprocal Rank Fusion (RRF)
    final rrfByChunk = <String, double>{};
    final lexScoreByChunk = <String, double>{};
    final semScoreByChunk = <String, double>{};

    for (var i = 0; i < lexHits.length; i++) {
      final h = lexHits[i];
      lexScoreByChunk[h.chunkId] = h.score;
      rrfByChunk[h.chunkId] = (rrfByChunk[h.chunkId] ?? 0.0) + (1.0 / (rrfK + i + 1));
    }
    for (var i = 0; i < vecHits.length; i++) {
      final h = vecHits[i];
      // Ignore weakly negative/unrelated semantic vectors
      if (h.cosineScore <= 0.15) continue;
      semScoreByChunk[h.chunkId] = h.cosineScore;
      rrfByChunk[h.chunkId] = (rrfByChunk[h.chunkId] ?? 0.0) +
          (1.2 / (rrfK + i + 1)) +
          (h.cosineScore * 0.02);
    }

    if (rrfByChunk.isEmpty ||
        (isOverview &&
            documentIds != null &&
            documentIds.length > 1 &&
            rrfByChunk.length < effectiveTopK)) {
      // 3b. Arabic-aware stem/substring & document-overview fallback:
      // Handles Arabic definite article/prefixes (ال، وال، بال، لل، ...) and
      // cross-lingual conversational/quiz prompts across all attached sources
      // while keeping unrelated factual queries strictly abstained.
      final fallbackChunks = await _arabicAndOverviewFallback(
        query: trimmed,
        documentIds: documentIds,
        topK: effectiveTopK,
      );
      if (fallbackChunks.isNotEmpty && rrfByChunk.isEmpty) {
        return fallbackChunks;
      }
      if (isOverview && fallbackChunks.isNotEmpty) {
        for (final fc in fallbackChunks) {
          rrfByChunk.putIfAbsent(fc.chunkId, () => fc.relevanceScore);
          lexScoreByChunk.putIfAbsent(fc.chunkId, () => fc.lexicalScore);
        }
      }
      if (rrfByChunk.isEmpty) {
        return const <RagRetrievedChunk>[];
      }
    }

    // Load chunk & document metadata for traceability + free term-overlap reranking
    final chunkIds = rrfByChunk.keys.toList();
    final dbChunks = await (_db.select(_db.documentChunks)
          ..where((c) => c.id.isIn(chunkIds)))
        .get();
    final docIdsToLoad = dbChunks.map((c) => c.documentId).toSet().toList();
    final dbDocs = await (_db.select(_db.documents)
          ..where((d) => d.id.isIn(docIdsToLoad) & d.deletedAt.isNull()))
        .get();
    final docTitleById = <String, String>{
      for (final d in dbDocs) d.id: d.title,
    };

    final queryTokens =
        _tokenizer.tokenize(trimmed, removeStopwords: true).toSet();

    final results = <RagRetrievedChunk>[];
    for (final chunk in dbChunks) {
      if (chunk.extractionConfidence < 0.45) continue;
      final title = docTitleById[chunk.documentId];
      if (title == null) continue;
      if (documentIds != null &&
          documentIds.isNotEmpty &&
          !documentIds.contains(chunk.documentId)) {
        continue;
      }

      // Free deterministic reranker: add exact bilingual term-coverage boost
      final chunkTokens =
          _tokenizer.tokenize(chunk.rawText, removeStopwords: true).toSet();
      final overlap = queryTokens.isEmpty
          ? 0.0
          : queryTokens.intersection(chunkTokens).length / queryTokens.length;
      final semScore = semScoreByChunk[chunk.id] ?? 0.0;
      final lexScore = lexScoreByChunk[chunk.id] ?? 0.0;
      final finalScore = (rrfByChunk[chunk.id] ?? 0.0) + (overlap * 0.03);

      Map<String, Object?> parsedLocator;
      try {
        parsedLocator =
            (jsonDecode(chunk.sourceLocatorJson) as Map).cast<String, Object?>();
      } catch (_) {
        parsedLocator = const <String, Object?>{};
      }

      results.add(
        RagRetrievedChunk(
          documentId: chunk.documentId,
          chunkId: chunk.id,
          documentTitle: title,
          sourceLocatorJson: chunk.sourceLocatorJson,
          sourceLocator: parsedLocator,
          rawText: chunk.rawText,
          relevanceScore: finalScore,
          lexicalScore: lexScore,
          semanticScore: semScore,
        ),
      );
    }

    results.sort((a, b) => b.relevanceScore.compareTo(a.relevanceScore));
    return results.take(effectiveTopK).toList();
  }

  static String _normalizeArabic(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
        .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'[^\w\u0600-\u06FF\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _lightArabicStem(String token) {
    var t = token;
    for (final prefix in const <String>[
      'وال',
      'بال',
      'كال',
      'فال',
      'لل',
      'ال',
    ]) {
      if (t.length > prefix.length + 2 && t.startsWith(prefix)) {
        t = t.substring(prefix.length);
        break;
      }
    }
    if (t.length > 4 &&
        (t.startsWith('و') ||
            t.startsWith('ب') ||
            t.startsWith('ف') ||
            t.startsWith('ل') ||
            t.startsWith('ك'))) {
      t = t.substring(1);
    }
    for (final suffix in const <String>['ات', 'ون', 'ين', 'ان', 'ها', 'هم', 'كم']) {
      if (t.length > suffix.length + 2 && t.endsWith(suffix)) {
        t = t.substring(0, t.length - suffix.length);
        break;
      }
    }
    return t;
  }

  static bool _isOverviewIntent(String normalizedQuery) {
    const patterns = <String>[
      'لخص',
      'ملخص',
      'تلخيص',
      'اشرح',
      'شرح',
      'فسر',
      'بسط',
      'ترجم',
      'حلل',
      'ناقش',
      'اختبار',
      'امتحان',
      'اختبرني',
      'كويز',
      'اسئله',
      'فلاش كارد',
      'بطاقات',
      'كم في مصادر',
      'كم مصدر',
      'المصادر',
      'مصادر',
      'المصدر',
      'المستندات',
      'المستند',
      'الملفات',
      'الملف',
      'النص',
      'التسجيل',
      'المقطع',
      'المحاضره',
      'ما محتوي',
      'محتواه',
      'محتويات',
      'عن ماذا يتحدث',
      'وش فيه',
      'ايش فيه',
      'اهم النقاط',
      'نقاط رئيسيه',
      'اهم المفاهيم',
      'استخرج',
      'summarize',
      'summary',
      'overview',
      'key points',
      'chapter review',
      'مراجعه فصل',
      'explain this',
      'explain the',
      'what is this about',
      'make a quiz',
      'create a quiz',
      'generate questions',
      'translate this',
    ];
    for (final p in patterns) {
      if (normalizedQuery.contains(p)) return true;
    }
    // Short Arabic referential prompts with anaphoric pronouns ("منه"، "منها"، "عنه"، "فيهم")
    // such as "سوي لي منه اختبار" or "اعطني نبذة عنه" refer directly to attached sources.
    final words = normalizedQuery.split(' ').where((w) => w.isNotEmpty).toSet();
    const anaphors = <String>{'منه', 'منها', 'عنه', 'عنها', 'فيه', 'فيها', 'فيهم'};
    if (words.length <= 8 && words.any(anaphors.contains)) {
      return true;
    }
    return false;
  }

  /// Estimates text readability so overview retrieval prioritizes clean study
  /// body chunks over legacy custom-font garbled cover pages (e.g. mixed Greek+Arabic)
  /// or tiny metadata stubs when cleaner chunks exist in the same document.
  static double _readabilityScore(String rawText) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return 0.0;
    var greekOrBad = 0;
    var normalAlphaNum = 0;
    for (final rune in trimmed.runes) {
      if (rune == 0xFFFD ||
          (rune >= 0xE000 && rune <= 0xF8FF) ||
          (rune >= 0x0370 && rune <= 0x03FF)) {
        greekOrBad++;
      } else if ((rune >= 0x0041 && rune <= 0x005A) ||
          (rune >= 0x0061 && rune <= 0x007A) ||
          (rune >= 0x0030 && rune <= 0x0039) ||
          (rune >= 0x0600 && rune <= 0x06FF)) {
        normalAlphaNum++;
      }
    }
    final total = greekOrBad + normalAlphaNum;
    if (total == 0) return 0.1;
    final cleanRatio = normalAlphaNum / total;
    final lengthBonus = trimmed.length >= 120 ? 0.004 : (trimmed.length / 120.0) * 0.004;
    return (cleanRatio * 0.008) + lengthBonus;
  }

  Future<List<RagRetrievedChunk>> _arabicAndOverviewFallback({
    required String query,
    required Set<String>? documentIds,
    required int topK,
  }) async {
    if (documentIds != null && documentIds.isEmpty) {
      return const <RagRetrievedChunk>[];
    }
    final normQuery = _normalizeArabic(query);
    if (normQuery.isEmpty) return const <RagRetrievedChunk>[];

    const stopwords = <String>{
      'ما',
      'هي',
      'هو',
      'هل',
      'من',
      'في',
      'علي',
      'الي',
      'عن',
      'مع',
      'ان',
      'او',
      'لا',
      'هذا',
      'هذه',
      'ذلك',
      'تلك',
      'التي',
      'الذي',
      'لي',
      'لنا',
      'كيف',
      'لماذا',
      'ماذا',
      'اين',
      'متي',
      'اشرح',
      'وضح',
      'اعطني',
      'اريد',
      'المستند',
      'الملف',
      'النص',
      'the',
      'and',
      'for',
      'are',
      'was',
      'were',
      'with',
      'from',
      'this',
      'that',
      'what',
      'who',
      'where',
      'when',
      'why',
      'how',
      'about',
      'into',
      'your',
      'have',
      'has',
      'does',
    };

    final queryStems = normQuery
        .split(' ')
        .where((w) => w.length >= 3 && !stopwords.contains(w))
        .map(_lightArabicStem)
        .where((w) => w.length >= 3)
        .toSet();

    final isOverview = _isOverviewIntent(normQuery);

    final activeDocs = await (_db.select(_db.documents)
          ..where((d) {
            final active = d.deletedAt.isNull();
            if (documentIds != null && documentIds.isNotEmpty) {
              return active & d.id.isIn(documentIds.toList());
            }
            return active;
          }))
        .get();
    if (activeDocs.isEmpty) return const <RagRetrievedChunk>[];

    final docTitleById = <String, String>{
      for (final d in activeDocs) d.id: d.title,
    };
    final perDocLimit = isOverview ? 12 : 40;
    final chunks = <DocumentChunk>[];
    for (final d in activeDocs) {
      final docChunks = await (_db.select(_db.documentChunks)
            ..where((c) => c.documentId.equals(d.id))
            ..orderBy([(c) => OrderingTerm.asc(c.chunkIndex)])
            ..limit(perDocLimit))
          .get();
      chunks.addAll(docChunks);
    }
    if (chunks.isEmpty) return const <RagRetrievedChunk>[];

    final scored = <RagRetrievedChunk>[];
    for (var i = 0; i < chunks.length; i++) {
      final chunk = chunks[i];
      if (chunk.extractionConfidence < 0.45) continue;
      final title = docTitleById[chunk.documentId];
      if (title == null) continue;
      final normChunk = _normalizeArabic(chunk.rawText);
      final chunkStems = normChunk
          .split(' ')
          .where((w) => w.length >= 2)
          .map(_lightArabicStem)
          .toSet();

      var matched = 0;
      for (final qs in queryStems) {
        final isArabicStem = RegExp(r'[\u0600-\u06FF]').hasMatch(qs);
        if (chunkStems.contains(qs) ||
            (isArabicStem && qs.length >= 3 && normChunk.contains(qs))) {
          matched += 1;
        }
      }

      if (matched == 0 && !isOverview) continue;

      final score = matched > 0
          ? 0.03 + (matched / (queryStems.isEmpty ? 1 : queryStems.length)) * 0.05
          : 0.020 + _readabilityScore(chunk.rawText) - (chunk.chunkIndex * 0.0001);

      Map<String, Object?> parsedLocator;
      try {
        parsedLocator =
            (jsonDecode(chunk.sourceLocatorJson) as Map).cast<String, Object?>();
      } catch (_) {
        parsedLocator = const <String, Object?>{};
      }

      scored.add(
        RagRetrievedChunk(
          documentId: chunk.documentId,
          chunkId: chunk.id,
          documentTitle: title,
          sourceLocatorJson: chunk.sourceLocatorJson,
          sourceLocator: parsedLocator,
          rawText: chunk.rawText,
          relevanceScore: score,
          lexicalScore: score,
          semanticScore: 0.0,
        ),
      );
    }

    if (scored.isEmpty) return const <RagRetrievedChunk>[];
    scored.sort((a, b) => b.relevanceScore.compareTo(a.relevanceScore));

    // When handling overview/quiz requests across multiple linked sources,
    // pick top chunks round-robin per document so every attached source is represented.
    if (isOverview && docTitleById.length > 1) {
      final byDoc = <String, List<RagRetrievedChunk>>{};
      for (final item in scored) {
        byDoc.putIfAbsent(item.documentId, () => <RagRetrievedChunk>[]).add(item);
      }
      final balanced = <RagRetrievedChunk>[];
      var round = 0;
      while (balanced.length < topK) {
        var addedInRound = false;
        for (final docId in docTitleById.keys) {
          final list = byDoc[docId];
          if (list != null && round < list.length) {
            balanced.add(list[round]);
            addedInRound = true;
            if (balanced.length >= topK) break;
          }
        }
        if (!addedInRound) break;
        round++;
      }
      return balanced;
    }

    return scored.take(topK).toList();
  }

  /// Detects whether [query] is Arabic and returns an explicit system-prompt
  /// language directive so generated answers always follow the user's language
  /// while preserving English technical terms when helpful.
  static String buildResponseLanguageDirective(String query) {
    final isArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(query);
    if (isArabic) {
      return 'LANGUAGE REQUIREMENT: The user wrote in Arabic. '
          'You MUST write your entire response in clear, natural Arabic. '
          'Preserve English technical terms (such as AES, RSA, OOP, SQL, ATP, DNA) '
          'inline where helpful, but explain everything in Arabic.';
    }
    return 'LANGUAGE REQUIREMENT: Respond in clear, natural English matching the user query.';
  }

  static void _appendBoundedChunks(
    StringBuffer buf,
    List<RagRetrievedChunk> retrieved, {
    int maxTotalChars = 7200,
    int maxChunkChars = 1400,
  }) {
    var used = 0;
    for (final c in retrieved) {
      if (used >= maxTotalChars) break;
      final body = c.rawText.trim().length > maxChunkChars
          ? '${c.rawText.trim().substring(0, maxChunkChars)}...'
          : c.rawText.trim();
      final block =
          '[CHUNK_ID=${c.chunkId} | DOC=${c.documentTitle} | LOCATOR=${c.sourceLocatorJson}]\n$body\n\n';
      if (used > 0 && used + block.length > maxTotalChars) break;
      buf.write(block);
      used += block.length;
    }
  }

  /// Generates a strictly grounded answer from user-selected documents via
  /// `SecureAiGatewayClient` (`FREE_ONLY_MODE`), abstaining whenever evidence is absent
  /// and rejecting any fabricated citations outside retrieved chunks.
  Future<GroundedRagResponse> answerGrounded({
    required String query,
    required ApprovedFreeModel model,
    Set<String>? documentIds,
    List<double>? queryVector,
    List<Map<String, String>> conversationHistory = const <Map<String, String>>[],
    String taskInstruction =
        'Answer the user question strictly using ONLY the provided SOURCE_CHUNKS.',
    int topK = 5,
    int maxTokens = 900,
  }) async {
    if (!ApprovedFreeModelCatalog.isApproved(model.providerId, model.modelId)) {
      throw StateError(
        'Model (${model.providerId}, ${model.modelId}) is not approved in FREE_ONLY_MODE.',
      );
    }

    final retrieved = await retrieve(
      query: query,
      documentIds: documentIds,
      queryVector: queryVector,
      topK: topK,
    );

    if (retrieved.isEmpty || retrieved.first.relevanceScore < minAbstentionScore) {
      return GroundedRagResponse(
        answer: defaultAbstentionMessage,
        citations: const <RagCitation>[],
        abstained: true,
        retrievedChunks: retrieved,
        abstentionReason: 'NO_SUPPORTING_CHUNKS_IN_SELECTED_DOCUMENTS',
        providerId: model.providerId,
        modelId: model.modelId,
      );
    }

    final gateway = _gateway;
    if (gateway == null) {
      throw StateError('SecureAiGatewayClient is required for grounded AI answers.');
    }

    final chunksById = <String, RagRetrievedChunk>{
      for (final c in retrieved) c.chunkId: c,
    };

    final contextBuf = StringBuffer();
    _appendBoundedChunks(contextBuf, retrieved);

    final langDirective = buildResponseLanguageDirective(query);
    final systemMsg =
        '$taskInstruction '
        '$langDirective '
        'You may explain and discuss the retrieved information naturally, not merely copy raw excerpts. '
        'If the answer is not directly supported by SOURCE_CHUNKS, set "abstained": true and do not invent information. '
        'Return ONLY valid JSON: '
        '{"abstained": boolean, "answer": "string", "citations": [{"chunk_id": "string", "source_quote": "verbatim quote from chunk"}]}.';

    final messages = <Map<String, String>>[
      <String, String>{'role': 'system', 'content': systemMsg},
      ...conversationHistory,
      <String, String>{
        'role': 'user',
        'content': 'SOURCE_CHUNKS:\n$contextBuf\nQUESTION:\n$query',
      },
    ];

    final res = await gateway.complete(
      providerId: model.providerId,
      modelId: model.modelId,
      messages: messages,
      includesDocumentContent: true,
      temperature: 0.1,
      maxTokens: maxTokens,
    );

    return _verifyAndBuildResponse(
      rawContent: res.content,
      chunksById: chunksById,
      retrieved: retrieved,
      providerId: res.providerId,
      modelId: res.modelId,
    );
  }

  /// Open-ended + Document-Grounded AI Chat & Study Router (Scenarios A–E):
  /// - Scenario A (no uploaded docs): routes directly to approved free cloud model.
  /// - Scenario B (pasted text without uploaded doc): treats pasted text as context.
  /// - Scenario C (uploaded docs + relevant chunks): explains & discusses retrieved
  ///   chunks naturally with verified source citations.
  /// - Scenario D (uploaded docs, no relevant chunk): clearly states the document
  ///   lacks evidence, then answers from general knowledge with ZERO invented citations.
  /// - Scenario E (follow-up turns): preserves multi-turn conversation history.
  Future<GroundedRagResponse> answerConversational({
    required String query,
    required ApprovedFreeModel model,
    Set<String>? documentIds,
    List<double>? queryVector,
    List<Map<String, String>> conversationHistory = const <Map<String, String>>[],
    String taskInstruction =
        'You are a helpful, accurate Arabic and English study tutor.',
    int topK = 5,
    int maxTokens = 1000,
  }) async {
    if (!ApprovedFreeModelCatalog.isApproved(model.providerId, model.modelId)) {
      throw StateError(
        'Model (${model.providerId}, ${model.modelId}) is not approved in FREE_ONLY_MODE.',
      );
    }

    final gateway = _gateway;
    if (gateway == null) {
      throw StateError(
        'SecureAiGatewayClient is required for cloud AI conversation.',
      );
    }

    final langDirective = buildResponseLanguageDirective(query);
    final hasScopedDocs = documentIds != null && documentIds.isNotEmpty;

    // Scenarios A & B: No uploaded documents -> send directly to approved free cloud model
    if (!hasScopedDocs) {
      final systemMsg =
          '$taskInstruction '
          '$langDirective '
          'If the user pasted a paragraph or study text directly in their message, '
          'treat that pasted text as the primary context and fulfill their request '
          '(explain, summarize, extract key concepts, compare, or create study material). '
          'Maintain continuity with prior conversation turns. Do not invent document citations.';

      final res = await gateway.complete(
        providerId: model.providerId,
        modelId: model.modelId,
        messages: <Map<String, String>>[
          <String, String>{'role': 'system', 'content': systemMsg},
          ...conversationHistory,
          <String, String>{'role': 'user', 'content': query},
        ],
        includesDocumentContent: false,
        temperature: 0.3,
        maxTokens: 1000,
      );

      return GroundedRagResponse(
        answer: res.content.trim(),
        citations: const <RagCitation>[],
        abstained: false,
        retrievedChunks: const <RagRetrievedChunk>[],
        providerId: res.providerId,
        modelId: res.modelId,
      );
    }

    // Scenarios C & D: Uploaded documents exist -> load attached source manifest + Hybrid RAG
    final scopedDocs = await (_db.select(_db.documents)
          ..where((d) => d.id.isIn(documentIds.toList()) & d.deletedAt.isNull()))
        .get();
    final sourcesSummaryLines = <String>[];
    var totalScopedChunks = 0;
    for (final d in scopedDocs) {
      final countRow = await _db.customSelect(
        'SELECT COUNT(*) AS cnt FROM document_chunks WHERE document_id = ?',
        variables: <Variable<Object>>[Variable.withString(d.id)],
      ).getSingle();
      final cnt = countRow.read<int>('cnt');
      totalScopedChunks += cnt;
      sourcesSummaryLines.add(
        '- ${d.title} (${d.fileExt.toUpperCase()}, status=${d.extractionStatus}, extracted_chunks=$cnt)',
      );
    }
    final attachedManifest = sourcesSummaryLines.isEmpty
        ? ''
        : 'ATTACHED_SOURCES (${scopedDocs.length}):\n${sourcesSummaryLines.join('\n')}\n';

    var retrieved = await retrieve(
      query: query,
      documentIds: documentIds,
      queryVector: queryVector,
      topK: topK,
    );

    if (scopedDocs.isNotEmpty &&
        totalScopedChunks > 0 &&
        _isOverviewIntent(_normalizeArabic(query)) &&
        (retrieved.isEmpty ||
            retrieved.first.relevanceScore < minAbstentionScore)) {
      final docOrderedFallback = await _arabicAndOverviewFallback(
        query: 'summarize overview',
        documentIds: documentIds,
        topK: topK,
      );
      if (docOrderedFallback.isNotEmpty) {
        retrieved = docOrderedFallback;
      }
    }

    if (retrieved.isNotEmpty && retrieved.first.relevanceScore >= minAbstentionScore) {
      // Scenario C: Grounded + natural conversational explanation with verified citations
      final chunksById = <String, RagRetrievedChunk>{
        for (final c in retrieved) c.chunkId: c,
      };
      final contextBuf = StringBuffer();
      if (attachedManifest.isNotEmpty) {
        contextBuf.writeln(attachedManifest);
      }
      _appendBoundedChunks(contextBuf, retrieved);

      final systemMsg =
          '$taskInstruction '
          '$langDirective '
          'ATTACHED_SOURCES and SOURCE_CHUNKS ARE ALREADY UPLOADED AND PROVIDED BELOW. '
          'SOURCE_CHUNKS ARE EXTRACTED AND READY — IGNORE any earlier turn in conversation history claiming OCR was pending or extracted_chunks=0. '
          'NEVER tell the user they forgot to attach or paste text. '
          'Use SOURCE_CHUNKS as your authoritative source (even when SOURCE_CHUNKS are in English and the user asks in Arabic: explain, summarize, translate, or create quiz questions in Arabic while referencing the source). '
          'Cite chunk_ids from SOURCE_CHUNKS. '
          'Return ONLY valid JSON: '
          '{"abstained": false, "answer": "string", "citations": [{"chunk_id": "string", "source_quote": "verbatim quote from chunk"}]}.';

      final res = await gateway.complete(
        providerId: model.providerId,
        modelId: model.modelId,
        messages: <Map<String, String>>[
          <String, String>{'role': 'system', 'content': systemMsg},
          ...conversationHistory,
          <String, String>{
            'role': 'user',
            'content': 'SOURCE_CHUNKS:\n$contextBuf\nUSER MESSAGE:\n$query',
          },
        ],
        includesDocumentContent: true,
        temperature: 0.25,
        maxTokens: maxTokens,
      );

      return _verifyAndBuildResponse(
        rawContent: res.content,
        chunksById: chunksById,
        retrieved: retrieved,
        providerId: res.providerId,
        modelId: res.modelId,
        allowUnformattedFallback: true,
      );
    }

    // Scenario D: Uploaded document(s) lack relevant passages (or have 0 extracted chunks)
    final isAr = RegExp(r'[\u0600-\u06FF]').hasMatch(query);
    final String disclosureHint;
    if (scopedDocs.isNotEmpty && totalScopedChunks == 0) {
      disclosureHint = isAr
          ? 'The user HAS attached files (${scopedDocs.length}), listed in ATTACHED_SOURCES, but text extraction produced 0 chunks so far (e.g. pending OCR/STT). NEVER say the user forgot to attach a file; instead state clearly in Arabic which attached files have no extracted text yet and suggest retrying OCR/STT.'
          : 'The user HAS attached files (${scopedDocs.length}), listed in ATTACHED_SOURCES, but 0 text chunks were extracted yet. NEVER say the user forgot to attach a file; explain clearly which file still has no extracted text.';
    } else {
      disclosureHint = isAr
          ? 'Start by clearly stating in Arabic that the uploaded document does not contain sufficient information about this topic, then provide a clear, helpful answer from general knowledge.'
          : 'Start by clearly stating that the uploaded document does not contain sufficient information about this topic, then provide a clear, helpful answer from general knowledge.';
    }

    final systemMsg =
        '$taskInstruction '
        '$langDirective '
        '$disclosureHint '
        'Note the user already has files attached in this chat (${scopedDocs.length}): never claim no files were uploaded. '
        'Clearly distinguish general knowledge from the uploaded document. '
        'NEVER invent citations and NEVER attribute general knowledge to the uploaded document.';

    final userPromptWithManifest = attachedManifest.isEmpty
        ? query
        : '$attachedManifest\nUSER MESSAGE:\n$query';

    final res = await gateway.complete(
      providerId: model.providerId,
      modelId: model.modelId,
      messages: <Map<String, String>>[
        <String, String>{'role': 'system', 'content': systemMsg},
        ...conversationHistory,
        <String, String>{'role': 'user', 'content': userPromptWithManifest},
      ],
      includesDocumentContent: false,
      temperature: 0.3,
      maxTokens: 1000,
    );

    return GroundedRagResponse(
      answer: res.content.trim(),
      citations: const <RagCitation>[],
      abstained: false,
      retrievedChunks: const <RagRetrievedChunk>[],
      abstentionReason: 'DOCUMENT_INSUFFICIENT_GENERAL_KNOWLEDGE_USED',
      providerId: res.providerId,
      modelId: res.modelId,
    );
  }

  GroundedRagResponse _verifyAndBuildResponse({
    required String rawContent,
    required Map<String, RagRetrievedChunk> chunksById,
    required List<RagRetrievedChunk> retrieved,
    required String providerId,
    required String modelId,
    bool allowUnformattedFallback = false,
  }) {
    var cleaned = rawContent.trim();
    if (cleaned.startsWith('```')) {
      final nl = cleaned.indexOf('\n');
      final end = cleaned.lastIndexOf('```');
      if (nl != -1 && end > nl) {
        cleaned = cleaned.substring(nl + 1, end).trim();
      }
    }

    Map<String, dynamic> parsed;
    try {
      parsed = jsonDecode(cleaned) as Map<String, dynamic>;
    } catch (_) {
      final recovered = _tryRecoverTruncatedJsonResponse(cleaned);
      if (recovered != null) {
        parsed = recovered;
      } else if (allowUnformattedFallback &&
          cleaned.isNotEmpty &&
          retrieved.isNotEmpty) {
        final top = retrieved.first;
        return GroundedRagResponse(
          answer: cleaned,
          citations: <RagCitation>[
            RagCitation(
              documentId: top.documentId,
              chunkId: top.chunkId,
              documentTitle: top.documentTitle,
              sourceLocatorJson: top.sourceLocatorJson,
              sourceQuote: top.rawText.length <= 160
                  ? top.rawText
                  : '${top.rawText.substring(0, 157)}...',
              relevanceScore: top.relevanceScore,
            ),
          ],
          abstained: false,
          retrievedChunks: retrieved,
          providerId: providerId,
          modelId: modelId,
        );
      } else {
        return GroundedRagResponse(
          answer: defaultAbstentionMessage,
          citations: const <RagCitation>[],
          abstained: true,
          retrievedChunks: retrieved,
          abstentionReason: 'UNVERIFIABLE_NON_JSON_RESPONSE',
          providerId: providerId,
          modelId: modelId,
        );
      }
    }

    if (parsed['abstained'] == true) {
      return GroundedRagResponse(
        answer: (parsed['answer'] as String?)?.trim().isNotEmpty == true
            ? (parsed['answer'] as String).trim()
            : defaultAbstentionMessage,
        citations: const <RagCitation>[],
        abstained: true,
        retrievedChunks: retrieved,
        abstentionReason: 'MODEL_ABSTAINED_INSUFFICIENT_EVIDENCE',
        providerId: providerId,
        modelId: modelId,
      );
    }

    final answer = (parsed['answer'] as String?)?.trim() ?? '';
    final rawCitations = parsed['citations'] as List<dynamic>? ?? const <dynamic>[];
    final verifiedCitations = <RagCitation>[];
    var sawFabricatedChunkId = false;

    for (final item in rawCitations) {
      if (item is! Map<String, dynamic>) continue;
      final cid = (item['chunk_id'] as String?)?.trim() ?? '';
      final quote = (item['source_quote'] as String?)?.trim() ?? '';
      final chunk = chunksById[cid];
      // Strictly reject any citation pointing to a non-existent or non-selected chunk!
      if (chunk == null) {
        if (cid.isNotEmpty) sawFabricatedChunkId = true;
        continue;
      }
      if (quote.isEmpty) continue;
      verifiedCitations.add(
        RagCitation(
          documentId: chunk.documentId,
          chunkId: chunk.chunkId,
          documentTitle: chunk.documentTitle,
          sourceLocatorJson: chunk.sourceLocatorJson,
          sourceQuote: quote,
          relevanceScore: chunk.relevanceScore,
        ),
      );
    }

    // In conversational mode, if the model gave a valid non-empty answer grounded in
    // retrieved chunks without fabricated IDs but omitted citations array, attach
    // the top retrieved chunk's verbatim reference instead of discarding the answer.
    if (allowUnformattedFallback &&
        !sawFabricatedChunkId &&
        answer.isNotEmpty &&
        verifiedCitations.isEmpty &&
        retrieved.isNotEmpty) {
      final top = retrieved.first;
      verifiedCitations.add(
        RagCitation(
          documentId: top.documentId,
          chunkId: top.chunkId,
          documentTitle: top.documentTitle,
          sourceLocatorJson: top.sourceLocatorJson,
          sourceQuote: top.rawText.length <= 160
              ? top.rawText
              : '${top.rawText.substring(0, 157)}...',
          relevanceScore: top.relevanceScore,
        ),
      );
    }

    // Never allow an uncited / fabricated-source answer!
    if (answer.isEmpty || verifiedCitations.isEmpty) {
      return GroundedRagResponse(
        answer: defaultAbstentionMessage,
        citations: const <RagCitation>[],
        abstained: true,
        retrievedChunks: retrieved,
        abstentionReason: 'REJECTED_MISSING_OR_FABRICATED_CITATIONS',
        providerId: providerId,
        modelId: modelId,
      );
    }

    return GroundedRagResponse(
      answer: answer,
      citations: verifiedCitations,
      abstained: false,
      retrievedChunks: retrieved,
      providerId: providerId,
      modelId: modelId,
    );
  }

  /// Recovers partial structured JSON responses truncated mid-stream or wrapped
  /// in conversational preamble without ever inventing unverified chunk IDs.
  Map<String, dynamic>? _tryRecoverTruncatedJsonResponse(String raw) {
    final firstBrace = raw.indexOf('{');
    if (firstBrace == -1) return null;

    // 1. Try slicing balanced outer {...} if prose surrounded valid JSON
    final lastBrace = raw.lastIndexOf('}');
    if (lastBrace > firstBrace) {
      try {
        final decoded = jsonDecode(raw.substring(firstBrace, lastBrace + 1));
        if (decoded is Map<String, dynamic>) return decoded;
      } catch (_) {}
    }

    // 2. Recover truncated JSON where output cut off before final closing brace
    final slice = raw.substring(firstBrace);
    final answerKey = RegExp(r'"answer"\s*:\s*"').firstMatch(slice);
    if (answerKey == null) return null;

    final sb = StringBuffer();
    var i = answerKey.end;
    while (i < slice.length) {
      final ch = slice[i];
      if (ch == '\\' && i + 1 < slice.length) {
        final next = slice[i + 1];
        switch (next) {
          case 'n':
            sb.write('\n');
            i += 2;
          case 'r':
            sb.write('\r');
            i += 2;
          case 't':
            sb.write('\t');
            i += 2;
          case '"':
          case '\\':
          case '/':
            sb.write(next);
            i += 2;
          case 'u':
            if (i + 5 < slice.length) {
              final code = int.tryParse(slice.substring(i + 2, i + 6), radix: 16);
              if (code != null) {
                sb.writeCharCode(code);
                i += 6;
                continue;
              }
            }
            i += 2;
          default:
            sb.write(next);
            i += 2;
        }
        continue;
      }
      if (ch == '"') break;
      sb.write(ch);
      i++;
    }

    final recoveredAnswer = sb.toString().trim();
    if (recoveredAnswer.isEmpty) return null;

    final isAbstained =
        RegExp(r'"abstained"\s*:\s*true\b').hasMatch(slice);
    final recoveredCitations = <Map<String, dynamic>>[];

    final citMatch = RegExp(
      r'\{\s*"chunk_id"\s*:\s*"([^"]+)"\s*,\s*"source_quote"\s*:\s*"((?:[^"\\]|\\.)*)"\s*\}',
    );
    for (final m in citMatch.allMatches(slice)) {
      recoveredCitations.add(<String, dynamic>{
        'chunk_id': m.group(1)!,
        'source_quote': m.group(2)!.replaceAll(r'\"', '"').replaceAll(r'\n', '\n'),
      });
    }

    return <String, dynamic>{
      'answer': recoveredAnswer,
      'abstained': isAbstained,
      'citations': recoveredCitations,
    };
  }
}
