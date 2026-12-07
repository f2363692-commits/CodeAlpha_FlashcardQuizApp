/// Approved live-verified FREE_ONLY_MODE model catalog from Phase 3.
/// Only these 7 verified $0 models across Google AI Studio, OpenRouter, and
/// UnoRouter are selectable by the app. Groq remains connected with 0 enabled
/// models until verified $0 pricing exists.
class ApprovedFreeModel {
  const ApprovedFreeModel({
    required this.providerId,
    required this.modelId,
    required this.displayName,
    required this.requiresGoogleFreeTierDisclosure,
  });

  final String providerId;
  final String modelId;
  final String displayName;
  final bool requiresGoogleFreeTierDisclosure;

  String get compositeKey => '$providerId:$modelId';
}

class ApprovedFreeModelCatalog {
  const ApprovedFreeModelCatalog._();

  static const List<ApprovedFreeModel> models = <ApprovedFreeModel>[
    ApprovedFreeModel(
      providerId: 'google_ai_studio',
      modelId: 'gemini-3.5-flash-lite',
      displayName: 'Gemini 3.5 Flash Lite (Google Free Tier)',
      requiresGoogleFreeTierDisclosure: true,
    ),
    ApprovedFreeModel(
      providerId: 'google_ai_studio',
      modelId: 'gemini-flash-lite-latest',
      displayName: 'Gemini Flash Lite Latest (Google Free Tier)',
      requiresGoogleFreeTierDisclosure: true,
    ),
    ApprovedFreeModel(
      providerId: 'openrouter',
      modelId: 'liquid/lfm-3-1.7b:free',
      displayName: 'Liquid LFM-3 1.7B (OpenRouter Free)',
      requiresGoogleFreeTierDisclosure: false,
    ),
    ApprovedFreeModel(
      providerId: 'unorouter',
      modelId: 'mimo-v2.6-flash:free',
      displayName: 'MiMo v2.6 Flash (UnoRouter Free)',
      requiresGoogleFreeTierDisclosure: false,
    ),
    ApprovedFreeModel(
      providerId: 'unorouter',
      modelId: 'step-5-preview:free',
      displayName: 'Step 5 Preview (UnoRouter Free)',
      requiresGoogleFreeTierDisclosure: false,
    ),
    ApprovedFreeModel(
      providerId: 'unorouter',
      modelId: 'gemini-3.6-flash:free',
      displayName: 'Gemini 3.6 Flash (UnoRouter Free)',
      requiresGoogleFreeTierDisclosure: false,
    ),
    ApprovedFreeModel(
      providerId: 'unorouter',
      modelId: 'minimax-m3.1-flash:free',
      displayName: 'MiniMax M3.1 Flash (UnoRouter Free)',
      requiresGoogleFreeTierDisclosure: false,
    ),
  ];

  static bool isApproved(String providerId, String modelId) {
    return models.any(
      (m) => m.providerId == providerId && m.modelId == modelId,
    );
  }

  static ApprovedFreeModel get defaultModel => models.first;
}

/// The 9 supported AI-generated flashcard types.
enum AiCardType {
  qa('qa', 'Question & Answer', 'سؤال وجواب'),
  mcq('mcq', 'Multiple Choice', 'اختيار من متعدد'),
  trueFalse('true_false', 'True / False', 'صح أو خطأ'),
  fillBlank('fill_blank', 'Fill in the Blank', 'أكمل الفراغ'),
  definition('definition', 'Term & Definition', 'مصطلح وتعريف'),
  comparison('comparison', 'Comparison', 'مقارنة'),
  causeEffect('cause_effect', 'Cause & Effect', 'السبب والنتيجة'),
  application('application', 'Applied Scenario', 'تطبيق عملي'),
  formulaStep('formula_step', 'Formula / Steps', 'قانون أو خطوات');

  const AiCardType(this.wireName, this.labelEn, this.labelAr);
  final String wireName;
  final String labelEn;
  final String labelAr;

  static AiCardType? tryParse(String? raw) {
    if (raw == null) return null;
    final normalized = raw.trim().toLowerCase();
    for (final value in AiCardType.values) {
      if (value.wireName == normalized) return value;
    }
    return null;
  }
}

enum AiDraftStatus {
  pendingReview,
  edited,
  approved,
  rejected,
}

class SourceChunkContext {
  const SourceChunkContext({
    required this.chunkId,
    required this.documentId,
    required this.documentTitle,
    required this.documentSha256,
    required this.rawText,
    required this.sourceLocatorJson,
  });

  final String chunkId;
  final String documentId;
  final String documentTitle;
  final String documentSha256;
  final String rawText;
  final String sourceLocatorJson;
}

class AiFlashcardDraft {
  const AiFlashcardDraft({
    required this.draftId,
    required this.cardType,
    required this.question,
    required this.answer,
    required this.explanation,
    required this.options,
    required this.difficulty,
    required this.language,
    required this.documentId,
    required this.chunkId,
    required this.documentTitleSnapshot,
    required this.documentSha256Snapshot,
    required this.sourceLocatorJson,
    required this.sourceQuote,
    this.status = AiDraftStatus.pendingReview,
    this.savedCardId,
  });

  final String draftId;
  final AiCardType cardType;
  final String question;
  final String answer;
  final String explanation;
  final List<String> options;
  final String difficulty; // 'easy' | 'medium' | 'hard'
  final String language; // 'ar' | 'en' | 'mixed'
  final String documentId;
  final String chunkId;
  final String documentTitleSnapshot;
  final String documentSha256Snapshot;
  final String sourceLocatorJson;
  final String sourceQuote;
  final AiDraftStatus status;
  final String? savedCardId;

  AiFlashcardDraft copyWith({
    AiCardType? cardType,
    String? question,
    String? answer,
    String? explanation,
    List<String>? options,
    String? difficulty,
    String? language,
    AiDraftStatus? status,
    String? savedCardId,
  }) {
    return AiFlashcardDraft(
      draftId: draftId,
      cardType: cardType ?? this.cardType,
      question: question ?? this.question,
      answer: answer ?? this.answer,
      explanation: explanation ?? this.explanation,
      options: options ?? this.options,
      difficulty: difficulty ?? this.difficulty,
      language: language ?? this.language,
      documentId: documentId,
      chunkId: chunkId,
      documentTitleSnapshot: documentTitleSnapshot,
      documentSha256Snapshot: documentSha256Snapshot,
      sourceLocatorJson: sourceLocatorJson,
      sourceQuote: sourceQuote,
      status: status ?? this.status,
      savedCardId: savedCardId ?? this.savedCardId,
    );
  }
}

enum AiQaGate {
  schema,
  grounding,
  deduplication,
  contradiction,
}

class AiQaRejection {
  const AiQaRejection({
    required this.candidateIndex,
    required this.gate,
    required this.reasonCode,
    required this.detail,
  });

  final int candidateIndex;
  final AiQaGate gate;
  final String reasonCode;
  final String detail;
}

class ExistingCardSignature {
  const ExistingCardSignature({
    required this.question,
    required this.answer,
  });

  final String question;
  final String answer;
}

class AiGenerationBatchResult {
  const AiGenerationBatchResult({
    required this.jobId,
    required this.documentId,
    required this.providerId,
    required this.modelId,
    required this.acceptedDrafts,
    required this.rejections,
    required this.totalCandidates,
  });

  final String jobId;
  final String documentId;
  final String providerId;
  final String modelId;
  final List<AiFlashcardDraft> acceptedDrafts;
  final List<AiQaRejection> rejections;
  final int totalCandidates;
}
