import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../domain/quiz_models.dart';
import 'quiz_runner_screen.dart';

enum _ReviewFilter { all, incorrect, correct }

/// Dedicated immutable Quiz Review screen displaying each question's prompt,
/// user answer, expected answer, Correct/Incorrect status, explanation, and
/// source reference.
class QuizReviewScreen extends ConsumerStatefulWidget {
  const QuizReviewScreen({
    super.key,
    required this.attemptId,
  });

  final String attemptId;

  @override
  ConsumerState<QuizReviewScreen> createState() => _QuizReviewScreenState();
}

class _QuizReviewScreenState extends ConsumerState<QuizReviewScreen> {
  _ReviewFilter _filter = _ReviewFilter.all;
  bool _retaking = false;

  Future<void> _retakeVaried(QuizAttemptReviewData data, bool isAr) async {
    if (_retaking) return;
    setState(() => _retaking = true);
    try {
      final repo = ref.read(interactiveQuizRepositoryProvider);
      final outcome = await repo.createVariedRetakeQuiz(
        data.quiz.id,
        isArabicUi: isAr,
      );
      final attempt = await repo.startAttempt(
        outcome.quizId,
        initialStatus: QuizAttemptStatus.inProgress,
      );
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => QuizRunnerScreen(
            quiz: outcome.quiz,
            resumeAttemptId: attempt.id,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _retaking = false);
    }
  }

