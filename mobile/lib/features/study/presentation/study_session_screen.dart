import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/providers.dart';
import '../../../core/localization/l10n/app_localizations.dart';
import '../../../core/motion/motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_skeletons.dart';
import '../../flashcards/domain/flashcard_item.dart';
import '../../flashcards/presentation/flashcard_form_screen.dart';
import '../../media/presentation/card_media_widgets.dart';
import '../../spaced_repetition/domain/fsrs_models.dart';
import '../data/study_repository.dart';

enum StudySessionMode {
  linear,
  fsrsDue,
}

/// Interactive study & review session supporting both CodeAlpha linear study
/// (Show Answer + Previous/Next, BR-06..08) and FSRS spaced repetition
/// (Again / Hard / Good / Easy, FR-FSRS-01..05).
class StudySessionScreen extends ConsumerStatefulWidget {
  const StudySessionScreen({
    super.key,
    required this.mode,
    this.deckId,
    this.title,
    this.initialCardId,
    this.initialQuery = '',
    this.filter,
    this.sort,
  });

  final StudySessionMode mode;
  final String? deckId;
  final String? title;
  final String? initialCardId;
  final String initialQuery;
  final CardFilterStatus? filter;
  final CardSortOrder? sort;

  @override
  ConsumerState<StudySessionScreen> createState() => _StudySessionScreenState();
}

class _StudySessionScreenState extends ConsumerState<StudySessionScreen> {
  List<FlashcardItem> _cards = [];
  int _currentIndex = 0;
  bool _answerVisible = false;
  bool _isLoading = true;
  bool _hasLoadError = false;
  bool _isRating = false;
  int _loadGeneration = 0;
  bool _disposed = false;
  String? _sessionId;
  int _reviewedCount = 0;
  bool _sessionCompleted = false;
  late final StudyRepository _studyRepo;

  @override
  void initState() {
    super.initState();
    _studyRepo = ref.read(studyRepositoryProvider);
    _loadSession();
  }

  @override
  void dispose() {
    _disposed = true;
    final sessionId = _sessionId;
    if (sessionId != null) {
      _studyRepo.endSession(sessionId).catchError((_) {});
    }
    super.dispose();
  }

  Future<void> _loadSession() async {
    final generation = ++_loadGeneration;
    setState(() {
      _isLoading = true;
      _hasLoadError = false;
    });
    try {
      final cards = await _studyRepo.loadStudyCards(
        deckId: widget.deckId,
        dueOnly: widget.mode == StudySessionMode.fsrsDue,
        query: widget.initialQuery,
        filter: widget.filter,
        sort: widget.sort,
      );
      if (_disposed || !mounted || generation != _loadGeneration) return;
      final sessionId = await _studyRepo.startSession(
        deckId: widget.deckId,
        mode: widget.mode == StudySessionMode.fsrsDue ? 'fsrs_due' : 'linear',
      );
      if (_disposed || !mounted || generation != _loadGeneration) {
        await _studyRepo.endSession(sessionId).catchError((_) {});
        return;
      }
      var startIndex = 0;
      if (widget.initialCardId != null) {
        final idx = cards.indexWhere((c) => c.id == widget.initialCardId);
        if (idx >= 0) startIndex = idx;
      }

      setState(() {
        _cards = cards;
        _currentIndex = startIndex;
        _sessionId = sessionId;
        _answerVisible = false;
        _isLoading = false;
        _hasLoadError = false;
        _sessionCompleted = false;
      });
    } catch (_) {
      if (_disposed || !mounted || generation != _loadGeneration) return;
      setState(() {
        _isLoading = false;
        _hasLoadError = true;
      });
    }
  }

  void _goToIndex(int index) {
    if (index < 0 || index >= _cards.length) return;
    setState(() {
      _currentIndex = index;
      // BR-07: moving to another card always hides the answer.
      _answerVisible = false;
    });
  }

