import 'package:flutter/material.dart';

import '../domain/ai_flashcard_models.dart';

typedef DraftRegenerateCallback = Future<AiFlashcardDraft?> Function(
  AiFlashcardDraft draft,
);
typedef DraftApproveSaveCallback = Future<List<String>> Function(
  List<AiFlashcardDraft> approvedDrafts,
);

/// Review, Edit Explanation, Regenerate & Save screen for AI-generated flashcards.
class AiDraftReviewScreen extends StatefulWidget {
  const AiDraftReviewScreen({
    super.key,
    required this.initialDrafts,
    required this.qaRejections,
    required this.onApproveAndSave,
    this.onRegenerateDraft,
    this.modelDisplayName,
  });

  final List<AiFlashcardDraft> initialDrafts;
  final List<AiQaRejection> qaRejections;
  final DraftApproveSaveCallback onApproveAndSave;
  final DraftRegenerateCallback? onRegenerateDraft;
  final String? modelDisplayName;

  @override
  State<AiDraftReviewScreen> createState() => _AiDraftReviewScreenState();
}

class _AiDraftReviewScreenState extends State<AiDraftReviewScreen> {
  late List<AiFlashcardDraft> _drafts;
  bool _saving = false;
  String? _regeneratingDraftId;

  @override
  void initState() {
    super.initState();
    _drafts = List<AiFlashcardDraft>.from(widget.initialDrafts);
  }

  List<AiFlashcardDraft> get _activeDrafts =>
      _drafts.where((d) => d.status != AiDraftStatus.rejected).toList();

  Future<void> _editDraft(int index) async {
    final current = _drafts[index];
    final updated = await showDialog<AiFlashcardDraft>(
      context: context,
      builder: (_) => _EditDraftDialog(draft: current),
    );
    if (updated != null && mounted) {
      setState(() {
        _drafts[index] = updated;
      });
    }
  }

