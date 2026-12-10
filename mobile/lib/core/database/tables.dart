import 'package:drift/drift.dart';

/// Decks organize flashcards by topic and track sync revisions and tombstones.
class Decks extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().nullable()();
  TextColumn get name => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  IntColumn get colorValue => integer().withDefault(const Constant(0xFF1E5AA8))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  IntColumn get deletedAt => integer().nullable()();
  TextColumn get syncStatus => text().withDefault(const Constant('local_only'))();
  TextColumn get conflictPayload => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Core flashcard entity. `deckId` is nullable so deleting a deck moves cards
/// to Uncategorized instead of deleting them (BR-05).
class Flashcards extends Table {
  TextColumn get id => text()();
  TextColumn get deckId =>
      text().nullable().references(Decks, #id, onDelete: KeyAction.setNull)();
  TextColumn get userId => text().nullable()();
  TextColumn get question => text()();
  TextColumn get answer => text()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  IntColumn get deletedAt => integer().nullable()();
  TextColumn get syncStatus => text().withDefault(const Constant('local_only'))();
  TextColumn get conflictPayload => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Media attachments (images / audio) stored as files on disk with metadata here.
class CardMediaItems extends Table {
  @override
  String get tableName => 'card_media';

  TextColumn get id => text()();
  TextColumn get cardId =>
      text().references(Flashcards, #id, onDelete: KeyAction.cascade)();
  TextColumn get mediaType => text()(); // 'image' | 'audio'
  TextColumn get localPath => text()();
  TextColumn get originalName => text()();
  TextColumn get remoteKey => text().nullable()();
  TextColumn get mimeType => text()();
  IntColumn get sizeBytes => integer()();
  TextColumn get checksumSha256 => text().nullable()();
  TextColumn get uploadStatus =>
      text().withDefault(const Constant('local_only'))();
  IntColumn get createdAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Persisted FSRS scheduling state per flashcard.
class FsrsStates extends Table {
  TextColumn get cardId =>
      text().references(Flashcards, #id, onDelete: KeyAction.cascade)();
  IntColumn get state => integer().withDefault(const Constant(0))(); // 0..3
  RealColumn get difficulty => real().withDefault(const Constant(0.0))();
  RealColumn get stability => real().withDefault(const Constant(0.0))();
  IntColumn get reps => integer().withDefault(const Constant(0))();
  IntColumn get lapses => integer().withDefault(const Constant(0))();
  IntColumn get step => integer().withDefault(const Constant(0))();
  IntColumn get dueAt => integer()();
  IntColumn get lastReviewAt => integer().nullable()();
  TextColumn get algorithmVersion =>
      text().withDefault(const Constant('fsrs-5'))();
  TextColumn get parametersVersion =>
      text().withDefault(const Constant('default-w19-v5'))();
  IntColumn get updatedAt => integer()();
  IntColumn get revision => integer().withDefault(const Constant(1))();

  @override
  Set<Column> get primaryKey => {cardId};
}

/// Append-only review event log (FR-FSRS-03, BR-12).
class ReviewLogs extends Table {
  TextColumn get id => text()();
  TextColumn get cardId =>
      text().references(Flashcards, #id, onDelete: KeyAction.cascade)();
  TextColumn get sessionId => text()
      .nullable()
      .references(StudySessions, #id, onDelete: KeyAction.setNull)();
  TextColumn get userId => text().nullable()();
  IntColumn get rating => integer()(); // 1:Again, 2:Hard, 3:Good, 4:Easy
  IntColumn get stateBefore => integer()();
  IntColumn get stateAfter => integer()();
  IntColumn get reviewedAt => integer()();
  RealColumn get elapsedDays => real()();
  RealColumn get scheduledDays => real()();
  RealColumn get stabilityAfter => real()();
  RealColumn get difficultyAfter => real()();
  TextColumn get algorithmVersion => text()();
  TextColumn get parametersVersion => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Records study sessions and scope (FR-STUDY-06).
class StudySessions extends Table {
  TextColumn get id => text()();
  TextColumn get deckId =>
      text().nullable().references(Decks, #id, onDelete: KeyAction.setNull)();
  TextColumn get mode => text()(); // 'linear' | 'fsrs_due'
  IntColumn get startedAt => integer()();
  IntColumn get endedAt => integer().nullable()();
  IntColumn get cardsReviewed => integer().withDefault(const Constant(0))();
  IntColumn get correctCount => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Key-value local user preferences (language, theme, FSRS settings).
class UserPreferences extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Persistent Offline-First outbox queue (FR-SYNC-02, BR-10).
class SyncOutbox extends Table {
  TextColumn get id => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get operation => text()(); // 'upsert' | 'delete' | 'append'
  TextColumn get payloadJson => text()();
  TextColumn get idempotencyKey => text()();
  IntColumn get attemptCount => integer().withDefault(const Constant(0))();
  IntColumn get nextRetryAt => integer().nullable()();
  TextColumn get lastError => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Incremental sync cursor tracking (FR-SYNC-06).
class SyncCursors extends Table {
  TextColumn get streamName => text()();
  TextColumn get cursorToken => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {streamName};
}

/// Audit trail of local exports and imports.
class BackupRecords extends Table {
  TextColumn get id => text()();
  TextColumn get backupType => text()();
  TextColumn get fileName => text()();
  TextColumn get schemaVersion => text()();
  IntColumn get cardCount => integer()();
  IntColumn get deckCount => integer()();
  IntColumn get mediaCount => integer()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Imported educational documents tracked in the local Document Knowledge Base.
/// Original binary files live on disk under `documents/originals/`; never BLOBs.
class Documents extends Table {
  TextColumn get id => text()();
  TextColumn get deckId =>
      text().nullable().references(Decks, #id, onDelete: KeyAction.setNull)();
  TextColumn get title => text()();
  TextColumn get originalName => text()();
  TextColumn get fileExt => text()();
  TextColumn get mimeType => text()();
  IntColumn get sizeBytes => integer()();
  TextColumn get checksumSha256 => text()();
  TextColumn get localPath => text()();
  TextColumn get extractionStatus =>
      text().withDefault(const Constant('pending'))();
  IntColumn get totalUnits => integer().withDefault(const Constant(0))();
  IntColumn get extractedUnits => integer().withDefault(const Constant(0))();
  TextColumn get warningsJson => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Hierarchical headings/sections extracted from a document.
class DocumentSections extends Table {
  TextColumn get id => text()();
  TextColumn get documentId =>
      text().references(Documents, #id, onDelete: KeyAction.cascade)();
  TextColumn get parentSectionId => text()
      .nullable()
      .references(DocumentSections, #id, onDelete: KeyAction.cascade)();
  TextColumn get heading => text()();
  IntColumn get level => integer()();
  IntColumn get orderIndex => integer()();
  IntColumn get startUnit => integer().nullable()();
  IntColumn get endUnit => integer().nullable()();
  TextColumn get coverageStatus =>
      text().withDefault(const Constant('uncovered'))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Extracted structural content units/chunks preserving original raw text and source locators.
class DocumentChunks extends Table {
  TextColumn get id => text()();
  TextColumn get documentId =>
      text().references(Documents, #id, onDelete: KeyAction.cascade)();
  TextColumn get sectionId => text()
      .nullable()
      .references(DocumentSections, #id, onDelete: KeyAction.setNull)();
  IntColumn get chunkIndex => integer()();
  TextColumn get contentType => text()();
  TextColumn get rawText => text()();
  TextColumn get normalizedText => text()();
  IntColumn get tokenCountEst => integer().withDefault(const Constant(0))();
  TextColumn get sourceLocatorJson => text()();
  RealColumn get extractionConfidence =>
      real().withDefault(const Constant(1.0))();
  BoolColumn get needsVisualAi =>
      boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Per-unit extraction accounting ledger enforcing Zero Silent Drop.
class DocumentUnitReports extends Table {
  TextColumn get id => text()();
  TextColumn get documentId =>
      text().references(Documents, #id, onDelete: KeyAction.cascade)();
  IntColumn get unitIndex => integer()();
  TextColumn get unitType => text()();
  TextColumn get sourceLocatorJson => text()();
  TextColumn get status => text()();
  TextColumn get warningCode => text().nullable()();
  TextColumn get errorDetail => text().nullable()();
  BoolColumn get isRecoverable =>
      boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Optional 1:1 metadata extension for Flashcards (9 card types, explanation, options).
class FlashcardMetadataItems extends Table {
  @override
  String get tableName => 'flashcard_metadata';

  TextColumn get cardId =>
      text().references(Flashcards, #id, onDelete: KeyAction.cascade)();
  TextColumn get cardType => text().withDefault(const Constant('qa'))();
  TextColumn get explanation => text().nullable()();
  TextColumn get optionsJson => text().nullable()();
  TextColumn get difficulty => text().nullable()();
  TextColumn get language => text().nullable()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {cardId};
}

/// Source provenance links between approved Flashcards and source Documents/Chunks.
/// Uses ON DELETE SET NULL + immutable snapshots so deleting a document never loses citations.
class CardSourceLinks extends Table {
  TextColumn get id => text()();
  TextColumn get cardId =>
      text().references(Flashcards, #id, onDelete: KeyAction.cascade)();
  TextColumn get documentId =>
      text().nullable().references(Documents, #id, onDelete: KeyAction.setNull)();
  TextColumn get chunkId => text()
      .nullable()
      .references(DocumentChunks, #id, onDelete: KeyAction.setNull)();
  TextColumn get documentTitleSnapshot => text()();
  TextColumn get documentSha256Snapshot => text().nullable()();
  TextColumn get sourceLocatorJson => text()();
  TextColumn get sourceQuote => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Explicit user privacy consents for cloud AI processing scopes.
class PrivacyConsents extends Table {
  TextColumn get id => text()();
  TextColumn get scope => text()();
  TextColumn get policyVersion => text()();
  TextColumn get providerScope => text()();
  IntColumn get grantedAt => integer()();
  IntColumn get revokedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Persistent AI processing job queue supporting pause, resume, cancel, retry,
/// crash recovery, and idempotency (Phase 2 — local orchestration only).
class AiJobs extends Table {
  TextColumn get id => text()();
  TextColumn get jobType => text()();
  TextColumn get documentId =>
      text().nullable().references(Documents, #id, onDelete: KeyAction.cascade)();
  TextColumn get paramsJson => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('queued'))();
  TextColumn get currentStage => text().withDefault(const Constant('init'))();
  IntColumn get totalSteps => integer().withDefault(const Constant(0))();
  IntColumn get completedSteps => integer().withDefault(const Constant(0))();
  TextColumn get idempotencyKey => text()();
  TextColumn get errorCategory => text().nullable()();
  TextColumn get lastError => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Step/chunk-level persistent execution units for [AiJobs].
/// Completed items store `resultJson` and are never re-executed on resume/retry.
class AiJobItems extends Table {
  TextColumn get id => text()();
  TextColumn get jobId =>
      text().references(AiJobs, #id, onDelete: KeyAction.cascade)();
  TextColumn get chunkId => text()
      .nullable()
      .references(DocumentChunks, #id, onDelete: KeyAction.cascade)();
  IntColumn get stepOrder => integer()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get attemptCount => integer().withDefault(const Constant(0))();
  TextColumn get idempotencyKey => text()();
  TextColumn get resultJson => text().nullable()();
  TextColumn get errorCategory => text().nullable()();
  TextColumn get errorMessage => text().nullable()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Portable BM25 fallback vocabulary table (standard SQLite, no FTS5 required).
class LexicalTerms extends Table {
  IntColumn get termId => integer().autoIncrement()();
  TextColumn get term => text().unique()();
  IntColumn get df => integer().withDefault(const Constant(0))();
}

/// Portable BM25 inverted postings linking normalized terms to chunks.
class LexicalPostings extends Table {
  IntColumn get termId => integer()
      .references(LexicalTerms, #termId, onDelete: KeyAction.cascade)();
  TextColumn get chunkId =>
      text().references(DocumentChunks, #id, onDelete: KeyAction.cascade)();
  TextColumn get documentId =>
      text().references(Documents, #id, onDelete: KeyAction.cascade)();
  IntColumn get tf => integer()();

  @override
  Set<Column> get primaryKey => {termId, chunkId};
}

/// Portable BM25 document/chunk token length table for Okapi BM25 scoring.
class LexicalDocLengths extends Table {
  TextColumn get chunkId =>
      text().references(DocumentChunks, #id, onDelete: KeyAction.cascade)();
  TextColumn get documentId =>
      text().references(Documents, #id, onDelete: KeyAction.cascade)();
  IntColumn get tokenLen => integer()();

  @override
  Set<Column> get primaryKey => {chunkId};
}

/// Dimension-agnostic Embedding Space metadata supporting Zero-Downtime Reindexing.
/// Dimensions and L2 normalization status are recorded from actual API responses.
class EmbeddingSpaces extends Table {
  TextColumn get id => text()();
  TextColumn get providerId => text()();
  TextColumn get modelId => text()();
  IntColumn get dimensions => integer()();
  BoolColumn get isL2Normalized =>
      boolean().withDefault(const Constant(true))();
  TextColumn get status => text().withDefault(const Constant('active'))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Local Offline-First Float32 vector embeddings per document chunk.
class ChunkEmbeddings extends Table {
  TextColumn get id => text()();
  TextColumn get spaceId =>
      text().references(EmbeddingSpaces, #id, onDelete: KeyAction.cascade)();
  TextColumn get documentId =>
      text().references(Documents, #id, onDelete: KeyAction.cascade)();
  TextColumn get chunkId =>
      text().references(DocumentChunks, #id, onDelete: KeyAction.cascade)();
  BlobColumn get vectorBlob => blob()();
  IntColumn get dimensions => integer()();
  RealColumn get l2Norm => real()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Independent AI Chat & Study Assistant conversations persisted locally.
class ChatConversations extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get sessionType =>
      text().withDefault(const Constant('chat'))(); // 'chat' | 'study_assistant'
  TextColumn get selectedDocumentIdsJson =>
      text().withDefault(const Constant('[]'))();
  TextColumn get professorConfigJson =>
      text().withDefault(const Constant('{}'))();
  TextColumn get learningMemoryJson =>
      text().withDefault(const Constant('{}'))();
  TextColumn get providerId => text()();
  TextColumn get modelId => text()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Relational join table enforcing strict per-conversation / per-session source isolation.
class ConversationDocuments extends Table {
  TextColumn get conversationId =>
      text().references(ChatConversations, #id, onDelete: KeyAction.cascade)();
  TextColumn get documentId =>
      text().references(Documents, #id, onDelete: KeyAction.cascade)();
  TextColumn get linkSource => text().withDefault(
        const Constant('uploaded'),
      )(); // 'uploaded' | 'explicit_share' | 'migrated_citation'
  IntColumn get addedAt => integer()();

  @override
  Set<Column> get primaryKey => {conversationId, documentId};
}

/// Individual messages in an AI Chat conversation with structured source citations.
class ChatMessages extends Table {
  TextColumn get id => text()();
  TextColumn get conversationId =>
      text().references(ChatConversations, #id, onDelete: KeyAction.cascade)();
  TextColumn get role => text()(); // 'user' | 'assistant' | 'system'
  TextColumn get content => text()();
  TextColumn get citationsJson => text().nullable()();
  BoolColumn get abstained =>
      boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Interactive Quiz definitions (Phase 7 + Smart Variation Engine — strictly isolated from FSRS-5 & ReviewLogs).
class InteractiveQuizzes extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get sourceDocumentId => text()
      .nullable()
      .references(Documents, #id, onDelete: KeyAction.setNull)();
  TextColumn get sourceIdsJson =>
      text().withDefault(const Constant('[]'))();
  TextColumn get quizConfigJson =>
      text().withDefault(const Constant('{}'))();
  TextColumn get limitedSourceWarning => text().nullable()();
  TextColumn get difficulty => text().withDefault(const Constant('medium'))();
  IntColumn get timerSeconds => integer().nullable()();
  BoolColumn get isRemediation =>
      boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Questions belonging to an [InteractiveQuizzes] record (all 6 question types).
class QuizQuestions extends Table {
  TextColumn get id => text()();
  TextColumn get quizId =>
      text().references(InteractiveQuizzes, #id, onDelete: KeyAction.cascade)();
  IntColumn get orderIndex => integer()();
  TextColumn get questionType => text()(); // mcq|true_false|fill_blank|matching|ordering|short_answer
  TextColumn get prompt => text()();
  TextColumn get payloadJson => text().withDefault(const Constant('{}'))();
  TextColumn get correctAnswerJson => text()();
  TextColumn get explanation => text()();
  TextColumn get difficulty => text().withDefault(const Constant('medium'))();
  TextColumn get canonicalKey =>
      text().withDefault(const Constant(''))();
  TextColumn get contentFingerprint =>
      text().withDefault(const Constant(''))();
  TextColumn get topic => text().withDefault(const Constant('General'))();
  TextColumn get sourceDocumentId => text().nullable()();
  TextColumn get sourceChunkId => text().nullable()();
  TextColumn get sourceLocatorJson => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Persisted Interactive Quiz attempt lifecycle & summary (strictly separate from ReviewLogs / FSRS-5).
class QuizAttempts extends Table {
  TextColumn get id => text()();
  TextColumn get quizId =>
      text().references(InteractiveQuizzes, #id, onDelete: KeyAction.cascade)();
  IntColumn get startedAt => integer()();
  IntColumn get completedAt => integer().nullable()();
  IntColumn get durationSeconds => integer().withDefault(const Constant(0))();
  IntColumn get totalQuestions => integer()();
  IntColumn get correctCount => integer()();
  RealColumn get scorePercent => real()();
  TextColumn get answersJson => text()();
  TextColumn get status =>
      text().withDefault(const Constant('completed'))(); // not_started|in_progress|completed|abandoned
  IntColumn get currentQuestionIndex =>
      integer().withDefault(const Constant(0))();
  TextColumn get quizConfigJson =>
      text().withDefault(const Constant('{}'))();
  BoolColumn get isLocked =>
      boolean().withDefault(const Constant(false))();
  IntColumn get updatedAt => integer().withDefault(const Constant(0))();
  BoolColumn get isRemediation =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Independent per-question answer persistence saved immediately on every answer/skip.
class QuizAttemptAnswers extends Table {
  TextColumn get id => text()();
  TextColumn get attemptId =>
      text().references(QuizAttempts, #id, onDelete: KeyAction.cascade)();
  TextColumn get questionId =>
      text().references(QuizQuestions, #id, onDelete: KeyAction.cascade)();
  TextColumn get questionType => text()();
  TextColumn get userAnswerJson => text().nullable()();
  TextColumn get correctAnswerJson => text()();
  BoolColumn get isCorrect =>
      boolean().withDefault(const Constant(false))();
  RealColumn get earnedScore =>
      real().withDefault(const Constant(0.0))();
  IntColumn get answeredAt => integer()();
  IntColumn get timeSpentSeconds =>
      integer().withDefault(const Constant(0))();
  BoolColumn get skipped => boolean().withDefault(const Constant(false))();
  TextColumn get explanation => text().withDefault(const Constant(''))();
  TextColumn get topic => text().withDefault(const Constant('General'))();
  TextColumn get sourceTitle => text().withDefault(const Constant(''))();
  TextColumn get sourceLocatorJson => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Cross-attempt question exposure log used to prevent repetitive quizzes without altering Flashcards/FSRS-5.
class QuizQuestionExposures extends Table {
  TextColumn get id => text()();
  TextColumn get canonicalKey => text()();
  TextColumn get contentFingerprint => text()();
  TextColumn get questionType => text()();
  TextColumn get sourceId => text().nullable()();
  TextColumn get topic => text().withDefault(const Constant('General'))();
  IntColumn get lastSeenAt => integer()();
  IntColumn get seenCount => integer().withDefault(const Constant(1))();
  IntColumn get correctCount => integer().withDefault(const Constant(0))();
  IntColumn get wrongCount => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}
