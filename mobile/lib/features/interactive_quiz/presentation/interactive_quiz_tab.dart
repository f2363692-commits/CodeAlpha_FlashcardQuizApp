import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../app/providers.dart';
import '../../../core/database/app_database.dart';
import '../../knowledge_base/presentation/document_import_actions.dart';
import '../domain/quiz_models.dart';
import 'quiz_runner_screen.dart';

/// Phase 7 integrated Interactive Quiz tab (Offline-First, 6 question types,
/// difficulty, optional timer, remediation, and strictly isolated from FSRS-5).
class InteractiveQuizTab extends ConsumerStatefulWidget {
  const InteractiveQuizTab({super.key});

  @override
  ConsumerState<InteractiveQuizTab> createState() => _InteractiveQuizTabState();
}

class _InteractiveQuizTabState extends ConsumerState<InteractiveQuizTab> {
  String _difficulty = 'medium';
  int? _timerSeconds = 300;
  int _refreshTick = 0;

  Future<void> _importFile() async {
    final docId = await DocumentImportActions.pickAndImportFile(context, ref);
    if (docId != null && mounted) setState(() => _refreshTick++);
  }

  Future<void> _pasteNotes() async {
    final docId = await DocumentImportActions.showPasteNotesDialog(context, ref);
    if (docId != null && mounted) setState(() => _refreshTick++);
  }

