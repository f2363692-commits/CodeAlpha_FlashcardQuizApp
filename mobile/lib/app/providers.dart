import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../core/database/app_database.dart';
import '../features/ai_chat/data/ai_chat_repository.dart';
import '../features/ai_gateway/data/android_attestation_service.dart';
import '../features/ai_gateway/data/secure_ai_gateway_client.dart';
import '../features/ai_generator/data/ai_flashcard_generator_service.dart';
import '../features/ai_generator/domain/ai_flashcard_qa_pipeline.dart';
import '../features/ai_jobs/data/ai_job_manager.dart';
import '../features/backup/data/backup_service.dart';
import '../features/backup/data/google_drive_backup_service.dart';
import '../features/decks/data/deck_repository.dart';
import '../features/decks/domain/deck_item.dart';
import '../features/extraction/data/unified_extraction_pipeline.dart';
import '../features/flashcards/data/flashcard_repository.dart';
import '../features/flashcards/domain/flashcard_item.dart';
import '../features/interactive_quiz/data/interactive_quiz_repository.dart';
import '../features/knowledge_base/data/content_coverage_analyzer.dart';
import '../features/knowledge_base/data/document_knowledge_repository.dart';
import '../features/knowledge_base/data/document_storage_service.dart';
import '../features/media/data/media_storage_service.dart';
import '../features/nlp/domain/similarity_and_rules.dart';
import '../features/nlp/domain/structure_aware_chunker.dart';
import '../features/ocr_stt/data/hybrid_ocr_service.dart';
import '../features/ocr_stt/data/hybrid_stt_service.dart';
import '../features/ocr_stt/data/ocr_stt_ingestion_service.dart';
import '../features/ocr_stt/data/pdf_page_rasterizer.dart';
import '../features/ocr_stt/domain/ocr_stt_models.dart';
import '../features/privacy/data/privacy_consent_service.dart';
import '../features/professor/data/professor_mode_service.dart';
import '../features/rag/data/hybrid_rag_engine.dart';
import '../features/rag/data/local_vector_store_service.dart';
import '../features/search/data/adaptive_lexical_search_engine.dart';
import '../features/search/data/lexical_search_engine.dart';
import '../features/settings/data/settings_repository.dart';
import '../features/spaced_repetition/domain/fsrs5_engine.dart';
import '../features/spaced_repetition/domain/spaced_repetition_engine.dart';
import '../features/statistics/data/statistics_repository.dart';
import '../features/study/data/study_repository.dart';
import '../features/study_assistant/data/ai_study_assistant_service.dart';
import '../features/sync/data/sync_diagnostics_repository.dart';

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('SharedPreferences must be overridden at startup.');
});

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final mediaStorageServiceProvider = Provider<MediaStorageService>((ref) {
  return MediaStorageService();
});

final documentStorageServiceProvider = Provider<DocumentStorageService>((ref) {
  return DocumentStorageService();
});

final unifiedExtractionPipelineProvider =
    Provider<UnifiedExtractionPipeline>((ref) {
  return const UnifiedExtractionPipeline();
});

final classicalNlpProcessorProvider = Provider<ClassicalNlpProcessor>((ref) {
  return const ClassicalNlpProcessor();
});

final contentCoverageAnalyzerProvider =
    Provider<ContentCoverageAnalyzer>((ref) {
  return ContentCoverageAnalyzer(ref.watch(appDatabaseProvider));
});

final lexicalSearchEngineProvider = Provider<LexicalSearchEngine>((ref) {
  return AdaptiveLexicalSearchEngine(ref.watch(appDatabaseProvider));
});

final aiJobManagerProvider = Provider<AiJobManager>((ref) {
  return AiJobManager(ref.watch(appDatabaseProvider));
});

final privacyConsentServiceProvider = Provider<PrivacyConsentService>((ref) {
  return PrivacyConsentService(ref.watch(appDatabaseProvider));
});

final androidAttestationBridgeProvider =
    Provider<AndroidAttestationBridge>((ref) {
  return MethodChannelAndroidAttestationBridge();
});

final gatewayInstallIdProvider = Provider<String>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  const key = 'ai_gateway_install_id';
  final existing = prefs.getString(key);
  if (existing != null && existing.isNotEmpty) {
    return existing;
  }
  final generated = const Uuid().v4();
  prefs.setString(key, generated);
  return generated;
});

final secureAiGatewayClientProvider = Provider<SecureAiGatewayClient>((ref) {
  const baseUrl = String.fromEnvironment(
    'AI_GATEWAY_BASE_URL',
    defaultValue: 'https://flashcardquiz.dpdns.org',
  );
  const projectNum = int.fromEnvironment(
    'PLAY_INTEGRITY_CLOUD_PROJECT_NUMBER',
    defaultValue: 0,
  );
  return SecureAiGatewayClient(
    baseUrl: baseUrl,
    installId: ref.watch(gatewayInstallIdProvider),
    attestationBridge: ref.watch(androidAttestationBridgeProvider),
    consentService: ref.watch(privacyConsentServiceProvider),
    cloudProjectNumber: projectNum > 0 ? projectNum : null,
    requirePlayIntegrity: false,
  );
});