  Future<void> _regenerate(int index) async {
    final callback = widget.onRegenerateDraft;
    if (callback == null || _regeneratingDraftId != null) return;
    final current = _drafts[index];
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    setState(() => _regeneratingDraftId = current.draftId);
    try {
      final replacement = await callback(current);
      if (!mounted) return;
      if (replacement != null) {
        setState(() {
          _drafts[index] = replacement;
        });
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isAr
                  ? 'المسودة المُعاد توليدها لم تجتز فحص الجودة.'
                  : 'Regenerated draft did not pass QA verification.',
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'فشل إعادة التوليد: $e' : 'Regeneration failed: $e',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _regeneratingDraftId = null);
      }
    }
  }

  Future<void> _saveApproved() async {
    if (_saving || _activeDrafts.isEmpty) return;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    setState(() => _saving = true);
    try {
      final savedIds = await widget.onApproveAndSave(_activeDrafts);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'تم حفظ ${savedIds.length} بطاقة تعليمية.'
                : 'Saved ${savedIds.length} flashcards.',
          ),
        ),
      );
      Navigator.of(context).pop(savedIds);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isAr ? 'فشل الحفظ: $e' : 'Save failed: $e'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return Scaffold(
      appBar: AppBar(
        title: Text(
          isAr ? 'مراجعة البطاقات المولّدة' : 'Review AI Flashcards',
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: FilledButton.icon(
              onPressed: _saving || _activeDrafts.isEmpty ? null : _saveApproved,
              icon: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
              label: Text(
                isAr
                    ? 'حفظ (${_activeDrafts.length})'
                    : 'Save (${_activeDrafts.length})',
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (widget.qaRejections.isNotEmpty || widget.modelDisplayName != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              color: theme.colorScheme.surfaceContainerHighest,
              child: Text(
                isAr
                    ? '${widget.modelDisplayName ?? "الوضع المجاني"} • '
                        '${_drafts.length} مسودة معتمدة • '
                        '${widget.qaRejections.length} مرفوضة بالفحص'
                    : '${widget.modelDisplayName ?? "FREE_ONLY_MODE"} • '
                        '${_drafts.length} verified drafts • '
                        '${widget.qaRejections.length} blocked by QA',
                style: theme.textTheme.bodySmall,
              ),
            ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _drafts.length,
              itemBuilder: (context, index) {
                final draft = _drafts[index];
                final isRejected = draft.status == AiDraftStatus.rejected;
                final isRegenerating = _regeneratingDraftId == draft.draftId;

                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  color: isRejected
                      ? theme.colorScheme.surfaceContainerLow
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  Chip(label: Text(draft.cardType.wireName)),
                                  Chip(label: Text(draft.difficulty)),
                                ],
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: isAr ? 'تعديل' : 'Edit',
                              onPressed: isRejected
                                  ? null
                                  : () => _editDraft(index),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                            if (widget.onRegenerateDraft != null)
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: isAr ? 'إعادة توليد' : 'Regenerate',
                                onPressed: isRejected || isRegenerating
                                    ? null
                                    : () => _regenerate(index),
                                icon: isRegenerating
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.refresh),
                              ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: isRejected
                                  ? (isAr ? 'استعادة' : 'Restore')
                                  : (isAr ? 'استبعاد' : 'Reject'),
                              onPressed: () {
                                setState(() {
                                  _drafts[index] = draft.copyWith(
                                    status: isRejected
                                        ? AiDraftStatus.pendingReview
                                        : AiDraftStatus.rejected,
                                  );
                                });
                              },
                              icon: Icon(
                                isRejected
                                    ? Icons.undo
                                    : Icons.delete_outline,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          draft.question,
                          style: theme.textTheme.titleMedium?.copyWith(
                            decoration: isRejected
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          draft.answer,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        if (draft.options.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: draft.options
                                .map((o) => Chip(label: Text(o)))
                                .toList(),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Text(
                          isAr
                              ? 'الشرح: ${draft.explanation}'
                              : 'Explanation: ${draft.explanation}',
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          isAr
                              ? 'المصدر (${draft.documentTitleSnapshot}): "${draft.sourceQuote}"'
                              : 'Source (${draft.documentTitleSnapshot}): "${draft.sourceQuote}"',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _EditDraftDialog extends StatefulWidget {
  const _EditDraftDialog({required this.draft});

  final AiFlashcardDraft draft;

  @override
  State<_EditDraftDialog> createState() => _EditDraftDialogState();
}

class _EditDraftDialogState extends State<_EditDraftDialog> {
  late final TextEditingController _qCtrl;
  late final TextEditingController _aCtrl;
  late final TextEditingController _eCtrl;

  @override
  void initState() {
    super.initState();
    _qCtrl = TextEditingController(text: widget.draft.question);
    _aCtrl = TextEditingController(text: widget.draft.answer);
    _eCtrl = TextEditingController(text: widget.draft.explanation);
  }

  @override
  void dispose() {
    _qCtrl.dispose();
    _aCtrl.dispose();
    _eCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return AlertDialog(
      title: Text(isAr ? 'تعديل البطاقة الذكية' : 'Edit AI Flashcard'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _qCtrl,
              decoration: InputDecoration(
                labelText: isAr ? 'السؤال' : 'Question',
              ),
              maxLines: 3,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _aCtrl,
              decoration: InputDecoration(
                labelText: isAr ? 'الإجابة' : 'Answer',
              ),
              maxLines: 3,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _eCtrl,
              decoration: InputDecoration(
                labelText: isAr ? 'الشرح' : 'Explanation',
              ),
              maxLines: 4,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(isAr ? 'إلغاء' : 'Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final nextQ = _qCtrl.text.trim();
            final nextA = _aCtrl.text.trim();
            final nextE = _eCtrl.text.trim();
            if (nextQ.isEmpty || nextA.isEmpty || nextE.isEmpty) return;
            Navigator.of(context).pop(
              widget.draft.copyWith(
                question: nextQ,
                answer: nextA,
                explanation: nextE,
                status: AiDraftStatus.edited,
              ),
            );
          },
          child: Text(isAr ? 'تطبيق' : 'Apply'),
        ),
      ],
    );
  }
}
