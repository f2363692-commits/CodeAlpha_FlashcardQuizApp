import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/database/app_database.dart';
import '../../ai_chat/data/ai_chat_repository.dart';
import '../../ai_chat/presentation/widgets/rich_markdown_message.dart';
import '../../knowledge_base/presentation/document_import_actions.dart';
import '../../privacy/data/privacy_consent_service.dart';
import '../../professor/domain/professor_models.dart';
import '../../professor/presentation/professor_mode_controls.dart';
import '../../rag/data/hybrid_rag_engine.dart';
import '../../rag/data/offline_study_responder.dart';

enum _AssistantMode { explain, simplify, answer, compare, summarize }

/// Modern, strictly source-isolated AI Study Assistant workspace:
/// - Each study session (`session_type = 'study_assistant'`) owns its own
///   isolated sources in `conversation_documents` (ZERO `listActiveDocuments()`
///   for session scope!).
/// - Preserves all 5 modes: Explain, Simplify, Ask Material, Compare, Summarize Section.
/// - Persists multi-turn study history with Rich Markdown, Copy, and verified citations.
class AiStudyAssistantTab extends ConsumerStatefulWidget {
  const AiStudyAssistantTab({super.key});

  @override
  ConsumerState<AiStudyAssistantTab> createState() =>
      _AiStudyAssistantTabState();
}

class _AiStudyAssistantTabState extends ConsumerState<AiStudyAssistantTab> {
  final _inputCtrl = TextEditingController();
  _AssistantMode _mode = _AssistantMode.explain;

  String? _activeSessionId;
  List<ChatConversationRecord> _sessions = const <ChatConversationRecord>[];
  List<Document> _sessionDocs = const <Document>[];
  List<ChatMessageRecord> _messages = const <ChatMessageRecord>[];
  ProfessorSessionConfig _professorConfig = const ProfessorSessionConfig();
  ProfessorLearningMemory _learningMemory = const ProfessorLearningMemory();
  ProfessorDocumentProfile _profile = const ProfessorDocumentProfile.empty();
  bool _initializing = true;
  bool _loading = false;
  bool _busySourceAction = false;
  String? _notice;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initSessions();
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _initSessions() async {
    final chatRepo = ref.read(aiChatRepositoryProvider);
    var sessions =
        await chatRepo.listConversations(sessionType: 'study_assistant');
    if (sessions.isEmpty) {
      final newId = await chatRepo.createConversation(
        title: 'Study Session #1',
        selectedDocumentIds: const <String>[],
        sessionType: 'study_assistant',
      );
      sessions =
          await chatRepo.listConversations(sessionType: 'study_assistant');
      _activeSessionId = newId;
    } else {
      _activeSessionId ??= sessions.first.id;
    }
    await _loadActiveSession(sessionsOverride: sessions);
  }

  Future<void> _loadActiveSession({
    List<ChatConversationRecord>? sessionsOverride,
  }) async {
    final chatRepo = ref.read(aiChatRepositoryProvider);
    final profSvc = ref.read(professorModeServiceProvider);
    final sessions = sessionsOverride ??
        await chatRepo.listConversations(sessionType: 'study_assistant');
    final sessionId = _activeSessionId;
    final activeConv = sessionId == null
        ? null
        : sessions.cast<ChatConversationRecord?>().firstWhere(
              (s) => s?.id == sessionId,
              orElse: () => null,
            );
    final docs = sessionId == null
        ? const <Document>[]
        : await chatRepo.listConversationDocuments(sessionId);
    final msgs = sessionId == null
        ? const <ChatMessageRecord>[]
        : await chatRepo.getMessages(sessionId);
    final profile = await profSvc.buildScopedProfile(
      docs.map((d) => d.id).toSet(),
    );
    if (!mounted) return;
    setState(() {
      _sessions = sessions;
      _sessionDocs = docs;
      _messages = msgs;
      _professorConfig =
          activeConv?.professorConfig ?? const ProfessorSessionConfig();
      _learningMemory =
          activeConv?.learningMemory ?? const ProfessorLearningMemory();
      _profile = profile;
      _initializing = false;
    });
  }