final aiFlashcardQaPipelineProvider = Provider<AiFlashcardQaPipeline>((ref) {
  return AiFlashcardQaPipeline();
});

final aiFlashcardGeneratorServiceProvider =
    Provider<AiFlashcardGeneratorService>((ref) {
  return AiFlashcardGeneratorService(
    db: ref.watch(appDatabaseProvider),
    gatewayClient: ref.watch(secureAiGatewayClientProvider),
    flashcardRepository: ref.watch(flashcardRepositoryProvider),
    jobManager: ref.watch(aiJobManagerProvider),
    qaPipeline: ref.watch(aiFlashcardQaPipelineProvider),
  );
});

class _UnavailableLocalOcrEngine implements LocalOcrEngine {
  const _UnavailableLocalOcrEngine();

  @override
  String get engineId => 'local_ocr_unavailable';

  @override
  bool get supportsArabic => false;

  @override
  bool get supportsEnglish => false;

  @override
  Future<OcrEngineOutput> recognize(OcrPageInput page) async {
    return const OcrEngineOutput(
      text: '',
      confidence: 0.0,
      engineId: 'local_ocr_unavailable',
    );
  }
}

class _UnavailableLocalSttEngine implements LocalSttEngine {
  const _UnavailableLocalSttEngine();

  @override
  String get engineId => 'local_stt_unavailable';

  @override
  bool get supportsArabic => false;

  @override
  bool get supportsEnglish => false;

  @override
  Future<SttEngineOutput> transcribe(AudioSegmentInput segment) async {
    return const SttEngineOutput(
      transcript: '',
      confidence: 0.0,
      engineId: 'local_stt_unavailable',
    );
  }
}

final hybridOcrServiceProvider = Provider<HybridOcrService>((ref) {
  return HybridOcrService(
    localEngine: const _UnavailableLocalOcrEngine(),
    gatewayClient: ref.watch(secureAiGatewayClientProvider),
  );
});

final hybridSttServiceProvider = Provider<HybridSttService>((ref) {
  return HybridSttService(
    localEngine: const _UnavailableLocalSttEngine(),
    gatewayClient: ref.watch(secureAiGatewayClientProvider),
  );
});

final ocrSttIngestionServiceProvider = Provider<OcrSttIngestionService>((ref) {
  return OcrSttIngestionService(
    ref.watch(appDatabaseProvider),
    searchEngine: ref.watch(lexicalSearchEngineProvider),
  );
});

final pdfPageRasterizerProvider = Provider<PdfPageRasterizer>((ref) {
  return PdfPageRasterizer();
});

final localVectorStoreServiceProvider =
    Provider<LocalVectorStoreService>((ref) {
  return LocalVectorStoreService(
    ref.watch(appDatabaseProvider),
    gatewayClient: ref.watch(secureAiGatewayClientProvider),
  );
});

final hybridRagEngineProvider = Provider<HybridRagEngine>((ref) {
  return HybridRagEngine(
    db: ref.watch(appDatabaseProvider),
    lexicalEngine: ref.watch(lexicalSearchEngineProvider),
    vectorStore: ref.watch(localVectorStoreServiceProvider),
    gatewayClient: ref.watch(secureAiGatewayClientProvider),
  );
});

final professorModeServiceProvider = Provider<ProfessorModeService>((ref) {
  return ProfessorModeService(
    ref.watch(appDatabaseProvider),
    ref.watch(hybridRagEngineProvider),
  );
});

final aiChatRepositoryProvider = Provider<AiChatRepository>((ref) {
  return AiChatRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(hybridRagEngineProvider),
    professorService: ref.watch(professorModeServiceProvider),
  );
});

final aiStudyAssistantServiceProvider =
    Provider<AiStudyAssistantService>((ref) {
  return AiStudyAssistantService(
    ref.watch(appDatabaseProvider),
    ref.watch(hybridRagEngineProvider),
    professorService: ref.watch(professorModeServiceProvider),
  );
});

final interactiveQuizRepositoryProvider =
    Provider<InteractiveQuizRepository>((ref) {
  return InteractiveQuizRepository(
    ref.watch(appDatabaseProvider),
    gatewayClient: ref.watch(secureAiGatewayClientProvider),
  );
});

final documentKnowledgeRepositoryProvider =
    Provider<DocumentKnowledgeRepository>((ref) {
  return DocumentKnowledgeRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(documentStorageServiceProvider),
    ref.watch(unifiedExtractionPipelineProvider),
    searchEngine: ref.watch(lexicalSearchEngineProvider),
    chunker: const StructureAwareChunker(),
  );
});

final spacedRepetitionEngineProvider = Provider<SpacedRepetitionEngine>((ref) {
  return const Fsrs5Engine();
});

