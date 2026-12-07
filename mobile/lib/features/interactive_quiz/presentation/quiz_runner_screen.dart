import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../domain/quiz_models.dart';

/// Full Interactive Quiz Runner supporting all 6 question types offline,
/// optional countdown timer, post-answer explanations, and 1-tap remediation.
class QuizRunnerScreen extends ConsumerStatefulWidget {
  const QuizRunnerScreen({
    super.key,
    required this.quiz,
  });

  final InteractiveQuizItem quiz;

  @override
  ConsumerState<QuizRunnerScreen> createState() => _QuizRunnerScreenState();
}

class _QuizRunnerScreenState extends ConsumerState<QuizRunnerScreen> {
  List<QuizQuestionItem> _questions = const <QuizQuestionItem>[];
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  final Map<String, Object?> _answers = <String, Object?>{};
  final Map<String, TextEditingController> _textControllers =
      <String, TextEditingController>{};

  QuizAttemptRecord? _attempt;
  Timer? _timer;
  int _elapsedSeconds = 0;
  int? _remainingSeconds;

  @override
  void initState() {
    super.initState();
    _remainingSeconds = widget.quiz.timerSeconds;
    _loadQuestions();
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in _textControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadQuestions() async {
    try {
      final repo = ref.read(interactiveQuizRepositoryProvider);
      final questions = await repo.getQuestions(widget.quiz.id);
      if (!mounted) return;
      for (final q in questions) {
        if (q.questionType == QuizQuestionType.ordering) {
          final items = (q.payload['items'] as List?)
                  ?.map((e) => e.toString())
                  .toList() ??
              const <String>[];
          _answers[q.id] = List<String>.from(items);
        } else if (q.questionType == QuizQuestionType.matching) {
          _answers[q.id] = <String, String>{};
        } else if (q.questionType == QuizQuestionType.fillBlank ||
            q.questionType == QuizQuestionType.shortAnswer) {
          _textControllers[q.id] = TextEditingController();
        }
      }
      setState(() {
        _questions = questions;
        _loading = false;
      });
      _startTimer();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _attempt != null) {
        t.cancel();
        return;
      }
      setState(() {
        _elapsedSeconds += 1;
        if (_remainingSeconds != null) {
          _remainingSeconds = (_remainingSeconds! - 1).clamp(0, 999999);
          if (_remainingSeconds == 0) {
            t.cancel();
            _submit();
          }
        }
      });
    });
  }

  Future<void> _submit() async {
    if (_submitting || _attempt != null) return;
    setState(() => _submitting = true);
    _timer?.cancel();

    for (final entry in _textControllers.entries) {
      _answers[entry.key] = entry.value.text.trim();
    }

    try {
      final repo = ref.read(interactiveQuizRepositoryProvider);
      final attempt = await repo.submitAttempt(
        quizId: widget.quiz.id,
        userAnswersByQuestionId: _answers,
        durationSeconds: _elapsedSeconds,
      );
      if (!mounted) return;
      setState(() {
        _attempt = attempt;
        _submitting = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _submitting = false;
        });
      }
    }
  }

  Future<void> _createRemediation() async {
    final attempt = _attempt;
    if (attempt == null) return;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final repo = ref.read(interactiveQuizRepositoryProvider);
    final remId = await repo.createRemediationQuizFromAttempt(
      attempt.id,
      timerSeconds: widget.quiz.timerSeconds,
    );
    if (!mounted) return;
    if (remId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'أحسنت! لا توجد أخطاء لإنشاء اختبار علاجي.'
                : 'Great job! No missed questions for remediation.',
          ),
        ),
      );
      return;
    }
    final all = await repo.listQuizzes();
    final created = all.firstWhere((q) => q.id == remId);
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => QuizRunnerScreen(quiz: created),
      ),
    );
  }

  String _formatClock(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Widget _buildQuestionInput(QuizQuestionItem q, bool isAr) {
    switch (q.questionType) {
      case QuizQuestionType.mcq:
      case QuizQuestionType.trueFalse:
        final options = (q.payload['options'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            (q.questionType == QuizQuestionType.trueFalse
                ? const <String>['True', 'False']
                : const <String>[]);
        final selected = _answers[q.id]?.toString();
        return RadioGroup<String>(
          groupValue: selected,
          onChanged: (v) => setState(() => _answers[q.id] = v),
          child: Column(
            children: options
                .map(
                  (opt) => RadioListTile<String>(
                    dense: true,
                    title: Text(opt),
                    value: opt,
                  ),
                )
                .toList(),
          ),
        );

      case QuizQuestionType.fillBlank:
      case QuizQuestionType.shortAnswer:
        final ctrl = _textControllers.putIfAbsent(
          q.id,
          () => TextEditingController(),
        );
        return TextField(
          controller: ctrl,
          maxLines: q.questionType == QuizQuestionType.shortAnswer ? 3 : 1,
          decoration: InputDecoration(
            hintText: q.questionType == QuizQuestionType.fillBlank
                ? (isAr ? 'أكمل الفراغ...' : 'Fill in the blank...')
                : (isAr ? 'اكتب إجابتك المختصرة...' : 'Write your short answer...'),
            border: const OutlineInputBorder(),
          ),
        );

      case QuizQuestionType.matching:
        final leftItems = (q.payload['left'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            const <String>[];
        final rightItems = (q.payload['right'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            const <String>[];
        final map = (_answers[q.id] as Map<String, String>?) ??
            <String, String>{};
        return Column(
          children: leftItems.map((left) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      left,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: map[left],
                      hint: Text(isAr ? 'اختر المطابق' : 'Match...'),
                      items: rightItems
                          .map(
                            (r) => DropdownMenuItem(
                              value: r,
                              child: Text(r, overflow: TextOverflow.ellipsis),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            map[left] = val;
                            _answers[q.id] = Map<String, String>.from(map);
                          });
                        }
                      },
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        );

      case QuizQuestionType.ordering:
        final current = (_answers[q.id] as List<String>?) ?? <String>[];
        return Column(
          children: [
            for (var i = 0; i < current.length; i++)
              ListTile(
                dense: true,
                leading: CircleAvatar(radius: 12, child: Text('${i + 1}')),
                title: Text(current[i]),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_upward, size: 18),
                      onPressed: i == 0
                          ? null
                          : () {
                              setState(() {
                                final copy = List<String>.from(current);
                                final item = copy.removeAt(i);
                                copy.insert(i - 1, item);
                                _answers[q.id] = copy;
                              });
                            },
                    ),
                    IconButton(
                      icon: const Icon(Icons.arrow_downward, size: 18),
                      onPressed: i == current.length - 1
                          ? null
                          : () {
                              setState(() {
                                final copy = List<String>.from(current);
                                final item = copy.removeAt(i);
                                copy.insert(i + 1, item);
                                _answers[q.id] = copy;
                              });
                            },
                    ),
                  ],
                ),
              ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final attempt = _attempt;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.quiz.title),
        actions: [
          if (_remainingSeconds != null && attempt == null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: Chip(
                  avatar: const Icon(Icons.timer_outlined, size: 16),
                  label: Text(_formatClock(_remainingSeconds!)),
                ),
              ),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : attempt != null
                  ? _buildResultsView(attempt, isAr)
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        for (var i = 0; i < _questions.length; i++) ...[
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${isAr ? "سؤال" : "Question"} ${i + 1}/${_questions.length} • ${_questions[i].questionType.wireName}',
                                    style:
                                        Theme.of(context).textTheme.labelMedium,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _questions[i].prompt,
                                    style:
                                        Theme.of(context).textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: 10),
                                  _buildQuestionInput(_questions[i], isAr),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        FilledButton.icon(
                          onPressed: _submitting ? null : _submit,
                          icon: const Icon(Icons.check_circle_outline),
                          label: Text(
                            isAr ? 'تصحيح الاختبار وعرض الشرح' : 'Submit & Grade Quiz',
                          ),
                        ),
                      ],
                    ),
    );
  }

  Widget _buildResultsView(QuizAttemptRecord attempt, bool isAr) {
    final missedCount = attempt.incorrectQuestionIds.length;
    final questionsById = <String, QuizQuestionItem>{
      for (final q in _questions) q.id: q,
    };

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: Theme.of(context).colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(
                  '${attempt.scorePercent.toStringAsFixed(0)}%',
                  style: Theme.of(context).textTheme.displaySmall,
                ),
                const SizedBox(height: 4),
                Text(
                  isAr
                      ? '${attempt.correctCount} من ${attempt.totalQuestions} إجابات صحيحة • محفظ محليًا دون التأثير على FSRS-5'
                      : '${attempt.correctCount}/${attempt.totalQuestions} correct • Saved locally (FSRS-5 untouched)',
                  textAlign: TextAlign.center,
                ),
                if (missedCount > 0) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _createRemediation,
                    icon: const Icon(Icons.healing_outlined),
                    label: Text(
                      isAr
                          ? 'إنشاء اختبار علاجي للأخطاء ($missedCount)'
                          : 'Create Remediation Quiz ($missedCount missed)',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        ...attempt.results.map((r) {
          final q = questionsById[r.questionId];
          return Card(
            child: ListTile(
              leading: Icon(
                r.isCorrect ? Icons.check_circle : Icons.cancel,
                color: r.isCorrect ? Colors.green : Colors.red,
              ),
              title: Text(q?.prompt ?? r.questionId),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${isAr ? "إجابتك" : "Your answer"}: ${r.userAnswer ?? "-"}',
                    ),
                    Text(
                      '${isAr ? "الإجابة الصحيحة" : "Expected"}: ${r.correctAnswer}',
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${isAr ? "الشرح" : "Explanation"}: ${r.explanation}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}