  Future<void> _openQuiz(InteractiveQuizItem quiz) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QuizRunnerScreen(quiz: quiz),
      ),
    );
    if (mounted) setState(() => _refreshTick++);
  }

  Future<void> _generateFromDoc(Document doc) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final messenger = ScaffoldMessenger.of(context);
    try {
      final repo = ref.read(interactiveQuizRepositoryProvider);
      final quizId = await repo.generateOfflineQuizFromDocument(
        documentId: doc.id,
        difficulty: _difficulty,
        timerSeconds: _timerSeconds,
      );
      if (!mounted) return;
      final quizzes = await repo.listQuizzes();
      final created = quizzes.firstWhere((q) => q.id == quizId);
      setState(() => _refreshTick++);
      await _openQuiz(created);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'تعذر إنشاء الاختبار: $e' : 'Failed to create quiz: $e',
          ),
        ),
      );
    }
  }

  Future<void> _generateFromFlashcards() async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final messenger = ScaffoldMessenger.of(context);
    final db = ref.read(appDatabaseProvider);
    final cards = await (db.select(db.flashcards)
          ..where((c) => c.deletedAt.isNull()))
        .get();
    if (cards.isEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'لا توجد بطاقات محفوظة بعد. أضف بطاقات أو ارفع ملفًا أولًا.'
                : 'No flashcards yet. Add flashcards or upload a document first.',
          ),
        ),
      );
      return;
    }

    const uuid = Uuid();
    final sample = cards.take(6).toList();
    final allAnswers = sample.map((c) => c.answer).toList();
    final questions = <QuizQuestionItem>[];

    for (var i = 0; i < sample.length; i++) {
      final card = sample[i];
      if (i % 3 == 0 && allAnswers.length >= 2) {
        final distractors = allAnswers
            .where((a) => a != card.answer)
            .take(3)
            .toList();
        final options = <String>[card.answer, ...distractors]..shuffle();
        questions.add(
          QuizQuestionItem(
            id: uuid.v4(),
            quizId: '',
            orderIndex: i,
            questionType: QuizQuestionType.mcq,
            prompt: card.question,
            payload: <String, Object?>{'options': options},
            correctAnswer: card.answer,
            explanation: isAr
                ? 'الإجابة الصحيحة من بطاقتك: ${card.answer}'
                : 'Correct answer from your flashcard: ${card.answer}',
            difficulty: _difficulty,
          ),
        );
      } else if (i % 3 == 1) {
        questions.add(
          QuizQuestionItem(
            id: uuid.v4(),
            quizId: '',
            orderIndex: i,
            questionType: QuizQuestionType.trueFalse,
            prompt: isAr
                ? 'صح أم خطأ: إجابة "${card.question}" هي "${card.answer}"'
                : 'True or False: The answer to "${card.question}" is "${card.answer}"',
            payload: const <String, Object?>{'options': ['True', 'False']},
            correctAnswer: 'True',
            explanation: '${card.question} -> ${card.answer}',
            difficulty: _difficulty,
          ),
        );
      } else {
        questions.add(
          QuizQuestionItem(
            id: uuid.v4(),
            quizId: '',
            orderIndex: i,
            questionType: QuizQuestionType.shortAnswer,
            prompt: card.question,
            payload: const <String, Object?>{},
            correctAnswer: card.answer,
            explanation: isAr
                ? 'الإجابة النموذجية: ${card.answer}'
                : 'Expected answer: ${card.answer}',
            difficulty: _difficulty,
          ),
        );
      }
    }

    final repo = ref.read(interactiveQuizRepositoryProvider);
    final quizId = await repo.createQuiz(
      title: isAr ? 'اختبار من بطاقاتي' : 'Flashcards Practice Quiz',
      questions: questions,
      difficulty: _difficulty,
      timerSeconds: _timerSeconds,
    );
    if (!mounted) return;
    final quizzes = await repo.listQuizzes();
    final created = quizzes.firstWhere((q) => q.id == quizId);
    setState(() => _refreshTick++);
    await _openQuiz(created);
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final quizRepo = ref.watch(interactiveQuizRepositoryProvider);
    final docRepo = ref.watch(documentKnowledgeRepositoryProvider);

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
      ),
      body: FutureBuilder<List<Object>>(
        key: ValueKey(_refreshTick),
        future: Future.wait<Object>([
          quizRepo.listQuizzes(),
          docRepo.listActiveDocuments(),
        ]),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('${snapshot.error}'));
          }

          final quizzes = snapshot.data![0] as List<InteractiveQuizItem>;
          final docs = snapshot.data![1] as List<Document>;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _importFile,
                    icon: const Icon(Icons.upload_file_outlined),
                    label: Text(isAr ? 'رفع ملف' : 'Upload File'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _pasteNotes,
                    icon: const Icon(Icons.note_add_outlined),
                    label: Text(isAr ? 'لصق نص' : 'Paste Notes'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _generateFromFlashcards,
                    icon: const Icon(Icons.style_outlined),
                    label: Text(
                      isAr ? 'اختبار من بطاقاتي' : 'Quiz from Cards',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(isAr ? 'الصعوبة:' : 'Difficulty:'),
                      for (final d in const <String>['easy', 'medium', 'hard'])
                        ChoiceChip(
                          label: Text(d),
                          selected: _difficulty == d,
                          onSelected: (_) => setState(() => _difficulty = d),
                        ),
                      FilterChip(
                        label: Text(isAr ? 'مؤقت 5 د' : '5m Timer'),
                        selected: _timerSeconds != null,
                        onSelected: (v) =>
                            setState(() => _timerSeconds = v ? 300 : null),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (docs.isNotEmpty)
                ...docs.map(
                  (doc) => Card(
                    child: ListTile(
                      leading: const Icon(Icons.quiz_outlined),
                      title: Text(doc.title),
                      subtitle: Text(
                        isAr
                            ? 'إنشاء اختبار تفاعلي دون اتصال'
                            : 'Generate offline quiz from document',
                      ),
                      trailing: FilledButton(
                        onPressed: () => _generateFromDoc(doc),
                        child: Text(isAr ? 'إنشاء' : 'Create'),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              if (quizzes.isEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      isAr
                          ? 'لا توجد اختبارات محفوظة بعد. ارفع ملفًا أو اضغط "اختبار من بطاقاتي" لبدء اختبار تفاعلي فورًا دون اتصال.'
                          : 'No saved quizzes yet. Upload a document or tap "Quiz from Cards" to start immediately offline.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                ...quizzes.map(
                  (q) => Card(
                    child: ListTile(
                      leading: Icon(
                        q.isRemediation
                            ? Icons.healing_outlined
                            : Icons.assignment_outlined,
                      ),
                      title: Text(q.title),
                      subtitle: Text(
                        '${q.difficulty}${q.timerSeconds != null ? " • ${q.timerSeconds}s" : ""}${q.isRemediation ? " • Remediation" : ""}',
                      ),
                      trailing: const Icon(Icons.play_arrow_rounded),
                      onTap: () => _openQuiz(q),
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