final deckRepositoryProvider = Provider<DeckRepository>((ref) {
  return DeckRepository(ref.watch(appDatabaseProvider));
});

final flashcardRepositoryProvider = Provider<FlashcardRepository>((ref) {
  return FlashcardRepository(
    ref.watch(appDatabaseProvider),
    mediaStorage: ref.watch(mediaStorageServiceProvider),
  );
});

final studyRepositoryProvider = Provider<StudyRepository>((ref) {
  return StudyRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(flashcardRepositoryProvider),
    ref.watch(spacedRepetitionEngineProvider),
  );
});

final statisticsRepositoryProvider = Provider<StatisticsRepository>((ref) {
  return StatisticsRepository(ref.watch(appDatabaseProvider));
});

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository(ref.watch(sharedPreferencesProvider));
});

final backupServiceProvider = Provider<BackupService>((ref) {
  return BackupService(
    ref.watch(appDatabaseProvider),
    ref.watch(mediaStorageServiceProvider),
  );
});

final syncDiagnosticsRepositoryProvider =
    Provider<SyncDiagnosticsRepository>((ref) {
  return SyncDiagnosticsRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(mediaStorageServiceProvider),
  );
});

final googleDriveBackupServiceProvider =
    Provider<GoogleDriveBackupService>((ref) {
  return GoogleDriveBackupService(ref.watch(backupServiceProvider));
});

class GoogleAccountController
    extends StateNotifier<AsyncValue<GoogleAccountProfile?>> {
  GoogleAccountController(this._drive) : super(const AsyncValue.data(null)) {
    _init();
  }

  final GoogleDriveBackupService _drive;

  Future<void> _init() async {
    final restored = await _drive.restoreSignInSilently();
    if (mounted && restored != null) {
      state = AsyncValue.data(restored);
    }
  }

  Future<void> signIn() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _drive.signIn());
  }

  Future<void> signOut() async {
    await _drive.signOut();
    state = const AsyncValue.data(null);
  }
}

final googleAccountControllerProvider = StateNotifierProvider<
    GoogleAccountController, AsyncValue<GoogleAccountProfile?>>((ref) {
  return GoogleAccountController(ref.watch(googleDriveBackupServiceProvider));
});

class SettingsController extends StateNotifier<AppSettingsState> {
  SettingsController(this._repo) : super(_repo.load());

  final SettingsRepository _repo;

  Future<void> setLocaleCode(String? code) async {
    await _repo.saveLocaleCode(code);
    state = code == null
        ? state.copyWith(clearLocale: true)
        : state.copyWith(localeCode: code);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await _repo.saveThemeMode(mode);
    state = state.copyWith(themeMode: mode);
  }

  Future<void> setFsrsSettings({
    required double desiredRetention,
    required int maximumIntervalDays,
  }) async {
    await _repo.saveFsrsSettings(
      desiredRetention: desiredRetention,
      maximumIntervalDays: maximumIntervalDays,
    );
    state = state.copyWith(
      desiredRetention: desiredRetention.clamp(0.75, 0.97),
      maximumIntervalDays: maximumIntervalDays.clamp(30, 36500),
    );
  }
}

final settingsControllerProvider =
    StateNotifierProvider<SettingsController, AppSettingsState>((ref) {
  return SettingsController(ref.watch(settingsRepositoryProvider));
});

// Search / filter / sort state for the main flashcards list
final searchQueryProvider = StateProvider<String>((ref) => '');
final selectedDeckFilterProvider = StateProvider<String?>((ref) => null);
final cardStatusFilterProvider =
    StateProvider<CardFilterStatus>((ref) => CardFilterStatus.all);
final cardSortOrderProvider =
    StateProvider<CardSortOrder>((ref) => CardSortOrder.newest);

final decksStreamProvider = StreamProvider<List<DeckItem>>((ref) {
  return ref.watch(deckRepositoryProvider).watchDecks();
});

final uncategorizedCountProvider = StreamProvider<int>((ref) {
  return ref.watch(deckRepositoryProvider).watchUncategorizedCardCount();
});

final uncategorizedDueCountProvider = StreamProvider<int>((ref) {
  return ref.watch(deckRepositoryProvider).watchUncategorizedDueCount();
});

final filteredFlashcardsProvider = StreamProvider<List<FlashcardItem>>((ref) {
  return ref.watch(flashcardRepositoryProvider).watchFlashcards(
        deckId: ref.watch(selectedDeckFilterProvider),
        query: ref.watch(searchQueryProvider),
        filter: ref.watch(cardStatusFilterProvider),
        sort: ref.watch(cardSortOrderProvider),
      );
});

final statisticsSummaryProvider = StreamProvider<StatisticsSummary>((ref) {
  return ref.watch(statisticsRepositoryProvider).watchSummary();
});

final pendingOutboxCountProvider = StreamProvider<int>((ref) {
  return ref.watch(syncDiagnosticsRepositoryProvider).watchPendingOutboxCount();
});
