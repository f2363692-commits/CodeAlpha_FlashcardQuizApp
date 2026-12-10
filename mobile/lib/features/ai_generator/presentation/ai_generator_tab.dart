import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../app/providers.dart';
import '../../../core/database/app_database.dart';
import '../../knowledge_base/data/document_knowledge_repository.dart';
import '../../knowledge_base/presentation/document_import_actions.dart';
import '../../privacy/data/privacy_consent_service.dart';
import '../domain/ai_flashcard_models.dart';
import 'ai_draft_review_screen.dart';

/// Phase 7 integrated AI Flashcard Generator tab (FREE_ONLY_MODE) with:
/// - Native file upload (PDF, DOCX, PPTX, XLSX, TXT, MD, images, audio)
/// - Quick paste study notes
/// - Cloud AI generation (with explicit consent dialog) + 100% Offline local
///   grounded flashcard generation fallback so users can review & save cards
///   immediately via `AiDraftReviewScreen` -> `FlashcardRepository`.
class AiGeneratorTab extends ConsumerStatefulWidget {
  const AiGeneratorTab({super.key});

  @override
  ConsumerState<AiGeneratorTab> createState() => _AiGeneratorTabState();
}

class _AiGeneratorTabState extends ConsumerState<AiGeneratorTab> {
  ApprovedFreeModel _selectedModel = ApprovedFreeModelCatalog.defaultModel;
  bool _generating = false;
  bool _busyImport = false;
  String? _busyOcrDocId;
  String? _error;
  int _refreshTick = 0;

  Future<void> _importFile() async {
    if (_busyImport) return;
    setState(() => _busyImport = true);
    try {
      final docId = await DocumentImportActions.pickAndImportFile(context, ref);
      if (docId != null && mounted) {
        setState(() {
          _error = null;
          _refreshTick++;
        });
      }
    } finally {
      if (mounted) setState(() => _busyImport = false);
    }
  }

  Future<void> _pasteNotes() async {
    if (_busyImport) return;
    setState(() => _busyImport = true);
    try {
      final docId =
          await DocumentImportActions.showPasteNotesDialog(context, ref);
      if (docId != null && mounted) {
        setState(() {
          _error = null;
          _refreshTick++;
        });
      }
    } finally {
      if (mounted) setState(() => _busyImport = false);
    }
  }

  String _formatCloudError(Object error, bool isAr) {
    final text = error.toString();
    final shortReason = text
        .replaceFirst(RegExp(r'^Exception:\s*'), '')
        .replaceFirst(RegExp(r'^StateError:\s*'), '')
        .split('\n')
        .first
        .trim();
    if (isAr) {
      return 'تعذر إتمام التوليد السحابي حاليًا — يمكنك استخدام "توليد محلي" فورًا دون إنترنت.\n(${shortReason.isEmpty ? "خطأ اتصال مؤقت" : shortReason})';
    }
    return 'Cloud generation is unavailable right now — tap "Offline" to generate grounded cards locally.\n(${shortReason.isEmpty ? "Temporary connection issue" : shortReason})';
  }

