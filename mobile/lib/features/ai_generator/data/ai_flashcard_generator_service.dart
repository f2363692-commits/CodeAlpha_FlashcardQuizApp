import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../ai_gateway/data/secure_ai_gateway_client.dart';
import '../../ai_jobs/data/ai_job_manager.dart';
import '../../flashcards/data/flashcard_repository.dart';
import '../domain/ai_flashcard_models.dart';
import '../domain/ai_flashcard_qa_pipeline.dart';

class UnsupportedModelException implements Exception {
  const UnsupportedModelException({
    required this.providerId,
    required this.modelId,
    required this.message,
  });

  final String providerId;
  final String modelId;
  final String message;

  @override
  String toString() =>
      'UnsupportedModelException($providerId:$modelId): $message';
}

class SavedCardProvenance {
  const SavedCardProvenance({
    required this.cardId,
    required this.metadata,
    required this.sourceLinks,
  });

  final String cardId;
  final FlashcardMetadataItem? metadata;
  final List<CardSourceLink> sourceLinks;
}

/// Phase 4 AI Flashcard Generator Service.
///
/// Architectural guarantees:
/// - Routes 100% of AI calls through [SecureAiGatewayClient] (`FREE_ONLY_MODE`).
/// - Allows ONLY the 7 approved live-verified free models from [ApprovedFreeModelCatalog].
/// - Enforces [PrivacyConsentService] via [SecureAiGatewayClient] BEFORE any network call.
/// - Tracks chunk generation through [AiJobManager].
/// - Filters every generated candidate through all 4 [AiFlashcardQaPipeline] gates
///   (Schema, Grounding, Deduplication, Contradiction Detection).
/// - Saves approved drafts strictly through the existing [FlashcardRepository.createFlashcard]
///   (leaving FSRS-5 & outbox 100% untouched) plus `flashcard_metadata` and
///   immutable `card_source_links` snapshots that survive document deletion.
class AiFlashcardGeneratorService {
  AiFlashcardGeneratorService({
    required AppDatabase db,
    required SecureAiGatewayClient gatewayClient,
    required FlashcardRepository flashcardRepository,
    required AiJobManager jobManager,
    AiFlashcardQaPipeline? qaPipeline,
    Uuid? uuid,
  })  : _db = db,
        _gateway = gatewayClient,
        _flashcards = flashcardRepository,
        _jobManager = jobManager,
        _qa = qaPipeline ?? AiFlashcardQaPipeline(),
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final SecureAiGatewayClient _gateway;
  final FlashcardRepository _flashcards;
  final AiJobManager _jobManager;
  final AiFlashcardQaPipeline _qa;
  final Uuid _uuid;