  Future<void> _createRemediation(QuizAttemptReviewData data, bool isAr) async {
    final repo = ref.read(interactiveQuizRepositoryProvider);
    final remId = await repo.createRemediationQuizFromAttempt(
      data.attempt.id,
      timerSeconds: data.quiz.timerSeconds,
    );
    if (!mounted) return;
    if (remId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'لا توجد أخطاء لإنشاء اختبار علاجي.'
                : 'No missed questions for remediation.',
          ),
        ),
      );
      return;
    }
    final remQuiz = await repo.getQuizById(remId);
    if (remQuiz == null || !mounted) return;
    final att = await repo.startAttempt(
      remQuiz.id,
      initialStatus: QuizAttemptStatus.inProgress,
    );
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => QuizRunnerScreen(
          quiz: remQuiz,
          resumeAttemptId: att.id,
        ),
      ),
    );
  }

  String _formatAnswer(Object? value, bool isAr, {bool skipped = false}) {
    if (skipped && value == null) {
      return isAr ? 'تم التخطي' : 'Skipped';
    }
    if (value == null) return '-';
    if (value is List) {
      if (value.isEmpty) return '-';
      return value.join(' → ');
    }
    if (value is Map) {
      if (value.isEmpty) return '-';
      return value.entries.map((e) => '${e.key} ⇄ ${e.value}').join('\n');
    }
    final str = value.toString().trim();
    return str.isEmpty ? (isAr ? 'فارغ' : 'Empty') : str;
  }

  String _formatSource(QuizReviewItem item, bool isAr) {
    final title = item.answer?.sourceTitle.isNotEmpty == true
        ? item.answer!.sourceTitle
        : (item.question.topic.isNotEmpty ? item.question.topic : '');
    final locRaw =
        item.answer?.sourceLocatorJson ?? item.question.sourceLocatorJson;
    var locDetail = '';
    if (locRaw != null && locRaw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(locRaw);
        if (decoded is Map) {
          final parts = <String>[];
          if (decoded['page'] != null) {
            parts.add('${isAr ? "صفحة" : "Page"} ${decoded['page']}');
          }
          if (decoded['timestamp_start_ms'] != null) {
            final sec = ((decoded['timestamp_start_ms'] as num) / 1000).round();
            parts.add('${sec}s');
          }
          if (parts.isNotEmpty) locDetail = ' (${parts.join(", ")})';
        }
      } catch (_) {}
    }
    if (title.isEmpty && locDetail.isEmpty) {
      return isAr ? 'مصدر محلي' : 'Local source';
    }
    return '$title$locDetail';
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final repo = ref.watch(interactiveQuizRepositoryProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'مراجعة الاختبار' : 'Quiz Review'),
      ),
      body: FutureBuilder<QuizAttemptReviewData?>(
        future: repo.getAttemptReview(widget.attemptId),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('${snapshot.error}'));
          }
          final data = snapshot.data;
          if (data == null) {
            return Center(
              child: Text(
                isAr ? 'تعذر العثور على المحاولة.' : 'Attempt not found.',
              ),
            );
          }

          final dt = DateTime.fromMillisecondsSinceEpoch(
            data.attempt.completedAt ?? data.attempt.startedAt,
          ).toLocal();
          final dtText =
              '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
              '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

          final filteredItems = data.items.where((item) {
            final ok = item.answer?.isCorrect == true;
            return switch (_filter) {
              _ReviewFilter.all => true,
              _ReviewFilter.correct => ok,
              _ReviewFilter.incorrect => !ok,
            };
          }).toList();

          final missedCount =
              data.items.where((it) => it.answer?.isCorrect != true).length;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data.quiz.title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text(
                            '${data.attempt.scorePercent.toStringAsFixed(0)}%',
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              isAr
                                  ? '${data.attempt.correctCount} / ${data.attempt.totalQuestions} صحيح • المدة ${data.attempt.durationSeconds} ث\n$dtText'
                                  : '${data.attempt.correctCount}/${data.attempt.totalQuestions} correct • ${data.attempt.durationSeconds}s\n$dtText',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: _retaking
                                ? null
                                : () => _retakeVaried(data, isAr),
                            icon: const Icon(Icons.shuffle_rounded),
                            label: Text(
                              isAr
                                  ? 'إعادة بمجموعة أسئلة مختلفة'
                                  : 'Retake with Varied Questions',
                            ),
                          ),
                          if (missedCount > 0)
                            OutlinedButton.icon(
                              onPressed: () => _createRemediation(data, isAr),
                              icon: const Icon(Icons.healing_outlined),
                              label: Text(
                                isAr
                                    ? 'اختبار علاجي ($missedCount)'
                                    : 'Remediation ($missedCount)',
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(isAr ? 'الكل (${data.items.length})' : 'All (${data.items.length})'),
                    selected: _filter == _ReviewFilter.all,
                    onSelected: (_) => setState(() => _filter = _ReviewFilter.all),
                  ),
                  ChoiceChip(
                    label: Text(isAr ? 'الخاطئة ($missedCount)' : 'Incorrect ($missedCount)'),
                    selected: _filter == _ReviewFilter.incorrect,
                    onSelected: (_) =>
                        setState(() => _filter = _ReviewFilter.incorrect),
                  ),
                  ChoiceChip(
                    label: Text(
                      isAr
                          ? 'الصحيحة (${data.items.length - missedCount})'
                          : 'Correct (${data.items.length - missedCount})',
                    ),
                    selected: _filter == _ReviewFilter.correct,
                    onSelected: (_) =>
                        setState(() => _filter = _ReviewFilter.correct),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < filteredItems.length; i++)
                _buildReviewCard(context, filteredItems[i], i, isAr),
            ],
          );
        },
      ),
    );
  }

  Widget _buildReviewCard(
    BuildContext context,
    QuizReviewItem item,
    int index,
    bool isAr,
  ) {
    final q = item.question;
    final ans = item.answer;
    final isCorrect = ans?.isCorrect == true;
    final skipped = ans?.skipped == true;
    final statusText = isCorrect
        ? (isAr ? 'Correct / صحيح' : 'Correct')
        : (skipped
            ? (isAr ? 'Incorrect (تم التخطي)' : 'Incorrect (Skipped)')
            : (isAr ? 'Incorrect / خطأ' : 'Incorrect'));
    final explanation =
        (ans != null && ans.explanation.isNotEmpty) ? ans.explanation : q.explanation;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isCorrect ? Icons.check_circle : Icons.cancel,
                  color: isCorrect ? Colors.green : Colors.red,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${q.questionType.localizedLabel(isAr)} • ${QuizDifficultyMode.parse(q.difficulty).localizedLabel(isAr)}',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${isAr ? "السؤال" : "Question"}: ${q.prompt}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            Text(
              '${isAr ? "إجابة المستخدم" : "User Answer"}: ${_formatAnswer(ans?.userAnswer, isAr, skipped: skipped)}',
            ),
            const SizedBox(height: 4),
            Text(
              '${isAr ? "الإجابة الصحيحة" : "Correct Answer"}: ${_formatAnswer(q.correctAnswer, isAr)}',
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${isAr ? "الحالة" : "Status"}: $statusText',
              style: TextStyle(
                color: isCorrect ? Colors.green.shade700 : Colors.red.shade700,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${isAr ? "التفسير" : "Explanation"}: $explanation',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              '${isAr ? "المصدر" : "Source"}: ${_formatSource(item, isAr)}',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }
}
