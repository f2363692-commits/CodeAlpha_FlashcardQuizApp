import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../ai_generator/domain/ai_flashcard_models.dart';
import '../../professor/data/professor_mode_service.dart';
import '../../professor/domain/professor_models.dart';
import '../../rag/data/hybrid_rag_engine.dart';

class StudyProgressInsight {
  const StudyProgressInsight({
    required this.totalReviewedEvents,
    required this.lapsedCardsCount,
    required this.dueCardsCount,
  });

  final int totalReviewedEvents;
  final int lapsedCardsCount;
  final int dueCardsCount;
}

/// Phase 6 AI Study Assistant Service.
///
/// Strictly grounded in user documents via [HybridRagEngine] (`FREE_ONLY_MODE` +
/// Consent + Source Traceability + Abstention when unsupported).
/// Reads `review_logs` / `fsrs_states` strictly READ-ONLY without modifying `FSRS-5`.
class AiStudyAssistantService {
  AiStudyAssistantService(
    this._db,
    this._ragEngine, {
    ProfessorModeService? professorService,
  }) : _professorService =
            professorService ?? ProfessorModeService(_db, _ragEngine);

  final AppDatabase _db;
  final HybridRagEngine _ragEngine;
  final ProfessorModeService _professorService;

  Future<ProfessorDocumentProfile> buildProfessorProfile(
    Set<String> documentIds,
  ) {
    return _professorService.buildScopedProfile(documentIds);
  }

  Future<ProfessorResponseResult> askProfessorSession({
    required String query,
    required Set<String> documentIds,
    required ProfessorSessionConfig config,
    required ProfessorLearningMemory memory,
    ApprovedFreeModel? model,
    List<double>? queryVector,
    List<Map<String, String>> conversationHistory = const <Map<String, String>>[],
    bool isArabicUi = false,
    bool offlineOnly = false,
  }) {
    return _professorService.askProfessor(
      query: query,
      documentIds: documentIds,
      config: config,
      memory: memory,
      model: model,
      queryVector: queryVector,
      conversationHistory: conversationHistory,
      isArabicUi: isArabicUi,
      offlineOnly: offlineOnly,
    );
  }

  Future<GroundedRagResponse> explainTopic({
    required String topic,
    required Set<String> documentIds,
    ApprovedFreeModel? model,
    List<double>? queryVector,
    bool allowOpenEnded = false,
  }) {
    const instruction =
        'Explain the requested topic clearly in the user language (Arabic or English). '
        'When SOURCE_CHUNKS are provided, cite where each fact appears.';
    if (allowOpenEnded) {
      return _ragEngine.answerConversational(
        query: topic,
        model: model ?? ApprovedFreeModelCatalog.defaultModel,
        documentIds: documentIds,
        queryVector: queryVector,
        taskInstruction: instruction,
      );
    }
    return _ragEngine.answerGrounded(
      query: topic,
      model: model ?? ApprovedFreeModelCatalog.defaultModel,
      documentIds: documentIds,
      queryVector: queryVector,
      taskInstruction:
          'Explain the requested topic clearly in the user language (Arabic or English) '
          'strictly using ONLY SOURCE_CHUNKS and explicitly citing where each fact appears.',
    );
  }

  Future<GroundedRagResponse> simplifyConcept({
    required String concept,
    required Set<String> documentIds,
    ApprovedFreeModel? model,
    List<double>? queryVector,
    bool allowOpenEnded = false,
  }) {
    const instruction =
        'Simplify this difficult concept step-by-step using plain language in the user language.';
    if (allowOpenEnded) {
      return _ragEngine.answerConversational(
        query: concept,
        model: model ?? ApprovedFreeModelCatalog.defaultModel,
        documentIds: documentIds,
        queryVector: queryVector,
        taskInstruction: instruction,
      );
    }
    return _ragEngine.answerGrounded(
      query: concept,
      model: model ?? ApprovedFreeModelCatalog.defaultModel,
      documentIds: documentIds,
      queryVector: queryVector,
      taskInstruction:
          'Simplify this difficult concept step-by-step using plain language '
          'strictly grounded in SOURCE_CHUNKS without introducing external facts.',
    );
  }

  Future<GroundedRagResponse> answerFromMaterial({
    required String question,
    required Set<String> documentIds,
    ApprovedFreeModel? model,
    List<double>? queryVector,
    bool allowOpenEnded = false,
  }) {
    if (allowOpenEnded) {
      return _ragEngine.answerConversational(
        query: question,
        model: model ?? ApprovedFreeModelCatalog.defaultModel,
        documentIds: documentIds,
        queryVector: queryVector,
        taskInstruction:
            'Answer the user question helpfully in their language using SOURCE_CHUNKS when available.',
      );
    }
    return _ragEngine.answerGrounded(
      query: question,
      model: model ?? ApprovedFreeModelCatalog.defaultModel,
      documentIds: documentIds,
      queryVector: queryVector,
      taskInstruction:
          'Answer the question directly from SOURCE_CHUNKS with exact source citations. '
          'If absent, abstain.',
    );
  }

  Future<GroundedRagResponse> compareConcepts({
    required String conceptA,
    required String conceptB,
    required Set<String> documentIds,
    ApprovedFreeModel? model,
    List<double>? queryVector,
    bool allowOpenEnded = false,
  }) {
    if (allowOpenEnded) {
      return _ragEngine.answerConversational(
        query: conceptA == conceptB ? conceptA : '$conceptA vs $conceptB',
        model: model ?? ApprovedFreeModelCatalog.defaultModel,
        documentIds: documentIds,
        queryVector: queryVector,
        taskInstruction:
            'Compare the concepts clearly (similarities & differences) in the user language.',
      );
    }
    return _ragEngine.answerGrounded(
      query: '$conceptA $conceptB',
      model: model ?? ApprovedFreeModelCatalog.defaultModel,
      documentIds: documentIds,
      queryVector: queryVector,
      taskInstruction:
          'Compare "$conceptA" and "$conceptB" (similarities & differences) strictly '
          'using ONLY evidence from SOURCE_CHUNKS with citations.',
    );
  }

  Future<GroundedRagResponse> summarizeSection({
    required String documentId,
    required String sectionId,
    ApprovedFreeModel? model,
  }) async {
    final section = await (_db.select(_db.documentSections)
          ..where((s) => s.id.equals(sectionId) & s.documentId.equals(documentId)))
        .getSingleOrNull();
    if (section == null) {
      return const GroundedRagResponse(
        answer: HybridRagEngine.defaultAbstentionMessage,
        citations: <RagCitation>[],
        abstained: true,
        retrievedChunks: <RagRetrievedChunk>[],
        abstentionReason: 'SECTION_NOT_FOUND',
      );
    }

    return _ragEngine.answerGrounded(
      query: section.heading,
      model: model ?? ApprovedFreeModelCatalog.defaultModel,
      documentIds: <String>{documentId},
      taskInstruction:
          'Summarize the section "${section.heading}" concisely using ONLY SOURCE_CHUNKS '
          'and cite each source locator.',
    );
  }

  /// Read-only study analytics reconciled directly from `review_logs` & `fsrs_states`.
  Future<StudyProgressInsight> getStudyInsights() async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final reviews = await _db.select(_db.reviewLogs).get();
    final fsrsRows = await _db.select(_db.fsrsStates).get();
    final lapsed = fsrsRows.where((s) => s.lapses > 0).length;
    final due = fsrsRows.where((s) => s.dueAt <= nowMs).length;

    return StudyProgressInsight(
      totalReviewedEvents: reviews.length,
      lapsedCardsCount: lapsed,
      dueCardsCount: due,
    );
  }
}
