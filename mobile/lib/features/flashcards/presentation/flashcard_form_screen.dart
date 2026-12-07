import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/providers.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../../core/localization/l10n/app_localizations.dart';
import '../../../core/widgets/shimmer_skeleton.dart';
import '../../media/data/media_storage_service.dart';
import '../../media/presentation/card_media_widgets.dart';
import '../domain/flashcard_item.dart';

/// Create or edit a flashcard with explicit Save/Cancel (BR-01, BR-02, BR-03)
/// and validated image/audio attachments (FR-MEDIA-01..04).
class FlashcardFormScreen extends ConsumerStatefulWidget {
  const FlashcardFormScreen({
    super.key,
    this.existingCard,
    this.initialDeckId,
  });

  final FlashcardItem? existingCard;
  final String? initialDeckId;

  @override
  ConsumerState<FlashcardFormScreen> createState() =>
      _FlashcardFormScreenState();
}

class _FlashcardFormScreenState extends ConsumerState<FlashcardFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _questionCtrl;
  late final TextEditingController _answerCtrl;
  String? _selectedDeckId;

  final List<CardMediaItem> _existingMedia = [];
  final List<String> _removedMediaIds = [];
  final List<StagedMediaFile> _stagedNewMedia = [];
  bool _isSaving = false;
  bool _isDirty = false;

  bool get _isEditing => widget.existingCard != null;

  @override
  void initState() {
    super.initState();
    _questionCtrl =
        TextEditingController(text: widget.existingCard?.question ?? '');
    _answerCtrl =
        TextEditingController(text: widget.existingCard?.answer ?? '');
    _selectedDeckId = widget.existingCard?.deckId ?? widget.initialDeckId;
    if (widget.existingCard != null) {
      _existingMedia.addAll(widget.existingCard!.media);
    }
    _questionCtrl.addListener(_recomputeDirty);
    _answerCtrl.addListener(_recomputeDirty);
  }

  void _recomputeDirty() {
    final initialQuestion = widget.existingCard?.question ?? '';
    final initialAnswer = widget.existingCard?.answer ?? '';
    final initialDeck = widget.existingCard?.deckId ?? widget.initialDeckId;
    final nextDirty = _questionCtrl.text != initialQuestion ||
        _answerCtrl.text != initialAnswer ||
        _selectedDeckId != initialDeck ||
        _removedMediaIds.isNotEmpty ||
        _stagedNewMedia.isNotEmpty;
    if (nextDirty != _isDirty && mounted) {
      setState(() => _isDirty = nextDirty);
    }
  }

  @override
  void dispose() {
    _questionCtrl.removeListener(_recomputeDirty);
    _answerCtrl.removeListener(_recomputeDirty);
    _questionCtrl.dispose();
    _answerCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final l10n = AppLocalizations.of(context);
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery);
      if (picked == null) return;
      final staged = await ref.read(mediaStorageServiceProvider).importFile(
            sourcePath: picked.path,
            mediaType: MediaType.image,
          );
      setState(() => _stagedNewMedia.add(staged));
      _recomputeDirty();
    } on MediaValidationException catch (e) {
      _showError('${l10n.mediaInvalidType} (${e.message})');
    } catch (_) {
      _showError(l10n.errorGeneric);
    }
  }

  Future<void> _pickAudio() async {
    final l10n = AppLocalizations.of(context);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['mp3', 'm4a', 'wav', 'ogg'],
      );
      final path = result?.files.firstOrNull?.path;
      if (path == null) return;
      final staged = await ref.read(mediaStorageServiceProvider).importFile(
            sourcePath: path,
            mediaType: MediaType.audio,
          );
      setState(() => _stagedNewMedia.add(staged));
      _recomputeDirty();
    } on MediaValidationException catch (e) {
      _showError('${l10n.mediaInvalidType} (${e.message})');
    } catch (_) {
      _showError(l10n.errorGeneric);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _isSaving = true);
    try {
      final repo = ref.read(flashcardRepositoryProvider);
      if (_isEditing) {
        await repo.updateFlashcard(
          id: widget.existingCard!.id,
          question: _questionCtrl.text,
          answer: _answerCtrl.text,
          deckId: _selectedDeckId,
          newAttachments: _stagedNewMedia,
          removedMediaIds: _removedMediaIds,
        );
      } else {
        await repo.createFlashcard(
          question: _questionCtrl.text,
          answer: _answerCtrl.text,
          deckId: _selectedDeckId,
          attachments: _stagedNewMedia,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ValidationException catch (e) {
      _showError(e.message);
    } catch (_) {
      if (mounted) _showError(AppLocalizations.of(context).errorGeneric);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _cancel() async {
    if (_isSaving) return;
    if (_isDirty) {
      final l10n = AppLocalizations.of(context);
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.discardChangesTitle),
          content: Text(l10n.discardChangesBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.discard),
            ),
          ],
        ),
      );
      if (discard != true) return;
    }

    final storage = ref.read(mediaStorageServiceProvider);
    for (final staged in _stagedNewMedia) {
      await storage.deleteLocalFileIfExists(staged.localPath);
    }
    if (mounted) Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final decksAsync = ref.watch(decksStreamProvider);

    return PopScope(
      canPop: !_isDirty && !_isSaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _cancel();
        }
      },
      child: Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? l10n.editCard : l10n.addCard),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: l10n.cancel,
          onPressed: _isSaving ? null : _cancel,
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextFormField(
                controller: _questionCtrl,
                minLines: 3,
                maxLines: 6,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  labelText: l10n.questionLabel,
                  hintText: l10n.questionHint,
                  alignLabelWithHint: true,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return l10n.validationQuestionRequired;
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _answerCtrl,
                minLines: 3,
                maxLines: 6,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  labelText: l10n.answerLabel,
                  hintText: l10n.answerHint,
                  alignLabelWithHint: true,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return l10n.validationAnswerRequired;
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              decksAsync.when(
                data: (decks) {
                  final validDeckIds = {for (final d in decks) d.id};
                  final currentDeckId =
                      validDeckIds.contains(_selectedDeckId)
                          ? _selectedDeckId
                          : null;
                  return DropdownButtonFormField<String?>(
                    initialValue: currentDeckId,
                    decoration: InputDecoration(
                      labelText: l10n.deckLabel,
                      prefixIcon: const Icon(Icons.folder_outlined),
                    ),
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(l10n.uncategorized),
                      ),
                      for (final deck in decks)
                        DropdownMenuItem<String?>(
                          value: deck.id,
                          child: Text(deck.name),
                        ),
                    ],
                    onChanged: (val) {
                      setState(() => _selectedDeckId = val);
                      _recomputeDirty();
                    },
                  );
                },
                loading: () => const ShimmerEffect(
                  child: SkeletonBox(
                    height: 54,
                    borderRadius: 14,
                  ),
                ),
                error: (_, _) => const SizedBox.shrink(),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _isSaving ? null : _pickImage,
                    icon: const Icon(Icons.image_outlined),
                    label: Text(l10n.attachImage),
                  ),
                  OutlinedButton.icon(
                    onPressed: _isSaving ? null : _pickAudio,
                    icon: const Icon(Icons.audiotrack_outlined),
                    label: Text(l10n.attachAudio),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              for (final item in _existingMedia)
                _AttachmentPreviewCard(
                  mediaType: item.mediaType,
                  localPath: item.localPath,
                  name: item.originalName,
                  onRemove: () {
                    setState(() {
                      _existingMedia.removeWhere((m) => m.id == item.id);
                      _removedMediaIds.add(item.id);
                    });
                    _recomputeDirty();
                  },
                ),
              for (var i = 0; i < _stagedNewMedia.length; i++)
                _AttachmentPreviewCard(
                  mediaType: _stagedNewMedia[i].mediaType,
                  localPath: _stagedNewMedia[i].localPath,
                  name: _stagedNewMedia[i].originalName,
                  onRemove: () async {
                    final removed = _stagedNewMedia.removeAt(i);
                    setState(() {});
                    _recomputeDirty();
                    await ref
                        .read(mediaStorageServiceProvider)
                        .deleteLocalFileIfExists(removed.localPath);
                  },
                ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isSaving ? null : _cancel,
                      child: Text(l10n.cancel),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _isSaving ? null : _save,
                      child: _isSaving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(l10n.save),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }
}

class _AttachmentPreviewCard extends StatelessWidget {
  const _AttachmentPreviewCard({
    required this.mediaType,
    required this.localPath,
    required this.name,
    required this.onRemove,
  });

  final MediaType mediaType;
  final String localPath;
  final String name;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  mediaType == MediaType.image
                      ? Icons.image_outlined
                      : Icons.audiotrack_outlined,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton.icon(
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline),
                  label: Text(l10n.removeMedia),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (mediaType == MediaType.image)
              CardImagePreview(localPath: localPath, maxHeight: 180)
            else
              CardAudioPlayer(localPath: localPath, label: name),
          ],
        ),
      ),
    );
  }
}
