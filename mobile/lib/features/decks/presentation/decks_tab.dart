import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../../core/localization/l10n/app_localizations.dart';
import '../../../core/motion/motion.dart';
import '../../../core/widgets/app_skeletons.dart';
import '../../flashcards/presentation/flashcard_form_screen.dart';
import '../../study/presentation/study_session_screen.dart';
import '../domain/deck_item.dart';

const List<int> _deckPalette = [
  0xFF1E5AA8,
  0xFF0E7C66,
  0xFF7C3AED,
  0xFFD97706,
  0xFFDC2626,
  0xFF0284C7,
];

class DecksTab extends ConsumerWidget {
  const DecksTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final decksAsync = ref.watch(decksStreamProvider);
    final uncategorizedAsync = ref.watch(uncategorizedCountProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.navDecks),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'fab_add_deck',
        onPressed: () => _showDeckDialog(context, ref, l10n),
        icon: const Icon(Icons.create_new_folder_outlined),
        label: Text(l10n.addDeck),
      ),
      body: decksAsync.when(
        skipLoadingOnReload: true,
        data: (decks) {
          final uncategorizedCount = uncategorizedAsync.valueOrNull ?? 0;
          if (decks.isEmpty && uncategorizedCount == 0) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.folder_outlined,
                      size: 64,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      l10n.emptyDecksTitle,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.emptyDecksSubtitle,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: () => _showDeckDialog(context, ref, l10n),
                      child: Text(l10n.addDeck),
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              if (uncategorizedCount > 0)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: const CircleAvatar(
                      child: Icon(Icons.inbox_outlined),
                    ),
                    title: Text(l10n.uncategorized),
                    subtitle: Text(l10n.cardsCountLabel(uncategorizedCount)),
                    trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => DeckDetailScreen(
                            deckId: '',
                            title: l10n.uncategorized,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              for (final deck in decks)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: Color(deck.colorValue),
                      child: const Icon(Icons.folder, color: Colors.white),
                    ),
                    title: Text(deck.name),
                    subtitle: Text(
                      [
                        l10n.cardsCountLabel(deck.cardCount),
                        l10n.dueCountLabel(deck.dueCount),
                        if (deck.description.isNotEmpty) deck.description,
                      ].join(' • '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: PopupMenuButton<String>(
                      onSelected: (action) {
                        if (action == 'edit') {
                          _showDeckDialog(context, ref, l10n, existing: deck);
                        } else if (action == 'delete') {
                          _confirmDeleteDeck(context, ref, l10n, deck);
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'edit', child: Text(l10n.edit)),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(l10n.delete),
                        ),
                      ],
                    ),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => DeckDetailScreen(
                            deckId: deck.id,
                            title: deck.name,
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          );
        },
        loading: () => const DecksListSkeleton(),
        error: (_, _) => Center(child: Text(l10n.errorGeneric)),
      ),
    );
  }

  Future<void> _showDeckDialog(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n, {
    DeckItem? existing,
  }) async {
    final result = await showDialog<_DeckDialogResult>(
      context: context,
      builder: (_) => _DeckDialogContent(
        existing: existing,
        l10n: l10n,
      ),
    );

    if (result == null) return;
    try {
      final repo = ref.read(deckRepositoryProvider);
      if (existing == null) {
        await repo.createDeck(
          name: result.name,
          description: result.description,
          colorValue: result.colorValue,
        );
      } else {
        await repo.updateDeck(
          id: existing.id,
          name: result.name,
          description: result.description,
          colorValue: result.colorValue,
        );
      }
    } on ValidationException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.errorGeneric)));
      }
    }
  }

  Future<void> _confirmDeleteDeck(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    DeckItem deck,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.deleteDeck),
        content: Text(l10n.deleteDeckConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          HoldToDeleteButton(
            label: l10n.holdToDeleteHint,
            onConfirmed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      try {
        await ref.read(deckRepositoryProvider).deleteDeck(deck.id);
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(l10n.errorGeneric)));
        }
      }
    }
  }
}