  Future<void> _updateProfessorConfig(ProfessorSessionConfig next) async {
    final sessionId = _activeSessionId;
    setState(() => _professorConfig = next);
    if (sessionId != null) {
      await ref
          .read(aiChatRepositoryProvider)
          .updateProfessorConfig(sessionId, next);
    }
  }

  Future<void> _runProfessorQuickAction(
    ProfessorQuickAction action,
    String prompt,
  ) async {
    final nextStyle = switch (action) {
      ProfessorQuickAction.explainMore => ProfessorExplanationStyle.detailed,
      ProfessorQuickAction.simplify => ProfessorExplanationStyle.simplified,
      ProfessorQuickAction.moreExample =>
        ProfessorExplanationStyle.practicalExamples,
      ProfessorQuickAction.compare => ProfessorExplanationStyle.compareConcepts,
      ProfessorQuickAction.stepByStep => ProfessorExplanationStyle.stepByStep,
    };
    await _updateProfessorConfig(
      _professorConfig.copyWith(enabled: true, explanationStyle: nextStyle),
    );
    await _submit(prompt);
  }

  Future<void> _createNewSession() async {
    if (_busySourceAction) return;
    setState(() => _busySourceAction = true);
    try {
      final isAr = Localizations.localeOf(context).languageCode == 'ar';
      final chatRepo = ref.read(aiChatRepositoryProvider);
      final id = await chatRepo.createConversation(
        title: isAr
            ? 'جلسة دراسة #${_sessions.length + 1}'
            : 'Study Session #${_sessions.length + 1}',
        selectedDocumentIds: const <String>[],
        sessionType: 'study_assistant',
      );
      _activeSessionId = id;
      _notice = null;
      _error = null;
      await _loadActiveSession();
    } finally {
      if (mounted) setState(() => _busySourceAction = false);
    }
  }

  Future<void> _importFile() async {
    final sessionId = _activeSessionId;
    if (sessionId == null || _busySourceAction) return;
    setState(() => _busySourceAction = true);
    try {
      final docId = await DocumentImportActions.pickAndImportFile(context, ref);
      if (docId != null) {
        await ref.read(aiChatRepositoryProvider).attachDocument(
              sessionId,
              docId,
              linkSource: 'uploaded',
            );
        await _loadActiveSession();
      }
    } finally {
      if (mounted) setState(() => _busySourceAction = false);
    }
  }

  Future<void> _pasteNotes() async {
    final sessionId = _activeSessionId;
    if (sessionId == null || _busySourceAction) return;
    setState(() => _busySourceAction = true);
    try {
      final docId =
          await DocumentImportActions.showPasteNotesDialog(context, ref);
      if (docId != null) {
        await ref.read(aiChatRepositoryProvider).attachDocument(
              sessionId,
              docId,
              linkSource: 'uploaded',
            );
        await _loadActiveSession();
      }
    } finally {
      if (mounted) setState(() => _busySourceAction = false);
    }
  }