  Future<void> _rateCard(FsrsRating rating) async {
    if (_isRating || _currentIndex < 0 || _currentIndex >= _cards.length) {
      return;
    }
    setState(() => _isRating = true);
    final card = _cards[_currentIndex];
    final config = ref.read(settingsControllerProvider).toFsrsConfig();
    try {
      final outcome = await ref.read(studyRepositoryProvider).recordReview(
            card: card,
            rating: rating,
            config: config,
            sessionId: _sessionId,
          );

      if (!mounted) return;
      setState(() {
        _reviewedCount++;
        _answerVisible = false;
        if (rating == FsrsRating.again) {
          // Re-queue failed card with its updated FSRS state so subsequent
          // previews/reviews in the same session do not use stale state (DEF-002).
          _cards.removeAt(_currentIndex);
          _cards.add(card.copyWith(fsrsState: outcome.nextState));
        } else {
          _cards.removeAt(_currentIndex);
        }
        if (_cards.isEmpty) {
          _sessionCompleted = true;
        } else if (_currentIndex >= _cards.length) {
          _currentIndex = _cards.length - 1;
        }
      });
    } catch (_) {
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.errorGeneric)),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isRating = false);
      }
    }
  }

  Future<void> _editCurrentCard() async {
    if (_cards.isEmpty) return;
    final current = _cards[_currentIndex];
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FlashcardFormScreen(existingCard: current),
      ),
    );
    if (saved == true && mounted) {
      final refreshed =
          await ref.read(flashcardRepositoryProvider).getById(current.id);
      if (refreshed != null && mounted) {
        setState(() {
          _cards[_currentIndex] = refreshed;
        });
      }
    }
  }

  Future<void> _deleteCurrentCard() async {
    if (_cards.isEmpty) return;
    final l10n = AppLocalizations.of(context);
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
    if (confirmed != true) return;

    final removed = _cards[_currentIndex];
    try {
      await ref.read(flashcardRepositoryProvider).deleteFlashcard(removed.id);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.errorGeneric)),
        );
      }
      return;
    }
    if (!mounted) return;

    // FR-CARD-10: safely move to valid neighbor or completion/empty state.
    setState(() {
      _cards.removeAt(_currentIndex);
      _answerVisible = false;
      if (_cards.isEmpty && _reviewedCount > 0) {
        _sessionCompleted = true;
      } else if (_currentIndex >= _cards.length && _cards.isNotEmpty) {
        _currentIndex = _cards.length - 1;
      }
    });
  }

  String _formatInterval(AppLocalizations l10n, Duration d) {
    if (d.inMinutes < 60) return l10n.unitMin(d.inMinutes.clamp(1, 59));
    if (d.inHours < 24) return l10n.unitHour(d.inHours);
    final days = (d.inHours / 24).round();
    if (days < 30) return l10n.unitDay(days);
    if (days < 365) return l10n.unitMonth((days / 30).round());
    return l10n.unitYear((days / 365).toStringAsFixed(1));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final appBarTitle = widget.title ??
        (widget.mode == StudySessionMode.fsrsDue
            ? l10n.studyDueCards
            : l10n.studyAllCards);

    return Scaffold(
      appBar: AppBar(
        title: Text(appBarTitle),
        actions: [
          if (_cards.isNotEmpty && !_sessionCompleted) ...[
            ShareBloomButton(
              tooltip: l10n.shareCard,
              onPressed: () async {
                final card = _cards[_currentIndex];
                await SharePlus.instance.share(
                  ShareParams(text: '${card.question}\n\n${card.answer}'),
                );
              },
            ),
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: l10n.editCard,
              onPressed: _isRating ? null : _editCurrentCard,
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: l10n.deleteCard,
              onPressed: _isRating ? null : _deleteCurrentCard,
            ),
          ],
        ],
      ),
      body: SafeArea(
        child: _buildBody(context, l10n),
      ),
    );
  }

  Widget _buildBody(BuildContext context, AppLocalizations l10n) {
    if (_isLoading) {
      return const StudySessionSkeleton();
    }

    if (_hasLoadError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 56,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(
                l10n.errorGeneric,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _loadSession,
                icon: const Icon(Icons.refresh),
                label: Text(l10n.retry),
              ),
            ],
          ),
        ),
      );
    }

    if (_sessionCompleted) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: MetaballShaderBanner(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.check_circle_outline,
                  size: 72,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.sessionCompleteTitle,
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.sessionCompleteSubtitle(_reviewedCount),
                  style: Theme.of(context).textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.done),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_cards.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.mode == StudySessionMode.fsrsDue
                    ? Icons.celebration_outlined
                    : Icons.style_outlined,
                size: 64,
                color: Theme.of(context).colorScheme.secondary,
              ),
              const SizedBox(height: 16),
              Text(
                widget.mode == StudySessionMode.fsrsDue
                    ? l10n.emptyDueTitle
                    : l10n.emptyCardsTitle,
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                widget.mode == StudySessionMode.fsrsDue
                    ? l10n.emptyDueSubtitle
                    : l10n.emptyCardsSubtitle,
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              if (widget.mode == StudySessionMode.fsrsDue) ...[
                const SizedBox(height: 20),
                FilledButton.tonal(
                  onPressed: () {
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute(
                        builder: (_) => StudySessionScreen(
                          mode: StudySessionMode.linear,
                          deckId: widget.deckId,
                          title: widget.title,
                        ),
                      ),
                    );
                  },
                  child: Text(l10n.startLinearStudy),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final card = _cards[_currentIndex];
    final config = ref.watch(settingsControllerProvider).toFsrsConfig();
    final engine = ref.watch(spacedRepetitionEngineProvider);
    final previews = _answerVisible && widget.mode == StudySessionMode.fsrsDue
        ? engine.previewAll(
            current: card.fsrsState,
            now: DateTime.now().toUtc(),
            config: config,
          )
        : null;

    return Column(
      children: [
        AnimatedStepper(
          currentStep: _currentIndex,
          totalSteps: _cards.length,
          leading: card.deckName != null
              ? Chip(
                  avatar: const Icon(Icons.folder_outlined, size: 16),
                  label: Text(card.deckName!),
                )
              : Chip(
                  label: Text(l10n.uncategorized),
                ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                l10n.questionLabel,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelMedium
                                    ?.copyWith(
                                      color:
                                          Theme.of(context).colorScheme.primary,
                                    ),
                              ),
                            ),
                            LiquidCopyButton(
                              textToCopy: card.question,
                              copyLabel: l10n.copyText,
                              copiedLabel: l10n.copiedLabel,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SelectableText(
                          card.question,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        if (card.imageMedia != null) ...[
                          const SizedBox(height: 16),
                          CardImagePreview(localPath: card.imageMedia!.localPath),
                        ],
                        if (card.audioMedia != null) ...[
                          const SizedBox(height: 16),
                          CardAudioPlayer(
                            localPath: card.audioMedia!.localPath,
                            label: card.audioMedia!.originalName,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (!_answerVisible)
                  FilledButton.icon(
                    onPressed: () => setState(() => _answerVisible = true),
                    icon: const Icon(Icons.visibility_outlined),
                    label: Text(l10n.showAnswer),
                  )
                else
                  Card(
                    color: Theme.of(context)
                        .colorScheme
                        .secondaryContainer
                        .withValues(alpha: 0.45),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  l10n.answerLabel,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelMedium
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .secondary,
                                      ),
                                ),
                              ),
                              if (widget.mode == StudySessionMode.linear)
                                TextButton.icon(
                                  onPressed: () =>
                                      setState(() => _answerVisible = false),
                                  icon: const Icon(
                                    Icons.visibility_off_outlined,
                                    size: 18,
                                  ),
                                  label: Text(l10n.hideAnswer),
                                ),
                              LiquidCopyButton(
                                textToCopy: card.answer,
                                copyLabel: l10n.copyText,
                                copiedLabel: l10n.copiedLabel,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SelectableText(
                            card.answer,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        _buildBottomControls(context, l10n, previews),
      ],
    );
  }

  Widget _buildBottomControls(
    BuildContext context,
    AppLocalizations l10n,
    Map<FsrsRating, FsrsReviewOutcome>? previews,
  ) {
    if (widget.mode == StudySessionMode.fsrsDue && previews != null) {
      final semantic = context.semanticColors;
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
        child: Row(
          children: [
            _RatingButton(
              label: l10n.ratingAgain,
              interval: _formatInterval(
                l10n,
                previews[FsrsRating.again]!.intervalDuration,
              ),
              icon: Icons.replay,
              color: semantic.ratingAgain,
              onPressed: _isRating ? null : () => _rateCard(FsrsRating.again),
            ),
            const SizedBox(width: 6),
            _RatingButton(
              label: l10n.ratingHard,
              interval: _formatInterval(
                l10n,
                previews[FsrsRating.hard]!.intervalDuration,
              ),
              icon: Icons.trending_flat,
              color: semantic.ratingHard,
              onPressed: _isRating ? null : () => _rateCard(FsrsRating.hard),
            ),
            const SizedBox(width: 6),
            _RatingButton(
              label: l10n.ratingGood,
              interval: _formatInterval(
                l10n,
                previews[FsrsRating.good]!.intervalDuration,
              ),
              icon: Icons.check,
              color: semantic.ratingGood,
              onPressed: _isRating ? null : () => _rateCard(FsrsRating.good),
            ),
            const SizedBox(width: 6),
            _RatingButton(
              label: l10n.ratingEasy,
              interval: _formatInterval(
                l10n,
                previews[FsrsRating.easy]!.intervalDuration,
              ),
              icon: Icons.bolt,
              color: semantic.ratingEasy,
              onPressed: _isRating ? null : () => _rateCard(FsrsRating.easy),
            ),
          ],
        ),
      );
    }

    if (widget.mode == StudySessionMode.fsrsDue) {
      return const SizedBox.shrink();
    }

    // Linear navigation controls (CA-FR-03, BR-08).
    final hasPrev = _currentIndex > 0;
    final hasNext = _currentIndex < _cards.length - 1;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: hasPrev ? () => _goToIndex(_currentIndex - 1) : null,
              icon: const Icon(Icons.arrow_back),
              label: Text(l10n.previous),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton.icon(
              onPressed: hasNext ? () => _goToIndex(_currentIndex + 1) : null,
              icon: const Icon(Icons.arrow_forward),
              label: Text(l10n.next),
            ),
          ),
        ],
      ),
    );
  }
}

class _RatingButton extends StatelessWidget {
  const _RatingButton({
    required this.label,
    required this.interval,
    required this.icon,
    required this.color,
    required this.onPressed,
  });

  final String label;
  final String interval;
  final IconData icon;
  final Color color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        button: true,
        label: '$label ($interval)',
        child: FilledButton.tonal(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            side: BorderSide(color: color.withValues(alpha: 0.6)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w600, color: color),
              ),
              Text(
                interval,
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
