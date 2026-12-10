import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/database/app_database.dart';
import '../../knowledge_base/presentation/document_import_actions.dart';
import '../../privacy/data/privacy_consent_service.dart';
import '../../professor/domain/professor_models.dart';
import '../../professor/presentation/professor_mode_controls.dart';
import '../../rag/data/hybrid_rag_engine.dart';
import '../../rag/data/offline_study_responder.dart';
import '../data/ai_chat_repository.dart';
import 'widgets/rich_markdown_message.dart';

/// Modern, strictly source-isolated AI Chat conversation screen:
/// - NEVER auto-links global documents.
/// - Displays conversation-specific Source Chips (Preview & Detach).
/// - Attachment menu: Upload File, Paste Notes, or Explicitly Share Existing Doc.
/// - Rich Markdown (headings, bold/italic, lists, tables, code blocks with Copy).
/// - Copy response, Regenerate last response, Stop generation, Typing indicator,
///   Smart Auto-Scroll, and full RTL/LTR + Dark/Light + small-screen safety.
class AiChatConversationScreen extends ConsumerStatefulWidget {
  const AiChatConversationScreen({
    super.key,
    required this.conversation,
  });

  final ChatConversationRecord conversation;

  @override
  ConsumerState<AiChatConversationScreen> createState() =>
      _AiChatConversationScreenState();
}