  Future<void> _confirmDeleteDocument(
    Document doc,
    DocumentKnowledgeRepository docRepo,
    bool isAr,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'حذف المستند؟' : 'Delete document?'),
        content: Text(
          isAr
              ? 'سيتم حذف "${doc.title}" من قاعدة المعرفة. لا يمكن التراجع عن هذا الإجراء.'
              : 'Delete "${doc.title}" from your knowledge base? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isAr ? 'حذف' : 'Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await docRepo.deleteDocument(doc.id);
      if (mounted) setState(() => _refreshTick++);
    }
  }

  Future<void> _generateOfflineForDoc(Document doc) async {
    if (_generating) return;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    setState(() {
      _generating = true;
      _error = null;
    });
    try {
      if (DocumentImportActions.isPdfNeedingOcr(
        doc.fileExt,
        doc.extractionStatus,
      )) {
        final recovered =
            await DocumentImportActions.recoverPendingPdfOcrForDocuments(
          context: context,
          ref: ref,
          documentIds: <String>[doc.id],
        );
        if (recovered && mounted) {
          setState(() => _refreshTick++);
        }
      }
      final db = ref.read(appDatabaseProvider);
      final generator = ref.read(aiFlashcardGeneratorServiceProvider);
      final allChunks = await (db.select(db.documentChunks)
            ..where((c) => c.documentId.equals(doc.id))
            ..orderBy([(c) => OrderingTerm.asc(c.chunkIndex)])
            ..limit(8))
          .get();
      final chunks =
          allChunks.where((c) => c.extractionConfidence >= 0.45).toList();

      if (chunks.isEmpty) {
        throw StateError(
          isAr
              ? 'لا توجد وحدات نصية سليمة ومقروءة في هذا المستند (المحتوى تالف أو يحتاج إلى OCR).'
              : 'No healthy readable text units were extracted from this document (needs OCR or repair).',
        );
      }

      const uuid = Uuid();
      final drafts = <AiFlashcardDraft>[];
      for (var i = 0; i < chunks.length; i++) {
        final chunk = chunks[i];
        final raw = chunk.rawText.trim();
        if (raw.length < 12) continue;
        final sentences = raw
            .split(RegExp(r'(?<=[.!؟\n])\s+'))
            .map((s) => s.trim())
            .where((s) => s.length >= 10)
            .toList();
        final primary = sentences.isNotEmpty ? sentences.first : raw;
        final words =
            primary.split(RegExp(r'\s+')).where((w) => w.length > 3).toList();
        final keyTerm = words.isNotEmpty ? words.first : doc.title;

        final isEven = i % 2 == 0;
        final question = isEven
            ? (isAr
                ? 'ما الفكرة الأساسية المتعلقة بـ "$keyTerm" في ${doc.title}؟'
                : 'What is the key fact about "$keyTerm" in ${doc.title}?')
            : (isAr
                ? 'أكمل العبارة التالية: ${primary.replaceFirst(keyTerm, "___")}'
                : 'Fill in the blank: ${primary.replaceFirst(keyTerm, "___")}');
        final answer = isEven ? primary : keyTerm;

        drafts.add(
          AiFlashcardDraft(
            draftId: uuid.v4(),
            cardType: isEven ? AiCardType.qa : AiCardType.fillBlank,
            question: question,
            answer: answer,
            explanation: isAr
                ? 'مستخرج محليًا من مستند "${doc.title}": $primary'
                : 'Grounded locally from "${doc.title}": $primary',
            options: const <String>[],
            difficulty: 'medium',
            language: RegExp(r'[\u0600-\u06FF]').hasMatch(primary) ? 'ar' : 'en',
            documentId: doc.id,
            chunkId: chunk.id,
            documentTitleSnapshot: doc.title,
            documentSha256Snapshot: doc.checksumSha256,
            sourceLocatorJson: chunk.sourceLocatorJson,
            sourceQuote: primary.length > 180 ? primary.substring(0, 180) : primary,
          ),
        );
      }

      if (drafts.isEmpty) {
        throw StateError(
          isAr
              ? 'المحتوى النصي في المستند قصير جدًا لتوليد بطاقات.'
              : 'Document text is too short to generate flashcards.',
        );
      }

      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AiDraftReviewScreen(
            initialDrafts: drafts,
            qaRejections: const [],
            modelDisplayName:
                isAr ? 'التوليد المحلي (Offline NLP)' : 'Offline Local NLP',
            onRegenerateDraft: (draft) async => draft,
            onApproveAndSave: (approved) =>
                generator.approveAndSaveDrafts(drafts: approved),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _generating = false);
      }
    }
  }

  Future<void> _generateCloudForDoc(Document doc) async {
    if (_generating) return;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    setState(() {
      _generating = true;
      _error = null;
    });
    try {
      final consent = ref.read(privacyConsentServiceProvider);
      final snapshot = await consent.getConsentSnapshot();
      final missing = <ConsentScope>[
        if (!snapshot.isGranted(ConsentScope.aiProcessing))
          ConsentScope.aiProcessing,
        if (!snapshot.isGranted(ConsentScope.externalProviderSharing))
          ConsentScope.externalProviderSharing,
        if (_selectedModel.requiresGoogleFreeTierDisclosure &&
            !snapshot.isGranted(ConsentScope.googleAiStudioFreeTierDisclosure))
          ConsentScope.googleAiStudioFreeTierDisclosure,
      ];
      if (missing.isNotEmpty) {
        if (!mounted) return;
        final accepted = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(
              isAr ? 'موافقة الخصوصية (الوضع المجاني)' : 'Privacy Consent (FREE_ONLY_MODE)',
            ),
            content: Text(
              isAr
                  ? 'يتطلب التوليد السحابي موافقتك الصريحة على إرسال نص هذا المستند عبر بوابة الذكاء الاصطناعي المجانية فقط (${_selectedModel.displayName}). يمكنك أيضًا استخدام "توليد محلي" بدون إنترنت.'
                  : 'Cloud generation requires your explicit consent to send this document excerpt through the FREE_ONLY_MODE gateway (${_selectedModel.displayName}). You can also use Offline Local generation.',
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
          setState(() => _generating = false);
          return;
        }
        for (final scope in missing) {
          await consent.grantConsent(scope);
        }
      }

      if (mounted &&
          DocumentImportActions.isPdfNeedingOcr(
            doc.fileExt,
            doc.extractionStatus,
          )) {
        final recovered =
            await DocumentImportActions.recoverPendingPdfOcrForDocuments(
          context: context,
          ref: ref,
          documentIds: <String>[doc.id],
        );
        if (recovered && mounted) {
          setState(() => _refreshTick++);
        }
      }

      final generator = ref.read(aiFlashcardGeneratorServiceProvider);
      final batch = await generator.generateFromDocument(
        documentId: doc.id,
        model: _selectedModel,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AiDraftReviewScreen(
            initialDrafts: batch.acceptedDrafts,
            qaRejections: batch.rejections,
            modelDisplayName: _selectedModel.displayName,
            onRegenerateDraft: (draft) async {
              final regen = await generator.regenerateDraft(
                originalDraft: draft,
                model: _selectedModel,
              );
              return regen.acceptedDrafts.isNotEmpty
                  ? regen.acceptedDrafts.first
                  : null;
            },
            onApproveAndSave: (drafts) =>
                generator.approveAndSaveDrafts(drafts: drafts),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = _formatCloudError(e, isAr);
        });
      }
    } finally {
      if (mounted) {
        setState(() => _generating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final docRepo = ref.watch(documentKnowledgeRepositoryProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'مولّد البطاقات الذكي' : 'AI Flashcard Generator'),
        actions: [
          IconButton(
            tooltip: isAr ? 'إضافة نص دراسي' : 'Paste Study Notes',
            onPressed: _busyImport ? null : _pasteNotes,
            icon: const Icon(Icons.note_add_outlined),
          ),
          IconButton(
            tooltip: isAr ? 'رفع ملف (PDF/DOCX/TXT...)' : 'Import File',
            onPressed: _busyImport ? null : _importFile,
            icon: const Icon(Icons.upload_file_outlined),
          ),
        ],
      ),
      body: FutureBuilder<List<Document>>(
        key: ValueKey(_refreshTick),
        future: docRepo.listActiveDocuments(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  '${isAr ? "حدث خطأ في تحميل المستندات" : "Failed to load documents"}: ${snapshot.error}',
                ),
              ),
            );
          }

          final docs = snapshot.data ?? const <Document>[];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _busyImport ? null : _importFile,
                    icon: const Icon(Icons.upload_file_outlined),
                    label: Text(isAr ? 'رفع ملف للتحليل' : 'Upload File'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busyImport ? null : _pasteNotes,
                    icon: const Icon(Icons.note_add_outlined),
                    label: Text(isAr ? 'لصق نص دراسي' : 'Paste Notes'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAr
                            ? 'النموذج المجاني المعتمد (FREE_ONLY_MODE)'
                            : 'Approved Free Model (FREE_ONLY_MODE)',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      DropdownButton<ApprovedFreeModel>(
                        isExpanded: true,
                        value: _selectedModel,
                        items: ApprovedFreeModelCatalog.models
                            .map(
                              (m) => DropdownMenuItem(
                                value: m,
                                child: Text(
                                  m.displayName,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _selectedModel = val);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_error!),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (docs.isEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      isAr
                          ? 'لا توجد مستندات مرفوعة بعد. اضغط "رفع ملف للتحليل" (PDF, DOCX, PPTX, XLSX, TXT, MD) أو "لصق نص دراسي" للبدء فورًا.'
                          : 'No imported documents yet. Tap "Upload File" (PDF, DOCX, PPTX, XLSX, TXT, MD) or "Paste Notes" to start.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                ...docs.map(
                  (doc) => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.description_outlined),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      doc.title,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    Text(
                                      '${doc.fileExt.toUpperCase()} • ${DocumentImportActions.localizedExtractionStatus(doc.extractionStatus, isAr)}',
                                      style:
                                          Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: isAr ? 'حذف المستند' : 'Delete',
                                onPressed: _generating || _busyImport
                                    ? null
                                    : () => _confirmDeleteDocument(
                                          doc,
                                          docRepo,
                                          isAr,
                                        ),
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                onPressed: _generating
                                    ? null
                                    : () => _generateOfflineForDoc(doc),
                                icon: const Icon(Icons.offline_bolt_outlined,
                                    size: 18),
                                label: Text(isAr ? 'توليد محلي' : 'Offline'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _generating
                                    ? null
                                    : () => _generateCloudForDoc(doc),
                                icon: const Icon(Icons.cloud_outlined, size: 18),
                                label: Text(isAr ? 'توليد سحابي AI' : 'Cloud AI'),
                              ),
                              if (DocumentImportActions.isPdfNeedingOcr(
                                    doc.fileExt,
                                    doc.extractionStatus,
                                  ) &&
                                  ref
                                      .read(pdfPageRasterizerProvider)
                                      .isAvailable)
                                OutlinedButton.icon(
                                  onPressed: _generating ||
                                          _busyImport ||
                                          _busyOcrDocId != null
                                      ? null
                                      : () async {
                                          setState(() => _busyOcrDocId = doc.id);
                                          try {
                                            final ok =
                                                await DocumentImportActions
                                                    .runPdfOcrRecovery(
                                              context: context,
                                              ref: ref,
                                              documentId: doc.id,
                                              pdfPath: doc.localPath,
                                            );
                                            if (ok && mounted) {
                                              setState(() => _refreshTick++);
                                            }
                                          } finally {
                                            if (mounted) {
                                              setState(
                                                () => _busyOcrDocId = null,
                                              );
                                            }
                                          }
                                        },
                                  icon: _busyOcrDocId == doc.id
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.document_scanner_outlined,
                                          size: 18,
                                        ),
                                  label: Text(
                                    _busyOcrDocId == doc.id
                                        ? (isAr
                                            ? 'جارٍ تشغيل OCR...'
                                            : 'Running OCR...')
                                        : (isAr ? 'تشغيل OCR' : 'Run OCR'),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