  /// Generates AI flashcard drafts from a local Knowledge Base document.
  Future<AiGenerationBatchResult> generateFromDocument({
    required String documentId,
    required ApprovedFreeModel model,
    List<AiCardType> requestedTypes = AiCardType.values,
    int cardsPerChunk = 3,
    String? targetDeckId,
    int maxChunks = 5,
  }) async {
    _assertApprovedModel(model.providerId, model.modelId);
    // Fail fast BEFORE creating any local job or touching the network.
    await _gateway.assertConsentForTransmission(
      providerId: model.providerId,
      includesDocumentContent: true,
    );

    final doc = await (_db.select(_db.documents)
          ..where((d) => d.id.equals(documentId) & d.deletedAt.isNull()))
        .getSingleOrNull();
    if (doc == null) {
      throw StateError('Document "$documentId" not found or deleted.');
    }

    final allDbChunks = await (_db.select(_db.documentChunks)
          ..where((c) => c.documentId.equals(documentId))
          ..orderBy([(c) => OrderingTerm.asc(c.chunkIndex)])
          ..limit(maxChunks))
        .get();
    final dbChunks =
        allDbChunks.where((c) => c.extractionConfidence >= 0.45).toList();
    if (dbChunks.isEmpty) {
      throw StateError(
        allDbChunks.isEmpty
            ? 'Document "$documentId" has no extracted text chunks.'
            : 'Document "$documentId" contains only unreadable/quarantined units and requires OCR or re-extraction before generating flashcards.',
      );
    }

    final chunksById = <String, SourceChunkContext>{
      for (final c in dbChunks)
        c.id: SourceChunkContext(
          chunkId: c.id,
          documentId: doc.id,
          documentTitle: doc.title,
          documentSha256: doc.checksumSha256,
          rawText: c.rawText,
          sourceLocatorJson: c.sourceLocatorJson,
        ),
    };

    final existingSignatures = await _loadExistingDeckSignatures(targetDeckId);

    final jobId = await _jobManager.createJob(
      jobType: 'flashcard_generation',
      idempotencyKey:
          'gen:$documentId:${model.compositeKey}:${DateTime.now().toUtc().millisecondsSinceEpoch}',
      documentId: documentId,
      params: <String, Object?>{
        'provider_id': model.providerId,
        'model_id': model.modelId,
        'requested_types': requestedTypes.map((t) => t.wireName).toList(),
        'cards_per_chunk': cardsPerChunk,
      },
      chunkIds: dbChunks.map((c) => c.id).toList(),
    );

    final allAccepted = <AiFlashcardDraft>[];
    final allRejections = <AiQaRejection>[];
    var totalCandidates = 0;

    await _jobManager.runJob(jobId, (job, item) async {
      final chunk = chunksById[item.chunkId!];
      if (chunk == null) {
        return const <String, Object?>{'skipped': true};
      }

      final messages = _buildGenerationPrompt(
        chunk: chunk,
        requestedTypes: requestedTypes,
        cardCount: cardsPerChunk,
      );

      final response = await _gateway.complete(
        providerId: model.providerId,
        modelId: model.modelId,
        messages: messages,
        includesDocumentContent: true,
        temperature: 0.2,
        maxTokens: 1200,
      );

      final qaRes = _qa.evaluateRawJson(
        rawModelOutput: response.content,
        chunksById: <String, SourceChunkContext>{chunk.chunkId: chunk},
        existingCards: <ExistingCardSignature>[
          ...existingSignatures,
          ...allAccepted.map(
            (d) => ExistingCardSignature(
              question: d.question,
              answer: d.answer,
            ),
          ),
        ],
      );

      allAccepted.addAll(qaRes.acceptedDrafts);
      allRejections.addAll(qaRes.rejections);
      totalCandidates += qaRes.totalCandidates;

      return <String, Object?>{
        'correlation_id': response.correlationId,
        'accepted': qaRes.acceptedDrafts.length,
        'rejected': qaRes.rejections.length,
      };
    });

    return AiGenerationBatchResult(
      jobId: jobId,
      documentId: documentId,
      providerId: model.providerId,
      modelId: model.modelId,
      acceptedDrafts: allAccepted,
      rejections: allRejections,
      totalCandidates: totalCandidates,
    );
  }

  /// Regenerates a single draft from its exact source chunk, applying all 4 QA gates.
  Future<AiQaPipelineResult> regenerateDraft({
    required AiFlashcardDraft originalDraft,
    required ApprovedFreeModel model,
    String? feedbackInstruction,
    String? targetDeckId,
  }) async {
    _assertApprovedModel(model.providerId, model.modelId);

    final chunkRow = await (_db.select(_db.documentChunks)
          ..where((c) => c.id.equals(originalDraft.chunkId)))
        .getSingleOrNull();
    if (chunkRow == null) {
      throw StateError(
        'Cannot regenerate: source chunk "${originalDraft.chunkId}" no longer exists.',
      );
    }
    if (chunkRow.extractionConfidence < 0.45) {
      throw StateError(
        'Cannot regenerate: source chunk "${originalDraft.chunkId}" is quarantined as unreadable.',
      );
    }

    final chunk = SourceChunkContext(
      chunkId: chunkRow.id,
      documentId: originalDraft.documentId,
      documentTitle: originalDraft.documentTitleSnapshot,
      documentSha256: originalDraft.documentSha256Snapshot,
      rawText: chunkRow.rawText,
      sourceLocatorJson: originalDraft.sourceLocatorJson,
    );

    final existing = await _loadExistingDeckSignatures(targetDeckId);
    final messages = _buildGenerationPrompt(
      chunk: chunk,
      requestedTypes: <AiCardType>[originalDraft.cardType],
      cardCount: 1,
      extraInstruction:
          'Regenerate a clearer, non-duplicate replacement for the previous draft '
          '("${originalDraft.question}"). ${feedbackInstruction ?? ""}',
    );

    final response = await _gateway.complete(
      providerId: model.providerId,
      modelId: model.modelId,
      messages: messages,
      includesDocumentContent: true,
      temperature: 0.3,
      maxTokens: 600,
    );

    return _qa.evaluateRawJson(
      rawModelOutput: response.content,
      chunksById: <String, SourceChunkContext>{chunk.chunkId: chunk},
      existingCards: existing,
    );
  }

