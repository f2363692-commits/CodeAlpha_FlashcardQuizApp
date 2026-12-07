import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/localization/l10n/app_localizations.dart';
import '../../../core/motion/motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_skeletons.dart';
import '../../decks/domain/deck_item.dart';
import '../../spaced_repetition/domain/fsrs_models.dart';
import '../../study/presentation/study_session_screen.dart';
import '../domain/flashcard_item.dart';
import 'flashcard_form_screen.dart';

class StudyHomeTab extends ConsumerStatefulWidget {
  const StudyHomeTab({super.key});

  @override
  ConsumerState<StudyHomeTab> createState() => _StudyHomeTabState();
}

class _StudyHomeTabState extends ConsumerState<StudyHomeTab> {
  late final TextEditingController _searchCtrl;

  @override
  void initState() {
    super.initState();
    _searchCtrl = TextEditingController(text: ref.read(searchQueryProvider));
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cardsAsync = ref.watch(filteredFlashcardsProvider);
    final decksAsync = ref.watch(decksStreamProvider);
    final statsAsync = ref.watch(statisticsSummaryProvider);
    final uncategorizedDueAsync = ref.watch(uncategorizedDueCountProvider);
    final selectedDeck = ref.watch(selectedDeckFilterProvider);
    final statusFilter = ref.watch(cardStatusFilterProvider);
    final sortOrder = ref.watch(cardSortOrderProvider);
    final query = ref.watch(searchQueryProvider);

    ref.listen<String>(searchQueryProvider, (_, next) {
      if (_searchCtrl.text != next) {
        _searchCtrl.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: next.length),
        );
      }
    });

    final decks = decksAsync.valueOrNull ?? const <DeckItem>[];
    final int dueCount;
    if (selectedDeck == null) {
      dueCount = statsAsync.valueOrNull?.dueToday ?? 0;
    } else if (selectedDeck == '') {
      dueCount = uncategorizedDueAsync.valueOrNull ?? 0;
    } else {
      dueCount = decks
              .where((d) => d.id == selectedDeck)
              .map((d) => d.dueCount)
              .firstOrNull ??
          0;
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.appTitle),
        actions: [
          PopupMenuButton<CardSortOrder>(
            icon: const Icon(Icons.sort),
            tooltip: l10n.sortNewest,
            initialValue: sortOrder,
            onSelected: (value) =>
                ref.read(cardSortOrderProvider.notifier).state = value,
            itemBuilder: (_) => [
              PopupMenuItem(
                value: CardSortOrder.newest,
                child: Text(l10n.sortNewest),
              ),
              PopupMenuItem(
                value: CardSortOrder.oldest,
                child: Text(l10n.sortOldest),
              ),
              PopupMenuItem(
                value: CardSortOrder.updated,
                child: Text(l10n.sortUpdated),
              ),
              PopupMenuItem(
                value: CardSortOrder.due,
                child: Text(l10n.sortDue),
              ),
              PopupMenuItem(
                value: CardSortOrder.alphabetical,
                child: Text(l10n.sortAlphabetical),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'fab_add_card',
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => FlashcardFormScreen(
                initialDeckId:
                    (selectedDeck != null && selectedDeck.isNotEmpty)
                        ? selectedDeck
                        : null,
              ),
            ),
          );
        },
        icon: const Icon(Icons.add),
        label: Text(l10n.addCard),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => StudySessionScreen(
                            mode: StudySessionMode.linear,
                            deckId: selectedDeck,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.play_arrow_outlined),
                    label: Text(l10n.studyAllCards),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => StudySessionScreen(
                            mode: StudySessionMode.fsrsDue,
                            deckId: selectedDeck,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.schedule),
                    label: Text('${l10n.studyDueCards} ($dueCount)'),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: LiveSearchBar(
              controller: _searchCtrl,
              hintText: l10n.searchHint,
              query: query,
              matchCount: cardsAsync.valueOrNull?.length,
              matchCountLabel: cardsAsync.valueOrNull != null
                  ? l10n.matchesCountLabel(cardsAsync.valueOrNull!.length)
                  : null,
              onChanged: (value) =>
                  ref.read(searchQueryProvider.notifier).state = value,
              onClear: () {
                _searchCtrl.clear();
                ref.read(searchQueryProvider.notifier).state = '';
              },
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _buildDeckDropdownChip(
                  context,
                  ref,
                  l10n,
                  decksAsync.valueOrNull ?? const [],
                  selectedDeck,
                ),
                const SizedBox(width: 8),
                for (final filter in CardFilterStatus.values)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: FilterChip(
                      selected: statusFilter == filter,
                      label: Text(_filterLabel(l10n, filter)),
                      onSelected: (_) => ref
                          .read(cardStatusFilterProvider.notifier)
                          .state = filter,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: cardsAsync.when(
              skipLoadingOnReload: true,
              data: (cards) {
                if (cards.isEmpty) {
                  final hasFilters = query.trim().isNotEmpty ||
                      statusFilter != CardFilterStatus.all ||
                      selectedDeck != null;
                  return _EmptyCardsView(
                    isFiltered: hasFilters,
                    onClearFilters: () {
                      _searchCtrl.clear();
                      ref.read(searchQueryProvider.notifier).state = '';
                      ref.read(cardStatusFilterProvider.notifier).state =
                          CardFilterStatus.all;
                      ref.read(selectedDeckFilterProvider.notifier).state =
                          null;
                    },
                    onAddCard: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const FlashcardFormScreen(),
                        ),
                      );
                    },
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  itemCount: cards.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final card = cards[index];
                    return _FlashcardTile(
                      card: card,
                      decks: decksAsync.valueOrNull ?? const [],
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => StudySessionScreen(
                              mode: StudySessionMode.linear,
                              deckId: selectedDeck,
                              initialCardId: card.id,
                              initialQuery: query,
                              filter: statusFilter,
                              sort: sortOrder,
                            ),
                          ),
                        );
                      },
                    );
                  },
                );
              },
              loading: () => const StudyHomeCardsSkeleton(),
              error: (err, _) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l10n.errorGeneric),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: () => ref.invalidate(filteredFlashcardsProvider),
                      child: Text(l10n.retry),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeckDropdownChip(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    List<DeckItem> decks,
    String? selectedDeck,
  ) {
    String label = l10n.allDecks;
    if (selectedDeck == '') {
      label = l10n.uncategorized;
    } else if (selectedDeck != null) {
      for (final d in decks) {
        if (d.id == selectedDeck) {
          label = d.name;
          break;
        }
      }
    }

    return PopupMenuButton<String?>(
      onSelected: (val) =>
          ref.read(selectedDeckFilterProvider.notifier).state = val,
      itemBuilder: (_) => [
        PopupMenuItem<String?>(
          value: null,
          child: Text(l10n.allDecks),
        ),
        PopupMenuItem<String?>(
          value: '',
          child: Text(l10n.uncategorized),
        ),
        for (final deck in decks)
          PopupMenuItem<String?>(
            value: deck.id,
            child: Text(deck.name),
          ),
      ],
      child: InputChip(
        avatar: const Icon(Icons.folder_outlined, size: 18),
        label: Text(label),
        selected: selectedDeck != null,
        onPressed: null,
      ),
    );
  }

  String _filterLabel(AppLocalizations l10n, CardFilterStatus filter) {
    return switch (filter) {
      CardFilterStatus.all => l10n.filterAll,
      CardFilterStatus.newCard => l10n.filterNew,
      CardFilterStatus.due => l10n.filterDue,
      CardFilterStatus.overdue => l10n.filterOverdue,
      CardFilterStatus.learning => l10n.filterLearning,
    };
  }
}