  /// Explicit user-initiated sharing of an existing library document into THIS
  /// study session only.
  Future<void> _shareExistingDoc() async {
    final sessionId = _activeSessionId;
    if (sessionId == null || _busySourceAction) return;
    setState(() => _busySourceAction = true);
    try {
      final isAr = Localizations.localeOf(context).languageCode == 'ar';
      final libraryDocs =
          await ref.read(documentKnowledgeRepositoryProvider).listActiveDocuments();
      final attachedIds = _sessionDocs.map((d) => d.id).toSet();
      final available =
          libraryDocs.where((d) => !attachedIds.contains(d.id)).toList();
      if (!mounted) return;
      if (available.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isAr
                  ? 'لا توجد مستندات إضافية غير مرتبطة في المكتبة.'
                  : 'No additional unlinked documents in your library.',
            ),
          ),
        );
        return;
      }
      final picked = await showModalBottomSheet<Document>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: available.length,
            itemBuilder: (_, i) {
              final d = available[i];
              return ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(d.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '${d.fileExt.toUpperCase()} • ${DocumentImportActions.localizedExtractionStatus(d.extractionStatus, isAr)}',
                ),
                onTap: () => Navigator.of(ctx).pop(d),
              );
            },
          ),
        ),
      );
      if (picked != null) {
        await ref.read(aiChatRepositoryProvider).attachDocument(
              sessionId,
              picked.id,
              linkSource: 'explicit_share',
            );
        if (mounted &&
            DocumentImportActions.isPdfNeedingOcr(
              picked.fileExt,
              picked.extractionStatus,
            )) {
          await DocumentImportActions.recoverPendingPdfOcrForDocuments(
            context: context,
            ref: ref,
            documentIds: <String>[picked.id],
          );
        }
        await _loadActiveSession();
      }
    } finally {
      if (mounted) setState(() => _busySourceAction = false);
    }
  }

  Future<GroundedRagResponse> _runSummarizeSection({
    required dynamic svc,
    required List<Document> docs,
    required String query,
    required Set<String> docIds,
    required bool isAr,
  }) async {
    if (docs.isNotEmpty) {
      final db = ref.read(appDatabaseProvider);
      final sections = await (db.select(db.documentSections)
            ..where((s) => s.documentId.isIn(docIds.toList())))
          .get();
      if (sections.isNotEmpty) {
        final q = query.toLowerCase();
        final matched = sections.firstWhere(
          (s) => s.heading.toLowerCase().contains(q),
          orElse: () => sections.first,
        );
        return svc.summarizeSection(
          documentId: matched.documentId,
          sectionId: matched.id,
        ) as Future<GroundedRagResponse>;
      }
    }
    return svc.explainTopic(
      topic: isAr ? 'لخّص: $query' : 'Summarize: $query',
      documentIds: docIds,
      allowOpenEnded: true,
    ) as Future<GroundedRagResponse>;
  }

  Future<void> _submit([String? preset]) async {
    final sessionId = _activeSessionId;
    final text = (preset ?? _inputCtrl.text).trim();
    if (sessionId == null || text.isEmpty || _loading) return;
    if (preset == null) _inputCtrl.clear();

    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final docs = _sessionDocs;
    final docIds = docs.map((d) => d.id).toSet();

    setState(() {
      _loading = true;
      _error = null;
      _notice = null;
    });

    try {
      final consent = ref.read(privacyConsentServiceProvider);
      final missing = <ConsentScope>[
        if (!await consent.isScopeActive(ConsentScope.aiProcessing))
          ConsentScope.aiProcessing,
        if (!await consent.isScopeActive(ConsentScope.externalProviderSharing))
          ConsentScope.externalProviderSharing,
        if (!await consent.isScopeActive(
          ConsentScope.googleAiStudioFreeTierDisclosure,
        ))
          ConsentScope.googleAiStudioFreeTierDisclosure,
      ];
      if (missing.isNotEmpty) {
        if (!mounted) return;
        final accepted = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(
              isAr
                  ? 'موافقة الخصوصية (الوضع المجاني)'
                  : 'Privacy Consent (FREE_ONLY_MODE)',
            ),
            content: Text(
              isAr
                  ? 'يتطلب مساعد الدراسة السحابي موافقتك الصريحة على إرسال سؤالك عبر بوابة الذكاء الاصطناعي المجانية فقط (Google AI Studio Free Tier).'
                  : 'Cloud Study Assistant requires your explicit consent to send your query through the FREE_ONLY_MODE gateway (Google AI Studio Free Tier).',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(isAr ? 'إلغاء' : 'Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(isAr ? 'أوافق' : 'I Consent'),
              ),
            ],
          ),
        );
        if (accepted != true) {
          if (mounted) setState(() => _loading = false);
          return;
        }
        for (final scope in missing) {
          await consent.grantConsent(scope);
        }
      }

      if (mounted && docIds.isNotEmpty) {
        final recovered =
            await DocumentImportActions.recoverPendingPdfOcrForDocuments(
          context: context,
          ref: ref,
          documentIds: docIds,
        );
        if (recovered && mounted) {
          await _loadActiveSession();
        }
      }

      final svc = ref.read(aiStudyAssistantServiceProvider);
      if (_professorConfig.enabled) {
        final historyPayload = _messages
            .where((m) => m.role == 'user' || m.role == 'assistant')
            .map((m) => <String, String>{'role': m.role, 'content': m.content})
            .toList();
        final profRes = await svc.askProfessorSession(
          query: text,
          documentIds: docIds,
          config: _professorConfig,
          memory: _learningMemory,
          conversationHistory: historyPayload,
          isArabicUi: isAr,
        );
        await ref.read(aiChatRepositoryProvider).saveStudyTurn(
              conversationId: sessionId,
              userText: text,
              response: profRes.response,
              updatedMemory: profRes.updatedMemory,
            );
        if (mounted && profRes.usedOfflineFallback) {
          setState(() {
            _notice = isAr
                ? 'وضع الأستاذ الأكاديمي المحلي (Offline) — مستند بدقة إلى مصادر هذه الجلسة فقط.'
                : 'Offline Professor Mode — grounded strictly in this session’s sources.';
          });
        }
        await _loadActiveSession();
        return;
      }

      final res = switch (_mode) {
        _AssistantMode.explain => await svc.explainTopic(
            topic: text,
            documentIds: docIds,
            allowOpenEnded: true,
          ),
        _AssistantMode.simplify => await svc.simplifyConcept(
            concept: text,
            documentIds: docIds,
            allowOpenEnded: true,
          ),
        _AssistantMode.answer => await svc.answerFromMaterial(
            question: text,
            documentIds: docIds,
            allowOpenEnded: true,
          ),
        _AssistantMode.compare => await svc.compareConcepts(
            conceptA: text,
            conceptB: text,
            documentIds: docIds,
            allowOpenEnded: true,
          ),
        _AssistantMode.summarize => await _runSummarizeSection(
            svc: svc,
            docs: docs,
            query: text,
            docIds: docIds,
            isAr: isAr,
          ),
      };

      await ref.read(aiChatRepositoryProvider).saveStudyTurn(
            conversationId: sessionId,
            userText: text,
            response: res,
          );
      await _loadActiveSession();
    } catch (e) {
      debugPrint('AiStudyAssistantTab cloud fallback: $e');
      if (docs.isEmpty) {
        if (mounted) {
          setState(() {
            _error = isAr
                ? 'تعذر الاتصال ببوابة الذكاء الاصطناعي السحابية المجانية حاليًا. ارفع ملفًا أو الصق نصًا لهذه الجلسة للتحليل المحلي الفوري.'
                : 'Cloud AI gateway is currently unreachable. Attach a file or paste notes to this session for instant offline analysis.';
          });
        }
        return;
      }
      if (_professorConfig.enabled) {
        final profSvc = ref.read(professorModeServiceProvider);
        final historyPayload = _messages
            .where((m) => m.role == 'user' || m.role == 'assistant')
            .map((m) => <String, String>{'role': m.role, 'content': m.content})
            .toList();
        final profRes = await profSvc.askProfessor(
          query: text,
          documentIds: docIds,
          config: _professorConfig,
          memory: _learningMemory,
          conversationHistory: historyPayload,
          isArabicUi: isAr,
          offlineOnly: true,
        );
        await ref.read(aiChatRepositoryProvider).saveStudyTurn(
              conversationId: sessionId,
              userText: text,
              response: profRes.response,
              updatedMemory: profRes.updatedMemory,
            );
        if (!mounted) return;
        setState(() {
          _notice = isAr
              ? 'وضع الأستاذ الأكاديمي المحلي (Offline NLP) — مستخرج من مصادر هذه الجلسة فقط.'
              : 'Offline Professor Mode — grounded strictly in this session’s sources.';
        });
        await _loadActiveSession();
        return;
      }
      final rag = ref.read(hybridRagEngineProvider);
      final chunks = await rag.retrieve(
        query: text,
        documentIds: docIds,
        topK: 4,
      );
      final reply = OfflineStudyResponder.buildReply(
        query: text,
        chunks: chunks,
        isArabicUi: isAr,
        mode: _mode.name,
      );
      await ref.read(aiChatRepositoryProvider).saveStudyTurn(
            conversationId: sessionId,
            userText: text,
            response: reply.response,
          );
      if (!mounted) return;
      setState(() {
        _notice = isAr
            ? 'وضع الشرح المحلي الذكي (Offline NLP) — مستخرج من مصادر هذه الجلسة فقط.'
            : 'Offline Smart Study Mode — grounded strictly in this session’s sources.';
      });
      await _loadActiveSession();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'مساعد الدراسة الذكي' : 'AI Study Assistant'),
        actions: [
          if (_sessions.length > 1)
            PopupMenuButton<String>(
              tooltip: isAr ? 'تبديل الجلسة' : 'Switch Session',
              icon: const Icon(Icons.history),
              onSelected: (id) async {
                _activeSessionId = id;
                _notice = null;
                _error = null;
                await _loadActiveSession();
              },
              itemBuilder: (_) => _sessions
                  .map(
                    (s) => PopupMenuItem<String>(
                      value: s.id,
                      child: Row(
                        children: [
                          Icon(
                            s.id == _activeSessionId
                                ? Icons.check_circle
                                : Icons.school_outlined,
                            size: 16,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              s.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
          IconButton(
            tooltip: isAr ? 'جلسة دراسة جديدة' : 'New Study Session',
            onPressed: _createNewSession,
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
      body: _initializing
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                // Isolated session sources panel
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer.withValues(alpha: 0.42),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.school_outlined, color: scheme.primary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isAr
                                  ? 'مصادر هذه الجلسة: ${_sessionDocs.length}'
                                  : 'Session Sources: ${_sessionDocs.length}',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: _importFile,
                            icon: const Icon(Icons.upload_file_outlined, size: 16),
                            label: Text(isAr ? 'رفع ملف' : 'Upload'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _pasteNotes,
                            icon: const Icon(Icons.note_add_outlined, size: 16),
                            label: Text(isAr ? 'لصق نص' : 'Paste'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _shareExistingDoc,
                            icon: const Icon(Icons.library_books_outlined, size: 16),
                            label: Text(isAr ? 'من المكتبة' : 'Library'),
                          ),
                        ],
                      ),
                      if (_sessionDocs.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _sessionDocs
                              .map(
                                (doc) => InputChip(
                                  avatar: const Icon(
                                    Icons.description_outlined,
                                    size: 16,
                                  ),
                                  label: ConstrainedBox(
                                    constraints: const BoxConstraints(maxWidth: 160),
                                    child: Text(
                                      doc.title,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  onDeleted: () async {
                                    final sid = _activeSessionId;
                                    if (sid == null) return;
                                    await ref
                                        .read(aiChatRepositoryProvider)
                                        .detachDocument(sid, doc.id);
                                    await _loadActiveSession();
                                  },
                                ),
                              )
                              .toList(),
                        ),
                        if (ref.read(pdfPageRasterizerProvider).isAvailable &&
                            _sessionDocs.any(
                              (d) => DocumentImportActions.isPdfNeedingOcr(
                                d.fileExt,
                                d.extractionStatus,
                              ),
                            )) ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _loading || _busySourceAction
                                ? null
                                : () async {
                                    final ok = await DocumentImportActions
                                        .recoverPendingPdfOcrForDocuments(
                                      context: context,
                                      ref: ref,
                                      documentIds:
                                          _sessionDocs.map((d) => d.id),
                                    );
                                    if (ok && mounted) {
                                      await _loadActiveSession();
                                    }
                                  },
                            icon: const Icon(
                              Icons.document_scanner_outlined,
                              size: 16,
                            ),
                            label: Text(
                              isAr
                                  ? 'تشغيل OCR للصفحات الممسوحة'
                                  : 'Run OCR on Scanned PDF',
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                ProfessorModeControlBar(
                  config: _professorConfig,
                  sourceCount: _sessionDocs.length,
                  profile: _profile,
                  memory: _learningMemory,
                  onConfigChanged: _updateProfessorConfig,
                ),
                const SizedBox(height: 12),
                // All 5 Study Modes preserved
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text(isAr ? 'شرح موضوع' : 'Explain'),
                      selected: _mode == _AssistantMode.explain,
                      onSelected: (_) =>
                          setState(() => _mode = _AssistantMode.explain),
                    ),
                    ChoiceChip(
                      label: Text(isAr ? 'تبسيط' : 'Simplify'),
                      selected: _mode == _AssistantMode.simplify,
                      onSelected: (_) =>
                          setState(() => _mode = _AssistantMode.simplify),
                    ),
                    ChoiceChip(
                      label: Text(isAr ? 'سؤال من المادة' : 'Ask Material'),
                      selected: _mode == _AssistantMode.answer,
                      onSelected: (_) =>
                          setState(() => _mode = _AssistantMode.answer),
                    ),
                    ChoiceChip(
                      label: Text(isAr ? 'مقارنة' : 'Compare'),
                      selected: _mode == _AssistantMode.compare,
                      onSelected: (_) =>
                          setState(() => _mode = _AssistantMode.compare),
                    ),
                    ChoiceChip(
                      label: Text(isAr ? 'تلخيص قسم' : 'Summarize Section'),
                      selected: _mode == _AssistantMode.summarize,
                      onSelected: (_) =>
                          setState(() => _mode = _AssistantMode.summarize),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _inputCtrl,
                  minLines: 2,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: isAr
                        ? 'اكتب سؤالك أو الموضوع بالعربية أو الإنجليزية'
                        : 'Enter your topic or question (Arabic or English)',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _loading ? null : () => _submit(),
                  icon: _loading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome),
                  label: Text(isAr ? 'اشرح وحلّل من المصادر' : 'Analyze & Explain'),
                ),
                if (_notice != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: scheme.secondaryContainer.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(_notice!),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _error!,
                      style: TextStyle(color: scheme.onErrorContainer),
                    ),
                  ),
                ],
                if (_messages.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  for (final m in _messages)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: m.role == 'user'
                            ? scheme.primaryContainer.withValues(alpha: 0.6)
                            : scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (m.role == 'user')
                            Directionality(
                              textDirection:
                                  RichMarkdownMessage.detectTextDirection(
                                m.content,
                                fallback: Directionality.of(context),
                              ),
                              child: SelectableText(
                                m.content,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            )
                          else ...[
                            RichMarkdownMessage(markdown: m.content),
                            ProfessorVerifiedCitationsBlock(
                              citations: m.citations,
                            ),
                            if (_professorConfig.enabled &&
                                m == _messages.last) ...[
                              const SizedBox(height: 8),
                              ProfessorQuickActionBar(
                                topicHint: _learningMemory.currentTopic,
                                disabled: _loading,
                                onActionTap: _runProfessorQuickAction,
                              ),
                            ],
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: IconButton(
                                tooltip: isAr ? 'نسخ' : 'Copy',
                                visualDensity: VisualDensity.compact,
                                iconSize: 16,
                                onPressed: () async {
                                  await Clipboard.setData(
                                    ClipboardData(text: m.content),
                                  );
                                },
                                icon: const Icon(Icons.copy_outlined),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ],
            ),
    );
  }
}