  /// Approves and persists reviewed drafts strictly via existing
  /// [FlashcardRepository.createFlashcard], plus `flashcard_metadata` and
  /// immutable `card_source_links` snapshots.
  Future<List<String>> approveAndSaveDrafts({
    required List<AiFlashcardDraft> drafts,
    String? deckId,
  }) async {
    final savedIds = <String>[];
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    for (final draft in drafts) {
      if (draft.status == AiDraftStatus.rejected) continue;

      // 1. Save core flashcard through existing FlashcardRepository (FSRS-5 & outbox untouched!)
      final cardId = await _flashcards.createFlashcard(
        question: draft.question,
        answer: draft.answer,
        deckId: deckId,
      );

      // 2. Save 1:1 extended metadata (`flashcard_metadata`) & immutable citation snapshot (`card_source_links`)
      await _db.transaction(() async {
        await _db.into(_db.flashcardMetadataItems).insert(
              FlashcardMetadataItemsCompanion.insert(
                cardId: cardId,
                cardType: Value(draft.cardType.wireName),
                explanation: Value(draft.explanation),
                optionsJson: Value(
                  draft.options.isEmpty ? null : jsonEncode(draft.options),
                ),
                difficulty: Value(draft.difficulty),
                language: Value(draft.language),
                updatedAt: nowMs,
              ),
              mode: InsertMode.insertOrReplace,
            );

        await _db.into(_db.cardSourceLinks).insert(
              CardSourceLinksCompanion.insert(
                id: _uuid.v4(),
                cardId: cardId,
                documentId: Value(draft.documentId),
                chunkId: Value(draft.chunkId),
                documentTitleSnapshot: draft.documentTitleSnapshot,
                documentSha256Snapshot: Value(draft.documentSha256Snapshot),
                sourceLocatorJson: draft.sourceLocatorJson,
                sourceQuote: draft.sourceQuote,
                createdAt: nowMs,
              ),
            );
      });

      savedIds.add(cardId);
    }

    return savedIds;
  }

  Future<SavedCardProvenance> getCardMetadataAndSources(String cardId) async {
    final meta = await (_db.select(_db.flashcardMetadataItems)
          ..where((m) => m.cardId.equals(cardId)))
        .getSingleOrNull();
    final links = await (_db.select(_db.cardSourceLinks)
          ..where((l) => l.cardId.equals(cardId)))
        .get();
    return SavedCardProvenance(
      cardId: cardId,
      metadata: meta,
      sourceLinks: links,
    );
  }

  void _assertApprovedModel(String providerId, String modelId) {
    if (!ApprovedFreeModelCatalog.isApproved(providerId, modelId)) {
      throw UnsupportedModelException(
        providerId: providerId,
        modelId: modelId,
        message:
            'Model ($providerId, $modelId) is not in the approved FREE_ONLY_MODE catalog.',
      );
    }
  }

  Future<List<ExistingCardSignature>> _loadExistingDeckSignatures(
    String? deckId,
  ) async {
    final query = _db.select(_db.flashcards)
      ..where((c) => c.deletedAt.isNull());
    if (deckId != null && deckId.trim().isNotEmpty) {
      query.where((c) => c.deckId.equals(deckId.trim()));
    }
    final rows = await query.get();
    return rows
        .map(
          (r) => ExistingCardSignature(question: r.question, answer: r.answer),
        )
        .toList();
  }

  List<Map<String, String>> _buildGenerationPrompt({
    required SourceChunkContext chunk,
    required List<AiCardType> requestedTypes,
    required int cardCount,
    String? extraInstruction,
  }) {
    final allowedTypes = requestedTypes.map((t) => t.wireName).join(', ');
    final systemPrompt =
        'You are a strict educational flashcard generator. '
        'Return ONLY valid JSON with shape {"cards":[...]}. '
        'Every card MUST be strictly grounded in the provided SOURCE_CHUNK with verbatim source_quote. '
        'Never invent facts outside SOURCE_CHUNK. '
        'Allowed card_type values: $allowedTypes. '
        'Required fields per card: card_type, question, answer, explanation, options (array, required for mcq), '
        'difficulty (easy|medium|hard), language (ar|en|mixed), source_chunk_id (must equal "${chunk.chunkId}"), source_quote.';

    final userPrompt = StringBuffer()
      ..writeln('Generate $cardCount grounded flashcards from SOURCE_CHUNK.')
      ..writeln('SOURCE_CHUNK_ID: ${chunk.chunkId}')
      ..writeln('DOCUMENT_TITLE: ${chunk.documentTitle}')
      ..writeln('SOURCE_CHUNK_TEXT:')
      ..writeln(chunk.rawText);
    if (extraInstruction != null && extraInstruction.trim().isNotEmpty) {
      userPrompt
        ..writeln()
        ..writeln('ADDITIONAL_INSTRUCTION: ${extraInstruction.trim()}');
    }

    return <Map<String, String>>[
      <String, String>{'role': 'system', 'content': systemPrompt},
      <String, String>{'role': 'user', 'content': userPrompt.toString()},
    ];
  }
}