/// Scoped deck view allowing deck-specific Linear Study or FSRS Review
/// (FR-DECK-07).
class DeckDetailScreen extends ConsumerWidget {
  const DeckDetailScreen({
    super.key,
    required this.deckId,
    required this.title,
  });

  final String deckId;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final cardsStream = ref
        .watch(flashcardRepositoryProvider)
        .watchFlashcards(deckId: deckId);

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      floatingActionButton: deckId.isEmpty
          ? null
          : FloatingActionButton.extended(
              heroTag: 'fab_deck_add_card',
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => FlashcardFormScreen(initialDeckId: deckId),
                  ),
                );
              },
              icon: const Icon(Icons.add),
              label: Text(l10n.addCard),
            ),
      body: StreamBuilder(
        stream: cardsStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const DeckDetailSkeleton();
          }
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l10n.errorGeneric),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: () => ref.invalidate(flashcardRepositoryProvider),
                    child: Text(l10n.retry),
                  ),
                ],
              ),
            );
          }
          final cards = snapshot.data ?? const [];
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: cards.isEmpty
                            ? null
                            : () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => StudySessionScreen(
                                      mode: StudySessionMode.linear,
                                      deckId: deckId,
                                      title: title,
                                    ),
                                  ),
                                );
                              },
                        icon: const Icon(Icons.play_arrow),
                        label: Text(l10n.startLinearStudy),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: cards.isEmpty
                            ? null
                            : () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => StudySessionScreen(
                                      mode: StudySessionMode.fsrsDue,
                                      deckId: deckId,
                                      title: title,
                                    ),
                                  ),
                                );
                              },
                        icon: const Icon(Icons.schedule),
                        label: Text(l10n.startFsrsReview),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: cards.isEmpty
                    ? Center(child: Text(l10n.emptyCardsTitle))
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 88),
                        itemCount: cards.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final card = cards[index];
                          return Card(
                            child: ListTile(
                              title: Text(
                                card.question,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                card.answer,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => StudySessionScreen(
                                      mode: StudySessionMode.linear,
                                      deckId: deckId,
                                      title: title,
                                      initialCardId: card.id,
                                    ),
                                  ),
                                );
                              },
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DeckDialogResult {
  const _DeckDialogResult({
    required this.name,
    required this.description,
    required this.colorValue,
  });

  final String name;
  final String description;
  final int colorValue;
}

class _DeckDialogContent extends StatefulWidget {
  const _DeckDialogContent({
    required this.l10n,
    this.existing,
  });

  final AppLocalizations l10n;
  final DeckItem? existing;

  @override
  State<_DeckDialogContent> createState() => _DeckDialogContentState();
}

class _DeckDialogContentState extends State<_DeckDialogContent> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late int _selectedColor;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _descCtrl = TextEditingController(text: widget.existing?.description ?? '');
    _selectedColor = widget.existing?.colorValue ?? _deckPalette.first;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    _submitting = true;
    Navigator.of(context).pop(
      _DeckDialogResult(
        name: _nameCtrl.text,
        description: _descCtrl.text,
        colorValue: _selectedColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    return AlertDialog(
      title: Text(widget.existing == null ? l10n.addDeck : l10n.editDeck),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: _nameCtrl,
                decoration: InputDecoration(labelText: l10n.deckNameLabel),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? l10n.validationDeckNameRequired
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _descCtrl,
                decoration: InputDecoration(
                  labelText: l10n.deckDescriptionLabel,
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 14),
              Text(
                l10n.deckColorLabel,
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  for (final colorVal in _deckPalette)
                    InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => setState(() => _selectedColor = colorVal),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: Color(colorVal),
                          shape: BoxShape.circle,
                          border: _selectedColor == colorVal
                              ? Border.all(
                                  color:
                                      Theme.of(context).colorScheme.onSurface,
                                  width: 2.5,
                                )
                              : null,
                        ),
                        child: _selectedColor == colorVal
                            ? const Icon(
                                Icons.check,
                                size: 16,
                                color: Colors.white,
                              )
                            : null,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
