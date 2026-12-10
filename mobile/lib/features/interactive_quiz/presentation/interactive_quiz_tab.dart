import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/database/app_database.dart';
import '../../decks/domain/deck_item.dart';
import '../../knowledge_base/presentation/document_import_actions.dart';
import '../domain/quiz_models.dart';
import 'quiz_review_screen.dart';
import 'quiz_runner_screen.dart';

/// Phase 7+ Interactive Quiz Hub:
/// - Quiz Setup with Mandatory 6-Type Control (Single / Multi / Comprehensive),
///   Difficulty (Easy/Medium/Hard/Mixed), Source Selector, Count, Deduplication
/// - Force-Stop Recovery Banner for In-Progress Attempts
/// - Quiz History & Immutable Quiz Review
/// - Isolated Quiz Performance Analytics (never modifies FSRS-5 / ReviewLogs)
class InteractiveQuizTab extends ConsumerStatefulWidget {
  const InteractiveQuizTab({super.key});

  @override
  ConsumerState<InteractiveQuizTab> createState() => _InteractiveQuizTabState();
}

class _InteractiveQuizTabState extends ConsumerState<InteractiveQuizTab>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  QuizTypeSelectionMode _selectionMode = QuizTypeSelectionMode.comprehensive;
  List<QuizQuestionType> _selectedTypes = List<QuizQuestionType>.from(
    QuizQuestionType.values,
  );
  QuizDifficultyMode _difficultyMode = QuizDifficultyMode.medium;
  QuizSourceKind _sourceKind = QuizSourceKind.documents;
  final Set<String> _selectedDocumentIds = <String>{};
  String? _selectedDeckId;
  int _questionCount = 6;
  bool _excludeRecent = true;
  bool _useAiGeneration = false;
  int? _timerSeconds = 300;
  bool _creating = false;
  int _refreshTick = 0;

  QuizAttemptStatus? _historyFilter;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  bool _busyImport = false;

  Future<void> _importFile() async {
    if (_busyImport) return;
    setState(() => _busyImport = true);
    try {
      final docId = await DocumentImportActions.pickAndImportFile(context, ref);
      if (docId != null && mounted) {
        setState(() {
          _sourceKind = QuizSourceKind.documents;
          _selectedDocumentIds.add(docId);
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
          _sourceKind = QuizSourceKind.documents;
          _selectedDocumentIds.add(docId);
          _refreshTick++;
        });
      }
    } finally {
      if (mounted) setState(() => _busyImport = false);
    }
  }

  void _setSelectionMode(QuizTypeSelectionMode mode) {
    setState(() {
      _selectionMode = mode;
      if (mode == QuizTypeSelectionMode.comprehensive) {
        _selectedTypes = List<QuizQuestionType>.from(QuizQuestionType.values);
      } else if (mode == QuizTypeSelectionMode.singleType) {
        _selectedTypes = <QuizQuestionType>[
          _selectedTypes.isNotEmpty
              ? _selectedTypes.first
              : QuizQuestionType.mcq,
        ];
      } else {
        if (_selectedTypes.isEmpty) {
          _selectedTypes = <QuizQuestionType>[
            QuizQuestionType.mcq,
            QuizQuestionType.trueFalse,
          ];
        }
      }
    });
  }

  void _toggleTypeCard(QuizQuestionType type) {
    setState(() {
      if (_selectionMode == QuizTypeSelectionMode.comprehensive) {
        _selectionMode = QuizTypeSelectionMode.multiType;
        _selectedTypes = QuizQuestionType.values
            .where((t) => t != type)
            .toList();
        return;
      }
      if (_selectionMode == QuizTypeSelectionMode.singleType) {
        _selectedTypes = <QuizQuestionType>[type];
        return;
      }
      final next = List<QuizQuestionType>.from(_selectedTypes);
      if (next.contains(type)) {
        if (next.length > 1) next.remove(type);
      } else {
        next.add(type);
      }
      _selectedTypes = next;
    });
  }

  Future<void> _openQuiz(
    InteractiveQuizItem quiz, {
    String? resumeAttemptId,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QuizRunnerScreen(
          quiz: quiz,
          resumeAttemptId: resumeAttemptId,
        ),
      ),
    );
    if (mounted) setState(() => _refreshTick++);
  }

  Future<void> _createConfiguredQuiz(
    List<Document> docs,
    bool isAr,
  ) async {
    if (_creating) return;
    final messenger = ScaffoldMessenger.of(context);
    if (_sourceKind == QuizSourceKind.documents && docs.isEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'ارفع مستندًا أو الصق نصًا أو اختر "البطاقات" كمصدر.'
                : 'Upload a document, paste notes, or switch source to Flashcards.',
          ),
        ),
      );
      return;
    }

    final effectiveDocIds = _sourceKind == QuizSourceKind.documents
        ? (_selectedDocumentIds.isEmpty
            ? docs.map((d) => d.id).toList()
            : _selectedDocumentIds.toList())
        : const <String>[];

    final cfg = QuizSetupConfig(
      selectionMode: _selectionMode,
      selectedTypes: _selectedTypes,
      difficultyMode: _difficultyMode,
      questionCount: _questionCount,
      sourceKind: _sourceKind,
      documentIds: effectiveDocIds,
      deckId: _selectedDeckId,
      excludeRecentlyUsed: _excludeRecent,
      useAiGeneration: _useAiGeneration,
      timerSeconds: _timerSeconds,
    );

    setState(() => _creating = true);
    try {
      if (_sourceKind == QuizSourceKind.documents &&
          effectiveDocIds.isNotEmpty) {
        final recovered =
            await DocumentImportActions.recoverPendingPdfOcrForDocuments(
          context: context,
          ref: ref,
          documentIds: effectiveDocIds,
        );
        if (recovered && mounted) {
          setState(() => _refreshTick++);
        }
      }
      final repo = ref.read(interactiveQuizRepositoryProvider);
      final outcome = await repo.generateConfiguredQuiz(
        cfg,
        isArabicUi: isAr,
      );
      final attempt = await repo.startAttempt(
        outcome.quizId,
        configOverride: cfg,
        initialStatus: QuizAttemptStatus.inProgress,
      );
      if (!mounted) return;
      if (outcome.limitedMaterialNotice != null) {
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 4),
            content: Text(outcome.limitedMaterialNotice!),
          ),
        );
      }
      await _openQuiz(outcome.quiz, resumeAttemptId: attempt.id);
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              isAr ? 'تعذر إنشاء الاختبار: $e' : 'Failed to create quiz: $e',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _retakeVariedFromHistory(
    String quizId,
    bool isAr,
  ) async {
    if (_creating) return;
    setState(() => _creating = true);
    try {
      final repo = ref.read(interactiveQuizRepositoryProvider);
      final outcome = await repo.createVariedRetakeQuiz(
        quizId,
        isArabicUi: isAr,
      );
      final attempt = await repo.startAttempt(
        outcome.quizId,
        initialStatus: QuizAttemptStatus.inProgress,
      );
      if (!mounted) return;
      await _openQuiz(outcome.quiz, resumeAttemptId: attempt.id);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  IconData _iconForType(QuizQuestionType type) {
    return switch (type) {
      QuizQuestionType.mcq => Icons.radio_button_checked,
      QuizQuestionType.trueFalse => Icons.rule_outlined,
      QuizQuestionType.fillBlank => Icons.edit_note_outlined,
      QuizQuestionType.matching => Icons.compare_arrows_rounded,
      QuizQuestionType.ordering => Icons.format_list_numbered_rounded,
      QuizQuestionType.shortAnswer => Icons.short_text_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final quizRepo = ref.watch(interactiveQuizRepositoryProvider);
    final docRepo = ref.watch(documentKnowledgeRepositoryProvider);
    final deckRepo = ref.watch(deckRepositoryProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'الاختبار التفاعلي' : 'Interactive Quiz'),
        actions: [
          IconButton(
            tooltip: isAr ? 'إضافة نص دراسي' : 'Paste Study Notes',
            onPressed: _pasteNotes,
            icon: const Icon(Icons.note_add_outlined),
          ),
          IconButton(
            tooltip: isAr ? 'رفع ملف للتحليل' : 'Upload File',
            onPressed: _importFile,
            icon: const Icon(Icons.upload_file_outlined),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(
              icon: const Icon(Icons.tune_rounded),
              text: isAr ? 'إعداد الاختبار' : 'Quiz Setup',
            ),
            Tab(
              icon: const Icon(Icons.history_rounded),
              text: isAr ? 'السجل والمراجعة' : 'History',
            ),
            Tab(
              icon: const Icon(Icons.analytics_outlined),
              text: isAr ? 'الأداء' : 'Analytics',
            ),
          ],
        ),
      ),
      body: FutureBuilder<List<Object?>>(
        key: ValueKey(_refreshTick),
        future: Future.wait<Object?>(<Future<Object?>>[
          quizRepo.listQuizzes(),
          docRepo.listActiveDocuments(),
          deckRepo.listDecks(),
          quizRepo.getLatestResumableAttempt(),
          quizRepo.listAttemptHistory(statusFilter: _historyFilter),
          quizRepo.getAnalyticsSummary(),
        ]),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('${snapshot.error}'));
          }

          final data = snapshot.data!;
          final quizzes = data[0]! as List<InteractiveQuizItem>;
          final docs = data[1]! as List<Document>;
          final decks = data[2]! as List<DeckItem>;
          final resumable = data[3] as QuizAttemptRecord?;
          final history = data[4]! as List<QuizAttemptRecord>;
          final analytics = data[5]! as QuizAnalyticsSummary;

          return TabBarView(
            controller: _tabController,
            children: [
              _buildSetupView(
                context: context,
                isAr: isAr,
                docs: docs,
                decks: decks,
                quizzes: quizzes,
                resumable: resumable,
              ),
              _buildHistoryView(
                context: context,
                isAr: isAr,
                history: history,
                quizzes: quizzes,
              ),
              _buildAnalyticsView(
                context: context,
                isAr: isAr,
                analytics: analytics,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSetupView({
    required BuildContext context,
    required bool isAr,
    required List<Document> docs,
    required List<DeckItem> decks,
    required List<InteractiveQuizItem> quizzes,
    required QuizAttemptRecord? resumable,
  }) {
    final activeTypes = QuizSetupConfig(
      selectionMode: _selectionMode,
      selectedTypes: _selectedTypes,
    ).effectiveTypes;
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (resumable != null) ...[
          Card(
            color: scheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.play_circle_outline),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isAr
                              ? 'لديك اختبار غير مكتمل محفوظ'
                              : 'Unfinished Saved Quiz Available',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${resumable.quizTitle.isEmpty ? (isAr ? "اختبار محفوظ" : "Saved Quiz") : resumable.quizTitle} • '
                    '${resumable.results.length}/${resumable.totalQuestions}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () async {
                          final q = await ref
                              .read(interactiveQuizRepositoryProvider)
                              .getQuizById(resumable.quizId);
                          if (q != null && mounted) {
                            await _openQuiz(q, resumeAttemptId: resumable.id);
                          }
                        },
                        icon: const Icon(Icons.restore_rounded),
                        label: Text(
                          isAr ? 'استكمال الاختبار' : 'Resume Quiz',
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          await ref
                              .read(interactiveQuizRepositoryProvider)
                              .abandonAttempt(resumable.id);
                          if (mounted) setState(() => _refreshTick++);
                        },
                        child: Text(isAr ? 'تجاهل' : 'Dismiss'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],

        // 1. Source Picker
        Text(
          isAr ? '1. اختيار المصدر' : '1. Choose Source',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final kind in QuizSourceKind.values)
              ChoiceChip(
                label: Text(kind.localizedLabel(isAr)),
                selected: _sourceKind == kind,
                onSelected: (_) => setState(() => _sourceKind = kind),
              ),
            OutlinedButton.icon(
              onPressed: _importFile,
              icon: const Icon(Icons.upload_file_outlined, size: 18),
              label: Text(isAr ? 'رفع ملف' : 'Upload File'),
            ),
            OutlinedButton.icon(
              onPressed: _pasteNotes,
              icon: const Icon(Icons.note_add_outlined, size: 18),
              label: Text(isAr ? 'لصق نص' : 'Paste Notes'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_sourceKind == QuizSourceKind.documents) ...[
          if (docs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                isAr
                    ? 'لا توجد مستندات بعد — ارفع ملفًا أو الصق نصًا أعلاه.'
                    : 'No uploaded documents yet — upload a file or paste notes above.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilterChip(
                  label: Text(isAr ? 'جميع المستندات (${docs.length})' : 'All Documents (${docs.length})'),
                  selected: _selectedDocumentIds.isEmpty,
                  onSelected: (_) => setState(() => _selectedDocumentIds.clear()),
                ),
                for (final d in docs)
                  FilterChip(
                    label: Text(
                      d.extractionStatus == 'completed' ||
                              d.extractionStatus == 'extracted'
                          ? d.title
                          : '${d.title} (${DocumentImportActions.localizedExtractionStatus(d.extractionStatus, isAr)})',
                      overflow: TextOverflow.ellipsis,
                    ),
                    selected: _selectedDocumentIds.contains(d.id),
                    onSelected: (sel) {
                      setState(() {
                        if (sel) {
                          _selectedDocumentIds.add(d.id);
                        } else {
                          _selectedDocumentIds.remove(d.id);
                        }
                      });
                    },
                  ),
              ],
            ),
        ] else ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: Text(isAr ? 'جميع البطاقات' : 'All Flashcards'),
                selected: _selectedDeckId == null,
                onSelected: (_) => setState(() => _selectedDeckId = null),
              ),
              for (final d in decks)
                ChoiceChip(
                  label: Text('${d.name} (${d.cardCount})'),
                  selected: _selectedDeckId == d.id,
                  onSelected: (_) => setState(() => _selectedDeckId = d.id),
                ),
            ],
          ),
        ],

        const SizedBox(height: 16),

        // 2. Mandatory User Type Control (Single / Multi / Comprehensive + 6 Interactive Cards)
        Text(
          isAr ? '2. وضع اختيار أنواع الأسئلة' : '2. Question Type Mode',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final mode in QuizTypeSelectionMode.values)
              ChoiceChip(
                label: Text(mode.localizedLabel(isAr)),
                selected: _selectionMode == mode,
                onSelected: (_) => _setSelectionMode(mode),
              ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final twoCols = constraints.maxWidth >= 320;
            final cardWidth = twoCols
                ? (constraints.maxWidth - 10) / 2
                : constraints.maxWidth;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final t in QuizQuestionType.values)
                  SizedBox(
                    width: cardWidth,
                    child: _buildTypeCard(
                      context: context,
                      type: t,
                      selected: activeTypes.contains(t),
                      isAr: isAr,
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            isAr
                ? 'الأنواع المختارة (${activeTypes.length}): ${activeTypes.map((e) => e.labelAr).join(" • ")}'
                : 'Selected types (${activeTypes.length}): ${activeTypes.map((e) => e.labelEn).join(" • ")}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),

        const SizedBox(height: 16),

        // 3. Difficulty, Count & Options
        Text(
          isAr ? '3. الصعوبة وعدد الأسئلة' : '3. Difficulty & Question Count',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final d in QuizDifficultyMode.values)
              ChoiceChip(
                label: Text(d.localizedLabel(isAr)),
                selected: _difficultyMode == d,
                onSelected: (_) => setState(() => _difficultyMode = d),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(isAr ? 'العدد:' : 'Questions:'),
            for (final count in const <int>[3, 5, 6, 10, 15])
              ChoiceChip(
                label: Text('$count'),
                selected: _questionCount == count,
                onSelected: (_) => setState(() => _questionCount = count),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: _excludeRecent,
          onChanged: (v) => setState(() => _excludeRecent = v),
          title: Text(
            isAr
                ? 'منع تكرار الأسئلة المستخدمة مؤخرًا'
                : 'Exclude recently used questions',
          ),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: _timerSeconds != null,
          onChanged: (v) => setState(() => _timerSeconds = v ? 300 : null),
          title: Text(isAr ? 'مؤقت الاختبار (5 دقائق)' : '5-minute Timer'),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: _useAiGeneration,
          onChanged: (v) => setState(() => _useAiGeneration = v),
          title: Text(
            isAr
                ? 'توليد إضافي بالذكاء الاصطناعي (FREE_ONLY_MODE)'
                : 'AI-Assisted Grounded Questions (FREE_ONLY_MODE)',
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _creating ? null : () => _createConfiguredQuiz(docs, isAr),
          icon: _creating
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.quiz_outlined),
          label: Text(
            isAr ? 'إنشاء الاختبار' : 'Create Quiz',
          ),
        ),
        if (quizzes.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            isAr ? 'أحدث الاختبارات المُنشأة' : 'Recent Quizzes',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          for (final q in quizzes.take(5))
            Card(
              child: ListTile(
                leading: Icon(
                  q.isRemediation
                      ? Icons.healing_outlined
                      : Icons.assignment_outlined,
                ),
                title: Text(q.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '${QuizDifficultyMode.parse(q.difficulty).localizedLabel(isAr)} • '
                  '${q.config.effectiveTypes.map((e) => e.localizedLabel(isAr)).take(3).join(", ")}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: isAr ? 'محاولة جديدة متنوعة' : 'Varied Retake',
                  icon: const Icon(Icons.play_arrow_rounded),
                  onPressed: () => _openQuiz(q),
                ),
                onTap: () => _openQuiz(q),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildTypeCard({
    required BuildContext context,
    required QuizQuestionType type,
    required bool selected,
    required bool isAr,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.primaryContainer : scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: () => _toggleTypeCard(type),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 1.8 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                _iconForType(type),
                size: 20,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  type.localizedLabel(isAr),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                ),
              ),
              if (selected)
                Icon(Icons.check_circle, size: 16, color: scheme.primary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHistoryView({
    required BuildContext context,
    required bool isAr,
    required List<QuizAttemptRecord> history,
    required List<InteractiveQuizItem> quizzes,
  }) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: Text(isAr ? 'الكل' : 'All'),
              selected: _historyFilter == null,
              onSelected: (_) => setState(() => _historyFilter = null),
            ),
            for (final st in const <QuizAttemptStatus>[
              QuizAttemptStatus.completed,
              QuizAttemptStatus.inProgress,
              QuizAttemptStatus.abandoned,
            ])
              ChoiceChip(
                label: Text(st.localizedLabel(isAr)),
                selected: _historyFilter == st,
                onSelected: (_) => setState(() => _historyFilter = st),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (history.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                isAr
                    ? 'لا توجد محاولات محفوظة بعد.'
                    : 'No saved quiz attempts yet.',
              ),
            ),
          )
        else
          for (final att in history)
            _buildHistoryCard(context, att, isAr),
      ],
    );
  }

  Widget _buildHistoryCard(
    BuildContext context,
    QuizAttemptRecord att,
    bool isAr,
  ) {
    final dt = DateTime.fromMillisecondsSinceEpoch(
      att.completedAt ?? att.startedAt,
    ).toLocal();
    final dtStr =
        '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

    final isDone = att.status == QuizAttemptStatus.completed;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    att.quizTitle.isEmpty
                        ? (isAr ? 'اختبار تفاعلي' : 'Interactive Quiz')
                        : att.quizTitle,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    isDone
                        ? '${att.scorePercent.toStringAsFixed(0)}%'
                        : att.status.localizedLabel(isAr),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              isAr
                  ? '${att.status.localizedLabel(isAr)} • ${att.correctCount}/${att.totalQuestions} صحيح • ${att.durationSeconds} ث • $dtStr'
                  : '${att.status.localizedLabel(isAr)} • ${att.correctCount}/${att.totalQuestions} correct • ${att.durationSeconds}s • $dtStr',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (isDone)
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => QuizReviewScreen(attemptId: att.id),
                        ),
                      );
                    },
                    icon: const Icon(Icons.fact_check_outlined, size: 18),
                    label: Text(isAr ? 'مراجعة الإجابات' : 'Review'),
                  )
                else
                  FilledButton.icon(
                    onPressed: () async {
                      final q = await ref
                          .read(interactiveQuizRepositoryProvider)
                          .getQuizById(att.quizId);
                      if (q != null && mounted) {
                        await _openQuiz(q, resumeAttemptId: att.id);
                      }
                    },
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: Text(isAr ? 'استكمال' : 'Resume'),
                  ),
                OutlinedButton.icon(
                  onPressed: () => _retakeVariedFromHistory(att.quizId, isAr),
                  icon: const Icon(Icons.shuffle_rounded, size: 18),
                  label: Text(
                    isAr ? 'إعادة بأسئلة مختلفة' : 'Retake Varied',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnalyticsView({
    required BuildContext context,
    required bool isAr,
    required QuizAnalyticsSummary analytics,
  }) {
    if (analytics.completedCount == 0 && analytics.inProgressCount == 0) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            isAr
                ? 'أكمل اختبارًا واحدًا على الأقل لعرض إحصائيات الأداء وتطور الدرجات.'
                : 'Complete at least one quiz to see analytics and performance trends.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _statTile(
              context,
              label: isAr ? 'متوسط الدرجات' : 'Average Score',
              value: '${analytics.averageScorePercent.toStringAsFixed(1)}%',
              icon: Icons.trending_up_rounded,
            ),
            _statTile(
              context,
              label: isAr ? 'أفضل نتيجة' : 'Best Score',
              value: '${analytics.bestScorePercent.toStringAsFixed(0)}%',
              icon: Icons.emoji_events_outlined,
            ),
            _statTile(
              context,
              label: isAr ? 'المكتملة' : 'Completed',
              value: '${analytics.completedCount}',
              icon: Icons.task_alt_rounded,
            ),
            _statTile(
              context,
              label: isAr ? 'صحيح / خطأ' : 'Correct / Wrong',
              value: '${analytics.totalCorrect} / ${analytics.totalIncorrect}',
              icon: Icons.check_circle_outline,
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (analytics.performanceByType.isNotEmpty) ...[
          Text(
            isAr ? 'الأداء حسب نوع السؤال' : 'Performance by Question Type',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          for (final entry in analytics.performanceByType.entries)
            _progressRow(
              context,
              title: entry.key.localizedLabel(isAr),
              bucket: entry.value,
            ),
          const SizedBox(height: 16),
        ],
        if (analytics.performanceByTopic.isNotEmpty) ...[
          Text(
            isAr ? 'الأداء حسب الموضوع' : 'Performance by Topic',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          for (final entry in analytics.performanceByTopic.entries)
            _progressRow(
              context,
              title: entry.key,
              bucket: entry.value,
            ),
          const SizedBox(height: 16),
        ],
        if (analytics.timelineTrend.isNotEmpty) ...[
          Text(
            isAr ? 'تطور الأداء عبر الزمن' : 'Score Progression Over Time',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          for (final pt in analytics.timelineTrend.reversed.take(10))
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                dense: true,
                title: Text(pt.quizTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: LinearProgressIndicator(
                  value: (pt.scorePercent / 100.0).clamp(0.0, 1.0),
                ),
                trailing: Text(
                  '${pt.scorePercent.toStringAsFixed(0)}%',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _statTile(
    BuildContext context, {
    required String label,
    required String value,
    required IconData icon,
  }) {
    return SizedBox(
      width: 155,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 6),
              Text(value, style: Theme.of(context).textTheme.titleLarge),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }

  Widget _progressRow(
    BuildContext context, {
    required String title,
    required QuizPerformanceBucket bucket,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              Text(
                '${bucket.accuracyPercent.toStringAsFixed(0)}% (${bucket.correctCount}/${bucket.totalAnswered})',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ],
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: (bucket.accuracyPercent / 100.0).clamp(0.0, 1.0),
          ),
        ],
      ),
    );
  }
}