class _FlashcardTile extends ConsumerWidget {
  const _FlashcardTile({
    required this.card,
    required this.decks,
    required this.onTap,
  });

  final FlashcardItem card;
  final List<DeckItem> decks;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final semantic = context.semanticColors;
    final isDue = !card.fsrsState.dueAt.isAfter(DateTime.now().toUtc());
    final statusColor = _statusColor(semantic, card.fsrsState.state, isDue);

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      card.question,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (action) async {
                      if (action == 'edit') {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                FlashcardFormScreen(existingCard: card),
                          ),
                        );
                      } else if (action == 'move') {
                        await _showMoveDeckDialog(context, ref, l10n);
                      } else if (action == 'delete') {
                        await _confirmDelete(context, ref, l10n);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'edit', child: Text(l10n.edit)),
                      PopupMenuItem(
                        value: 'move',
                        child: Text(l10n.moveToDeck),
                      ),
                      PopupMenuItem(value: 'delete', child: Text(l10n.delete)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.folder_outlined, size: 15),
                    label: Text(card.deckName ?? l10n.uncategorized),
                  ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(
                      isDue ? Icons.schedule : Icons.check_circle_outline,
                      size: 15,
                      color: statusColor,
                    ),
                    label: Text(
                      _stateLabel(l10n, card.fsrsState.state, isDue),
                      style: TextStyle(color: statusColor),
                    ),
                  ),
                  if (card.imageMedia != null)
                    const Icon(Icons.image_outlined, size: 18),
                  if (card.audioMedia != null)
                    const Icon(Icons.audiotrack_outlined, size: 18),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _stateLabel(
    AppLocalizations l10n,
    FsrsCardState state,
    bool isDue,
  ) {
    if (state == FsrsCardState.newCard) return l10n.filterNew;
    if (isDue) return l10n.filterDue;
    if (state == FsrsCardState.learning || state == FsrsCardState.relearning) {
      return l10n.filterLearning;
    }
    return l10n.statusScheduled;
  }

  Color _statusColor(
    AppSemanticColors semantic,
    FsrsCardState state,
    bool isDue,
  ) {
    if (state == FsrsCardState.newCard) return semantic.ratingEasy;
    if (isDue) return semantic.ratingHard;
    if (state == FsrsCardState.learning || state == FsrsCardState.relearning) {
      return semantic.ratingAgain;
    }
    return semantic.ratingGood;
  }

  Future<void> _showMoveDeckDialog(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) async {
    final target = await showDialog<String?>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(l10n.moveToDeck),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(ctx).pop(''),
            child: Text(l10n.uncategorized),
          ),
          for (final d in decks)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(d.id),
              child: Text(d.name),
            ),
        ],
      ),
    );
    if (target == null) return;
    try {
      await ref.read(flashcardRepositoryProvider).moveFlashcardToDeck(
            cardId: card.id,
            deckId: target.isEmpty ? null : target,
          );
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.errorGeneric)));
      }
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.deleteCard),
        content: Text(l10n.deleteCardConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      try {
        await ref.read(flashcardRepositoryProvider).deleteFlashcard(card.id);
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(l10n.errorGeneric)));
        }
      }
    }
  }
}

class _EmptyCardsView extends StatelessWidget {
  const _EmptyCardsView({
    required this.isFiltered,
    required this.onClearFilters,
    required this.onAddCard,
  });

  final bool isFiltered;
  final VoidCallback onClearFilters;
  final VoidCallback onAddCard;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isFiltered ? Icons.search_off : Icons.style_outlined,
              size: 64,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              isFiltered ? l10n.emptySearchTitle : l10n.emptyCardsTitle,
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              isFiltered ? l10n.emptySearchSubtitle : l10n.emptyCardsSubtitle,
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: isFiltered ? onClearFilters : onAddCard,
              child: Text(isFiltered ? l10n.filterAll : l10n.addCard),
            ),
          ],
        ),
      ),
    );
  }
}