class _AiChatConversationScreenState
    extends ConsumerState<AiChatConversationScreen> {
  final _msgCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  late String _title;
  late ProfessorSessionConfig _professorConfig;
  late ProfessorLearningMemory _learningMemory;
  ProfessorDocumentProfile _profile = const ProfessorDocumentProfile.empty();
  List<ChatMessageRecord> _messages = const <ChatMessageRecord>[];
  List<Document> _attachedDocs = const <Document>[];
  List<String> _followUps = const <String>[];
  bool _loading = true;
  bool _sending = false;
  bool _offlineModeActive = false;
  bool _showScrollToBottom = false;
  int _generationToken = 0;

  @override
  void initState() {
    super.initState();
    _title = widget.conversation.title;
    _professorConfig = widget.conversation.professorConfig;
    _learningMemory = widget.conversation.learningMemory;
    _scrollCtrl.addListener(_onScroll);
    _loadState();
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final distFromBottom =
        _scrollCtrl.position.maxScrollExtent - _scrollCtrl.offset;
    final shouldShow = distFromBottom > 180;
    if (shouldShow != _showScrollToBottom && mounted) {
      setState(() => _showScrollToBottom = shouldShow);
    }
  }

  bool _isNearBottom() {
    if (!_scrollCtrl.hasClients) return true;
    return (_scrollCtrl.position.maxScrollExtent - _scrollCtrl.offset) < 160;
  }

  void _scrollToBottom({bool force = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      if (force || _isNearBottom()) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _loadState() async {
    final chatRepo = ref.read(aiChatRepositoryProvider);
    final profSvc = ref.read(professorModeServiceProvider);
    final conv = await chatRepo.getConversation(widget.conversation.id);
    final docs = await chatRepo.listConversationDocuments(widget.conversation.id);
    final msgs = await chatRepo.getMessages(widget.conversation.id);
    final profile = await profSvc.buildScopedProfile(
      docs.map((d) => d.id).toSet(),
    );
    if (!mounted) return;
    setState(() {
      if (conv != null) {
        _title = conv.title;
        _professorConfig = conv.professorConfig;
        _learningMemory = conv.learningMemory;
      }
      _attachedDocs = docs;
      _messages = msgs;
      _profile = profile;
      _loading = false;
    });
    _scrollToBottom(force: true);
  }

  Future<void> _updateProfessorConfig(ProfessorSessionConfig next) async {
    setState(() => _professorConfig = next);
    await ref
        .read(aiChatRepositoryProvider)
        .updateProfessorConfig(widget.conversation.id, next);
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
    await _send(prompt);
  }

  Future<bool> _ensureCloudConsent(bool isAr) async {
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
    if (missing.isEmpty) return true;
    if (!mounted) return false;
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
              ? 'تتطلب المحادثة السحابية موافقتك الصريحة على إرسال رسالتك عبر بوابة الذكاء الاصطناعي المجانية فقط (Google AI Studio Free Tier).'
              : 'Cloud AI Chat requires your explicit consent to send your message through the FREE_ONLY_MODE gateway (Google AI Studio Free Tier).',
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
    if (accepted != true) return false;
    for (final scope in missing) {
      await consent.grantConsent(scope);
    }
    return true;
  }

  void _stopGeneration() {
    setState(() {
      _generationToken++;
      _sending = false;
    });
  }

  Future<void> _send([
    String? presetText,
    bool skipPersistingUserMessage = false,
  ]) async {
    final text = (presetText ?? _msgCtrl.text).trim();
    if (text.isEmpty || _sending) return;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    if (presetText == null) _msgCtrl.clear();

    final myToken = ++_generationToken;
    setState(() => _sending = true);
    _scrollToBottom(force: true);

    final chatRepo = ref.read(aiChatRepositoryProvider);
    try {
      final granted = await _ensureCloudConsent(isAr);
      if (!granted || _generationToken != myToken) {
        if (mounted && _generationToken == myToken) {
          setState(() => _sending = false);
        }
        return;
      }

      if (mounted && _attachedDocs.isNotEmpty) {
        final recovered =
            await DocumentImportActions.recoverPendingPdfOcrForDocuments(
          context: context,
          ref: ref,
          documentIds: _attachedDocs.map((d) => d.id),
        );
        if (recovered && mounted) {
          await _loadState();
        }
      }

      await chatRepo.sendMessage(
        conversationId: widget.conversation.id,
        userText: text,
        allowOpenEndedChat: true,
        skipPersistingUserMessage: skipPersistingUserMessage,
        isArabicUi: isAr,
      );
      if (!mounted || _generationToken != myToken) return;
      setState(() => _offlineModeActive = false);
      await _loadState();
    } catch (e) {
      debugPrint('AiChatConversationScreen cloud fallback: $e');
      if (!mounted || _generationToken != myToken) return;

      // Offline fallback strictly scoped to THIS conversation's documents only.
      final scopedIds = _attachedDocs.map((d) => d.id).toSet();
      if (_professorConfig.enabled) {
        final profSvc = ref.read(professorModeServiceProvider);
        final historyPayload = _messages
            .where((m) => m.role == 'user' || m.role == 'assistant')
            .map((m) => <String, String>{'role': m.role, 'content': m.content})
            .toList();
        final profRes = await profSvc.askProfessor(
          query: text,
          documentIds: scopedIds,
          config: _professorConfig,
          memory: _learningMemory,
          conversationHistory: historyPayload,
          isArabicUi: isAr,
          offlineOnly: true,
        );
        await chatRepo.saveOfflineAssistantReply(
          conversationId: widget.conversation.id,
          response: profRes.response,
          updatedMemory: profRes.updatedMemory,
        );
        if (!mounted || _generationToken != myToken) return;
        setState(() {
          _offlineModeActive = true;
          _followUps = profRes.followUpPrompts;
        });
        await _loadState();
        return;
      }

      final rag = ref.read(hybridRagEngineProvider);
      final chunks = scopedIds.isEmpty
          ? const <RagRetrievedChunk>[]
          : await rag.retrieve(
              query: text,
              documentIds: scopedIds,
              topK: 4,
            );
      final OfflineStudyReply reply;
      if (scopedIds.isEmpty) {
        final msg = isAr
            ? 'تعذر الاتصال ببوابة الذكاء الاصطناعي السحابية المجانية حاليًا. يمكنك إرفاق ملف أو لصق نص دراسي لهذه المحادثة للعمل في الوضع المحلي.'
            : 'Free cloud AI gateway is currently unreachable. Attach a file or paste notes to this conversation to work offline locally.';
        reply = OfflineStudyReply(
          response: GroundedRagResponse(
            answer: msg,
            citations: const <RagCitation>[],
            abstained: false,
            retrievedChunks: const <RagRetrievedChunk>[],
          ),
          keyTerms: const <String>[],
          followUpPrompts: const <String>[],
        );
      } else {
        reply = OfflineStudyResponder.buildReply(
          query: text,
          chunks: chunks,
          isArabicUi: isAr,
          mode: 'chat',
        );
      }
      await chatRepo.saveOfflineAssistantReply(
        conversationId: widget.conversation.id,
        response: reply.response,
      );
      if (!mounted || _generationToken != myToken) return;
      setState(() {
        _offlineModeActive = true;
        _followUps = reply.followUpPrompts;
      });
      await _loadState();
    } finally {
      if (mounted && _generationToken == myToken) {
        setState(() => _sending = false);
      }
    }
  }

  Future<void> _regenerateLast() async {
    if (_sending || _messages.isEmpty) return;
    final lastUser = _messages.lastWhere(
      (m) => m.role == 'user',
      orElse: () => _messages.first,
    );
    if (lastUser.role != 'user') return;
    await ref
        .read(aiChatRepositoryProvider)
        .deleteLastAssistantMessage(widget.conversation.id);
    await _loadState();
    await _send(lastUser.content, true);
  }

  Future<void> _showAttachmentMenu() async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.upload_file_outlined),
              title: Text(isAr ? 'رفع ملف (PDF, DOCX, صورة, صوت)' : 'Upload File (PDF, DOCX, Image, Audio)'),
              subtitle: Text(
                isAr ? 'يرتبط بهذه المحادثة فقط' : 'Scoped only to this conversation',
              ),
              onTap: () => Navigator.of(ctx).pop('upload'),
            ),
            ListTile(
              leading: const Icon(Icons.note_add_outlined),
              title: Text(isAr ? 'لصق نص دراسي' : 'Paste Study Notes'),
              subtitle: Text(
                isAr ? 'يرتبط بهذه المحادثة فقط' : 'Scoped only to this conversation',
              ),
              onTap: () => Navigator.of(ctx).pop('paste'),
            ),
            ListTile(
              leading: const Icon(Icons.library_books_outlined),
              title: Text(isAr ? 'مشاركة مستند موجود صراحةً' : 'Explicitly Attach Existing Document'),
              subtitle: Text(
                isAr ? 'اختر من مكتبتك المحلية' : 'Pick from your local Knowledge Base',
              ),
              onTap: () => Navigator.of(ctx).pop('share'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;

    final chatRepo = ref.read(aiChatRepositoryProvider);
    if (choice == 'upload') {
      final docId = await DocumentImportActions.pickAndImportFile(context, ref);
      if (docId != null) {
        await chatRepo.attachDocument(
          widget.conversation.id,
          docId,
          linkSource: 'uploaded',
        );
        await _loadState();
      }
    } else if (choice == 'paste') {
      final docId =
          await DocumentImportActions.showPasteNotesDialog(context, ref);
      if (docId != null) {
        await chatRepo.attachDocument(
          widget.conversation.id,
          docId,
          linkSource: 'uploaded',
        );
        await _loadState();
      }
    } else if (choice == 'share') {
      await _showExplicitSharePicker();
    }
  }

  /// Explicit user-initiated sharing of an existing library document into this
  /// conversation ONLY. Never runs automatically.
  Future<void> _showExplicitSharePicker() async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final docRepo = ref.read(documentKnowledgeRepositoryProvider);
    final libraryDocs = await docRepo.listActiveDocuments();
    final alreadyIds = _attachedDocs.map((d) => d.id).toSet();
    final available = libraryDocs.where((d) => !alreadyIds.contains(d.id)).toList();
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
              subtitle: Text('${d.fileExt.toUpperCase()} • ${d.extractionStatus}'),
              onTap: () => Navigator.of(ctx).pop(d),
            );
          },
        ),
      ),
    );
    if (picked != null) {
      await ref.read(aiChatRepositoryProvider).attachDocument(
            widget.conversation.id,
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
      await _loadState();
    }
  }

  Future<void> _previewSource(Document doc) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final chunks =
        await ref.read(documentKnowledgeRepositoryProvider).getChunks(doc.id);
    if (!mounted) return;
    final previewText = chunks.isEmpty
        ? (isAr ? 'لا يوجد نص مستخرج بعد.' : 'No extracted text yet.')
        : chunks.take(2).map((c) => c.rawText).join('\n\n');

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.description_outlined),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      doc.title,
                      style: Theme.of(ctx).textTheme.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${doc.fileExt.toUpperCase()} • ${DocumentImportActions.localizedExtractionStatus(doc.extractionStatus, isAr)} • ${chunks.length} ${isAr ? "مقاطع" : "chunks"}',
                style: Theme.of(ctx).textTheme.labelSmall,
              ),
              const Divider(height: 20),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: SingleChildScrollView(
                  child: SelectableText(previewText),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (DocumentImportActions.isPdfNeedingOcr(
                        doc.fileExt,
                        doc.extractionStatus,
                      ) &&
                      ref.read(pdfPageRasterizerProvider).isAvailable)
                    OutlinedButton.icon(
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        final ok = await DocumentImportActions.runPdfOcrRecovery(
                          context: context,
                          ref: ref,
                          documentId: doc.id,
                          pdfPath: doc.localPath,
                        );
                        if (ok && mounted) {
                          await _loadState();
                        }
                      },
                      icon: const Icon(Icons.document_scanner_outlined),
                      label: Text(isAr ? 'تشغيل OCR' : 'Run OCR'),
                    ),
                  TextButton.icon(
                    onPressed: () async {
                      Navigator.of(ctx).pop();
                      await ref
                          .read(aiChatRepositoryProvider)
                          .detachDocument(widget.conversation.id, doc.id);
                      await _loadState();
                    },
                    icon: const Icon(Icons.link_off),
                    label: Text(
                      isAr ? 'إزالة من هذه المحادثة' : 'Remove from chat',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _renameConversation() async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final ctrl = TextEditingController(text: _title);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'إعادة تسمية المحادثة' : 'Rename Conversation'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            labelText: isAr ? 'العنوان' : 'Title',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text(isAr ? 'حفظ' : 'Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (updated != null && updated.isNotEmpty) {
      await ref
          .read(aiChatRepositoryProvider)
          .renameConversation(widget.conversation.id, updated);
      if (mounted) setState(() => _title = updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final scheme = Theme.of(context).colorScheme;

    final starterPrompts = _attachedDocs.isNotEmpty
        ? (isAr
            ? const <String>[
                'لخّص المصادر المرتبطة',
                'اشرح أهم المفاهيم',
                'ما أهم النقاط الرئيسية؟',
              ]
            : const <String>[
                'Summarize linked sources',
                'Explain the key concepts',
                'What are the key points?',
              ])
        : (isAr
            ? const <String>[
                'اشرح التكرار المتباعد ببساطة',
                'كيف أذاكر بفعالية قبل الاختبار؟',
                'أعطني مثالًا عمليًا في جدول',
              ]
            : const <String>[
                'Explain spaced repetition simply',
                'How do I study effectively for exams?',
                'Give me a practical comparison table',
              ]);

    return Scaffold(
      appBar: AppBar(
        title: InkWell(
          onTap: _renameConversation,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                _attachedDocs.isEmpty
                    ? (isAr
                        ? 'محادثة عامة (بدون مصادر) • FREE_ONLY_MODE'
                        : 'General chat (no sources) • FREE_ONLY_MODE')
                    : '${_attachedDocs.length} ${isAr ? "مصادر لهذه المحادثة" : "chat sources"} • ${_offlineModeActive ? (isAr ? "وضع محلي" : "Offline") : "FREE_ONLY_MODE"}',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: isAr ? 'إعادة تسمية' : 'Rename',
            onPressed: _renameConversation,
            icon: const Icon(Icons.edit_outlined, size: 20),
          ),
          IconButton(
            tooltip: isAr ? 'إرفاق مصدر' : 'Attach Source',
            onPressed: _showAttachmentMenu,
            icon: const Icon(Icons.attach_file_outlined),
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              if (_attachedDocs.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    border: Border(
                      bottom: BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.4),
                      ),
                    ),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _attachedDocs
                          .map(
                            (doc) => Padding(
                              padding: const EdgeInsetsDirectional.only(end: 8),
                              child: InputChip(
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
                                onPressed: () => _previewSource(doc),
                                onDeleted: () async {
                                  await ref
                                      .read(aiChatRepositoryProvider)
                                      .detachDocument(
                                        widget.conversation.id,
                                        doc.id,
                                      );
                                  await _loadState();
                                },
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                child: ProfessorModeControlBar(
                  compact: true,
                  config: _professorConfig,
                  sourceCount: _attachedDocs.length,
                  profile: _profile,
                  memory: _learningMemory,
                  onConfigChanged: _updateProfessorConfig,
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _messages.isEmpty && !_sending
                        ? ListView(
                            padding: const EdgeInsets.all(20),
                            children: [
                              Container(
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: scheme.primaryContainer
                                      .withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Column(
                                  children: [
                                    Icon(
                                      Icons.auto_awesome,
                                      size: 36,
                                      color: scheme.primary,
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      _attachedDocs.isEmpty
                                          ? (isAr
                                              ? 'اسأل أي سؤال أو أرفق مصادر لهذه المحادثة'
                                              : 'Ask anything or attach sources to this chat')
                                          : (isAr
                                              ? 'ناقش مصادر هذه المحادثة بدقة'
                                              : 'Discuss this conversation’s sources'),
                                      style: Theme.of(context).textTheme.titleMedium,
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      isAr
                                          ? 'مصادر كل محادثة معزولة تمامًا ولن تتداخل مع المحادثات الأخرى.'
                                          : 'Sources in this chat are strictly isolated from all other conversations.',
                                      textAlign: TextAlign.center,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: starterPrompts
                                    .map(
                                      (p) => ActionChip(
                                        label: Text(p),
                                        onPressed: _sending ? null : () => _send(p),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ],
                          )
                        : ListView.builder(
                            controller: _scrollCtrl,
                            padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
                            itemCount: _messages.length + (_sending ? 1 : 0),
                            itemBuilder: (context, idx) {
                              if (_sending && idx == _messages.length) {
                                return _TypingIndicatorBubble(isAr: isAr);
                              }
                              final m = _messages[idx];
                              final isLastAssistant = m.role == 'assistant' &&
                                  idx == _messages.length - 1;
                              return _ModernMessageBubble(
                                isUser: m.role == 'user',
                                content: m.content,
                                citations: m.citations,
                                abstained: m.abstained,
                                showProfessorActions:
                                    _professorConfig.enabled &&
                                    isLastAssistant &&
                                    !_sending,
                                topicHint: _learningMemory.currentTopic,
                                onProfessorAction: _runProfessorQuickAction,
                                onRegenerate: isLastAssistant && !_sending
                                    ? _regenerateLast
                                    : null,
                              );
                            },
                          ),
              ),
              if (_followUps.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _followUps
                          .map(
                            (f) => Padding(
                              padding: const EdgeInsetsDirectional.only(end: 8),
                              child: ActionChip(
                                label: Text(f),
                                onPressed: _sending ? null : () => _send(f),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ),
              SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    border: Border(
                      top: BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.4),
                      ),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      IconButton(
                        tooltip: isAr ? 'إرفاق مصدر' : 'Attach source',
                        onPressed: _sending ? null : _showAttachmentMenu,
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _msgCtrl,
                          minLines: 1,
                          maxLines: 5,
                          textInputAction: TextInputAction.newline,
                          decoration: InputDecoration(
                            hintText: isAr
                                ? 'اكتب رسالتك هنا...'
                                : 'Message AI Chat...',
                            filled: true,
                            fillColor: scheme.surfaceContainerLow,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(22),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (_sending)
                        IconButton.filled(
                          tooltip: isAr ? 'إيقاف التوليد' : 'Stop generation',
                          style: IconButton.styleFrom(
                            backgroundColor: scheme.errorContainer,
                            foregroundColor: scheme.onErrorContainer,
                          ),
                          onPressed: _stopGeneration,
                          icon: const Icon(Icons.stop_rounded),
                        )
                      else
                        IconButton.filled(
                          tooltip: isAr ? 'إرسال' : 'Send',
                          onPressed: () => _send(),
                          icon: const Icon(Icons.arrow_upward_rounded),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (_showScrollToBottom)
            PositionedDirectional(
              end: 16,
              bottom: 84,
              child: FloatingActionButton.small(
                onPressed: () => _scrollToBottom(force: true),
                child: const Icon(Icons.arrow_downward_rounded),
              ),
            ),
        ],
      ),
    );
  }
}

class _TypingIndicatorBubble extends StatelessWidget {
  const _TypingIndicatorBubble({required this.isAr});

  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(
              isAr ? 'جارٍ صياغة الإجابة...' : 'Thinking...',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _ModernMessageBubble extends StatelessWidget {
  const _ModernMessageBubble({
    required this.isUser,
    required this.content,
    required this.citations,
    required this.abstained,
    this.showProfessorActions = false,
    this.topicHint = '',
    this.onProfessorAction,
    this.onRegenerate,
  });

  final bool isUser;
  final String content;
  final List<RagCitation> citations;
  final bool abstained;
  final bool showProfessorActions;
  final String topicHint;
  final void Function(ProfessorQuickAction action, String prompt)?
      onProfessorAction;
  final VoidCallback? onRegenerate;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final maxBubbleWidth = MediaQuery.sizeOf(context).width * (isUser ? 0.80 : 0.92);

    return Align(
      alignment: isUser
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(14),
        constraints: BoxConstraints(maxWidth: maxBubbleWidth),
        decoration: BoxDecoration(
          color: isUser
              ? scheme.primaryContainer
              : abstained
                  ? scheme.errorContainer.withValues(alpha: 0.45)
                  : scheme.surfaceContainerHigh,
          borderRadius: BorderRadiusDirectional.only(
            topStart: const Radius.circular(18),
            topEnd: const Radius.circular(18),
            bottomStart: Radius.circular(isUser ? 18 : 4),
            bottomEnd: Radius.circular(isUser ? 4 : 18),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isUser)
              Directionality(
                textDirection: RichMarkdownMessage.detectTextDirection(
                  content,
                  fallback: Directionality.of(context),
                ),
                child: SelectableText(
                  content,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onPrimaryContainer,
                      ),
                ),
              )
            else
              RichMarkdownMessage(markdown: content),
            ProfessorVerifiedCitationsBlock(citations: citations),
            if (!isUser && showProfessorActions && onProfessorAction != null) ...[
              const SizedBox(height: 8),
              ProfessorQuickActionBar(
                topicHint: topicHint,
                disabled: false,
                onActionTap: onProfessorAction!,
              ),
            ],
            if (!isUser) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: isAr ? 'نسخ الإجابة' : 'Copy response',
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: content));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            duration: const Duration(seconds: 1),
                            content: Text(isAr ? 'تم نسخ الإجابة' : 'Copied'),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_outlined),
                  ),
                  if (onRegenerate != null)
                    IconButton(
                      tooltip: isAr ? 'إعادة التوليد' : 'Regenerate',
                      visualDensity: VisualDensity.compact,
                      iconSize: 16,
                      onPressed: onRegenerate,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
