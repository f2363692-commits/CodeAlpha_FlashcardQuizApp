import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../domain/quiz_models.dart';
import 'quiz_review_screen.dart';

/// Enhanced Interactive Quiz Runner with:
/// - Independent immediate SQLite answer persistence (`quiz_attempt_answers`)
/// - Seamless Force-Stop / restart recovery (`resumeAttemptId`)
/// - Per-question time tracking & explicit Skip action
/// - Progress indicator, Finish confirmation dialog, and immutable completed state
/// - 1-tap Quiz Review & Varied Retake
class QuizRunnerScreen extends ConsumerStatefulWidget {
  const QuizRunnerScreen({
    super.key,
    required this.quiz,
    this.resumeAttemptId,
  });

  final InteractiveQuizItem quiz;
  final String? resumeAttemptId;

  @override
  ConsumerState<QuizRunnerScreen> createState() => _QuizRunnerScreenState();
}

class _QuizRunnerScreenState extends ConsumerState<QuizRunnerScreen> {
  List<QuizQuestionItem> _questions = const <QuizQuestionItem>[];
  bool _loading = true;
  bool _submitting = false;
  bool _savingAnswer = false;
  String? _error;

  String? _attemptId;
  QuizAttemptRecord? _completedAttempt;

  final Map<String, Object?> _answers = <String, Object?>{};
  final Set<String> _savedQuestionIds = <String>{};
  final Set<String> _skippedQuestionIds = <String>{};
  final Map<String, TextEditingController> _textControllers =
      <String, TextEditingController>{};
  final Map<String, Timer> _textDebounce = <String, Timer>{};
  final Map<String, int> _questionSeconds = <String, int>{};

  Timer? _timer;
  int _elapsedSeconds = 0;
  int? _remainingSeconds;
  int _currentIndex = 0;
  DateTime _questionEnteredAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    _remainingSeconds = widget.quiz.timerSeconds;
    _initSession();
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final t in _textDebounce.values) {
      t.cancel();
    }
    for (final c in _textControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _initSession() async {
    try {
      final repo = ref.read(interactiveQuizRepositoryProvider);
      final questions = await repo.getQuestions(widget.quiz.id);

      QuizAttemptRecord? existingAttempt;
      if (widget.resumeAttemptId != null) {
        existingAttempt = await repo.getAttemptById(widget.resumeAttemptId!);
      }

      if (existingAttempt != null &&
          existingAttempt.status == QuizAttemptStatus.completed) {
        if (!mounted) return;
        setState(() {
          _questions = questions;
          _attemptId = existingAttempt!.id;
          _completedAttempt = existingAttempt;
          _loading = false;
        });
        return;
      }

      final activeAttempt = existingAttempt ??
          await repo.startAttempt(
            widget.quiz.id,
            initialStatus: QuizAttemptStatus.notStarted,
          );
      final savedAnswers = await repo.getSavedAnswersForAttempt(activeAttempt.id);
      final savedByQ = <String, QuizAttemptAnswerRecord>{
        for (final a in savedAnswers) a.questionId: a,
      };

      for (final q in questions) {
        final prev = savedByQ[q.id];
        if (prev != null) {
          _savedQuestionIds.add(q.id);
          if (prev.skipped) _skippedQuestionIds.add(q.id);
          _questionSeconds[q.id] = prev.timeSpentSeconds;
          _answers[q.id] = _normalizeRestoredAnswer(q, prev.userAnswer);
        } else if (q.questionType == QuizQuestionType.ordering) {
          final items = (q.payload['items'] as List?)
                  ?.map((e) => e.toString())
                  .toList() ??
              const <String>[];
          _answers[q.id] = List<String>.from(items);
        } else if (q.questionType == QuizQuestionType.matching) {
          _answers[q.id] = <String, String>{};
        }

        if (q.questionType == QuizQuestionType.fillBlank ||
            q.questionType == QuizQuestionType.shortAnswer) {
          final initialText = prev?.userAnswer?.toString() ?? '';
          _textControllers[q.id] = TextEditingController(text: initialText);
        }
      }

      if (!mounted) return;
      final restoredIdx = questions.isEmpty
          ? 0
          : activeAttempt.currentQuestionIndex.clamp(0, questions.length - 1);
      final elapsed = activeAttempt.durationSeconds;
      final rem = widget.quiz.timerSeconds != null
          ? (widget.quiz.timerSeconds! - elapsed).clamp(0, 999999)
          : null;

      setState(() {
        _questions = questions;
        _attemptId = activeAttempt.id;
        _elapsedSeconds = elapsed;
        _remainingSeconds = rem;
        _currentIndex = restoredIdx;
        _questionEnteredAt = DateTime.now();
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

  Object? _normalizeRestoredAnswer(QuizQuestionItem q, Object? raw) {
    if (q.questionType == QuizQuestionType.ordering) {
      if (raw is List) return raw.map((e) => e.toString()).toList();
      final items = (q.payload['items'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[];
      return List<String>.from(items);
    }
    if (q.questionType == QuizQuestionType.matching) {
      if (raw is Map) {
        return <String, String>{
          for (final e in raw.entries) e.key.toString(): e.value.toString(),
        };
      }
      return <String, String>{};
    }
    return raw;
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _completedAttempt != null) {
        t.cancel();
        return;
      }
      setState(() {
        _elapsedSeconds += 1;
        if (_remainingSeconds != null) {
          _remainingSeconds = (_remainingSeconds! - 1).clamp(0, 999999);
          if (_remainingSeconds == 0) {
            t.cancel();
            _completeAttemptNow();
          }
        }
      });
    });
  }

  int _accumulateCurrentQuestionSeconds(String qId) {
    final now = DateTime.now();
    final delta = now.difference(_questionEnteredAt).inSeconds.clamp(0, 3600);
    _questionEnteredAt = now;
    final total = (_questionSeconds[qId] ?? 0) + delta;
    _questionSeconds[qId] = total;
    return total;
  }

  Future<void> _persistAnswer(
    QuizQuestionItem q,
    Object? val, {
    bool skipped = false,
  }) async {
    final attId = _attemptId;
    if (attId == null || _completedAttempt != null) return;
    final spent = _accumulateCurrentQuestionSeconds(q.id);
    if (mounted) setState(() => _savingAnswer = true);
    try {
      final repo = ref.read(interactiveQuizRepositoryProvider);
      await repo.saveQuestionAnswer(
        attemptId: attId,
        questionId: q.id,
        userAnswer: val,
        timeSpentSeconds: spent,
        skipped: skipped,
        currentQuestionIndex: _currentIndex,
      );
      await repo.updateAttemptProgress(
        attemptId: attId,
        currentQuestionIndex: _currentIndex,
        durationSeconds: _elapsedSeconds,
      );
      if (!mounted) return;
      setState(() {
        _savedQuestionIds.add(q.id);
        if (skipped) {
          _skippedQuestionIds.add(q.id);
        } else {
          _skippedQuestionIds.remove(q.id);
        }
      });
    } finally {
      if (mounted) setState(() => _savingAnswer = false);
    }
  }

  Future<void> _selectQuestionIndex(int newIndex) async {
    if (_questions.isEmpty) return;
    final clamped = newIndex.clamp(0, _questions.length - 1);
    final prevQ = _questions[_currentIndex];
    if (_textControllers.containsKey(prevQ.id)) {
      _textDebounce[prevQ.id]?.cancel();
      final text = _textControllers[prevQ.id]!.text.trim();
      _answers[prevQ.id] = text;
      if (text.isNotEmpty) {
        await _persistAnswer(prevQ, text);
      }
    }
    setState(() {
      _currentIndex = clamped;
      _questionEnteredAt = DateTime.now();
    });
    final attId = _attemptId;
    if (attId != null && _completedAttempt == null) {
      await ref.read(interactiveQuizRepositoryProvider).updateAttemptProgress(
            attemptId: attId,
            currentQuestionIndex: clamped,
            durationSeconds: _elapsedSeconds,
          );
    }
  }

  Future<void> _confirmAndSubmit(bool isAr) async {
    if (_submitting || _completedAttempt != null) return;
    // Flush active text controllers first
    for (final entry in _textControllers.entries) {
      _textDebounce[entry.key]?.cancel();
      final txt = entry.value.text.trim();
      _answers[entry.key] = txt;
    }
    final remaining = _questions.length -
        _questions
            .where((q) => _savedQuestionIds.contains(q.id) && !_skippedQuestionIds.contains(q.id))
            .length;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'تأكيد إنهاء الاختبار' : 'Finish Quiz?'),
        content: Text(
          isAr
              ? (remaining > 0
                  ? 'لا يزال هناك $remaining سؤال/أسئلة دون إجابة مؤكدة. هل تريد اعتماد المحاولة وتصحيحها الآن؟'
                  : 'هل أنت متأكد من إنهاء الاختبار وتثبيت الإجابات للتصحيح؟')
              : (remaining > 0
                  ? '$remaining question(s) are unanswered or skipped. Submit and lock this attempt now?'
                  : 'Submit and grade this quiz attempt now?'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(isAr ? 'متابعة الاختبار' : 'Continue'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isAr ? 'إنهاء وتصحيح' : 'Submit'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _completeAttemptNow();
    }
  }

  Future<void> _completeAttemptNow() async {
    if (_submitting || _completedAttempt != null || _attemptId == null) return;
    setState(() => _submitting = true);
    _timer?.cancel();

    try {
      final repo = ref.read(interactiveQuizRepositoryProvider);
      for (final q in _questions) {
        if (_textControllers.containsKey(q.id)) {
          _textDebounce[q.id]?.cancel();
          final txt = _textControllers[q.id]!.text.trim();
          _answers[q.id] = txt;
          if (txt.isNotEmpty) {
            await _persistAnswer(q, txt);
          }
        }
      }
      final finished = await repo.completeAttempt(
        _attemptId!,
        durationSeconds: _elapsedSeconds,
      );
      if (!mounted) return;
      setState(() {
        _completedAttempt = finished;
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

  Future<void> _retakeVaried(bool isAr) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final repo = ref.read(interactiveQuizRepositoryProvider);
      final outcome = await repo.createVariedRetakeQuiz(
        widget.quiz.id,
        isArabicUi: isAr,
      );
      final nextAtt = await repo.startAttempt(
        outcome.quizId,
        initialStatus: QuizAttemptStatus.inProgress,
      );
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => QuizRunnerScreen(
            quiz: outcome.quiz,
            resumeAttemptId: nextAtt.id,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _createRemediation(bool isAr) async {
    final attempt = _completedAttempt;
    if (attempt == null || _submitting) return;
    setState(() => _submitting = true);
    try {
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
      final remQuiz = await repo.getQuizById(remId);
      if (remQuiz == null || !mounted) return;
      final nextAtt = await repo.startAttempt(
        remQuiz.id,
        initialStatus: QuizAttemptStatus.inProgress,
      );
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => QuizRunnerScreen(
            quiz: remQuiz,
            resumeAttemptId: nextAtt.id,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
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
                ? (isAr ? const <String>['صح', 'خطأ'] : const <String>['True', 'False'])
                : const <String>[]);
        final selected = _answers[q.id]?.toString();
        return RadioGroup<String>(
          groupValue: selected,
          onChanged: (v) {
            setState(() => _answers[q.id] = v);
            _persistAnswer(q, v);
          },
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
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: ctrl,
              maxLines: q.questionType == QuizQuestionType.shortAnswer ? 3 : 1,
              onChanged: (text) {
                _answers[q.id] = text.trim();
                _textDebounce[q.id]?.cancel();
                _textDebounce[q.id] = Timer(
                  const Duration(milliseconds: 600),
                  () {
                    if (mounted && text.trim().isNotEmpty) {
                      _persistAnswer(q, text.trim());
                    }
                  },
                );
              },
              decoration: InputDecoration(
                hintText: q.questionType == QuizQuestionType.fillBlank
                    ? (isAr ? 'أكمل الفراغ...' : 'Fill in the blank...')
                    : (isAr ? 'اكتب إجابتك المختصرة...' : 'Write your short answer...'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: () {
                  final val = ctrl.text.trim();
                  _answers[q.id] = val;
                  _persistAnswer(q, val, skipped: val.isEmpty);
                },
                icon: const Icon(Icons.save_outlined, size: 18),
                label: Text(isAr ? 'حفظ الإجابة' : 'Save Answer'),
              ),
            ),
          ],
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
                      initialValue: rightItems.contains(map[left]) ? map[left] : null,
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
                          final updated = Map<String, String>.from(map)..[left] = val;
                          setState(() => _answers[q.id] = updated);
                          _persistAnswer(q, updated);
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
                              final copy = List<String>.from(current);
                              final item = copy.removeAt(i);
                              copy.insert(i - 1, item);
                              setState(() => _answers[q.id] = copy);
                              _persistAnswer(q, copy);
                            },
                    ),
                    IconButton(
                      icon: const Icon(Icons.arrow_downward, size: 18),
                      onPressed: i == current.length - 1
                          ? null
                          : () {
                              final copy = List<String>.from(current);
                              final item = copy.removeAt(i);
                              copy.insert(i + 1, item);
                              setState(() => _answers[q.id] = copy);
                              _persistAnswer(q, copy);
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
    final attempt = _completedAttempt;

    return PopScope(
      canPop: attempt != null || _loading,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || attempt != null || _attemptId == null) return;
        final navigator = Navigator.of(context);
        final repo = ref.read(interactiveQuizRepositoryProvider);
        for (final entry in _textControllers.entries) {
          _textDebounce[entry.key]?.cancel();
          final txt = entry.value.text.trim();
          _answers[entry.key] = txt;
          if (txt.isNotEmpty) {
            final spent = _accumulateCurrentQuestionSeconds(entry.key);
            await repo.saveQuestionAnswer(
              attemptId: _attemptId!,
              questionId: entry.key,
              userAnswer: txt,
              timeSpentSeconds: spent,
              skipped: false,
              currentQuestionIndex: _currentIndex,
            );
          }
        }
        await repo.updateAttemptProgress(
          attemptId: _attemptId!,
          currentQuestionIndex: _currentIndex,
          durationSeconds: _elapsedSeconds,
        );
        if (mounted) navigator.pop();
      },
      child: Scaffold(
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
                    : _buildActiveQuizBody(isAr),
      ),
    );
  }

  Widget _buildActiveQuizBody(bool isAr) {
    final progress = _questions.isEmpty
        ? 0.0
        : _savedQuestionIds.length / _questions.length;

    return ListView(
      key: const ValueKey('quiz_active_list'),
      padding: const EdgeInsets.all(16),
      children: [
        if (widget.quiz.limitedSourceWarning != null &&
            widget.quiz.limitedSourceWarning!.isNotEmpty)
          Card(
            color: Theme.of(context).colorScheme.tertiaryContainer,
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(Icons.info_outline),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.quiz.limitedSourceWarning!,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ),
        Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        isAr
                            ? 'التقدم: ${_savedQuestionIds.length} / ${_questions.length}'
                            : 'Progress: ${_savedQuestionIds.length} / ${_questions.length}',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        _savingAnswer
                            ? (isAr ? 'جاري الحفظ...' : 'Saving...')
                            : (isAr ? 'محفوظ تلقائيًا ✓' : 'Auto-saved ✓'),
                        textAlign: TextAlign.end,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: Theme.of(context).colorScheme.primary,
                            ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(value: progress),
              ],
            ),
          ),
        ),
        for (var i = 0; i < _questions.length; i++) ...[
          Card(
            shape: _currentIndex == i
                ? RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.primary,
                      width: 1.5,
                    ),
                  )
                : null,
            child: InkWell(
              onTap: () {
                if (_currentIndex != i) _selectQuestionIndex(i);
              },
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${isAr ? "سؤال" : "Question"} ${i + 1}/${_questions.length} • ${_questions[i].questionType.localizedLabel(isAr)} • ${QuizDifficultyMode.parse(_questions[i].difficulty).localizedLabel(isAr)}',
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                        ),
                        if (_savedQuestionIds.contains(_questions[i].id))
                          Icon(
                            _skippedQuestionIds.contains(_questions[i].id)
                                ? Icons.skip_next_rounded
                                : Icons.check_circle_outline,
                            size: 18,
                            color: _skippedQuestionIds.contains(_questions[i].id)
                                ? Colors.orange
                                : Colors.green,
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _questions[i].prompt,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 10),
                    _buildQuestionInput(_questions[i], isAr),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        onPressed: () => _persistAnswer(
                          _questions[i],
                          null,
                          skipped: true,
                        ),
                        icon: const Icon(Icons.skip_next_outlined, size: 18),
                        label: Text(isAr ? 'تخطي السؤال' : 'Skip'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        FilledButton.icon(
          onPressed: _submitting ? null : () => _confirmAndSubmit(isAr),
          icon: const Icon(Icons.check_circle_outline),
          label: Text(
            isAr ? 'إنهاء الاختبار وعرض النتيجة' : 'Finish & Grade Quiz',
          ),
        ),
      ],
    );
  }

  Widget _buildResultsView(QuizAttemptRecord attempt, bool isAr) {
    final missedCount = attempt.incorrectQuestionIds.length;
    final skippedCount = attempt.results.where((r) => r.skipped).length;
    final questionsById = <String, QuizQuestionItem>{
      for (final q in _questions) q.id: q,
    };

    return ListView(
      key: const ValueKey('quiz_results_list'),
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
                      ? '${attempt.correctCount} من ${attempt.totalQuestions} صحيحة • متخطى: $skippedCount • محفوظ محليًا (معزول عن FSRS-5)'
                      : '${attempt.correctCount}/${attempt.totalQuestions} correct • Skipped: $skippedCount • Saved locally (FSRS-5 untouched)',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                QuizReviewScreen(attemptId: attempt.id),
                          ),
                        );
                      },
                      icon: const Icon(Icons.fact_check_outlined),
                      label: Text(
                        isAr ? 'مراجعة الإجابات' : 'Review Answers',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _retakeVaried(isAr),
                      icon: const Icon(Icons.shuffle_rounded),
                      label: Text(
                        isAr ? 'إعادة بمجموعة مختلفة' : 'Retake Varied',
                      ),
                    ),
                    if (missedCount > 0)
                      FilledButton.tonalIcon(
                        onPressed: () => _createRemediation(isAr),
                        icon: const Icon(Icons.healing_outlined),
                        label: Text(
                          isAr
                              ? 'اختبار علاجي للأخطاء ($missedCount)'
                              : 'Remediation ($missedCount missed)',
                        ),
                      ),
                  ],
                ),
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
                      '${isAr ? "إجابة المستخدم" : "Your answer"}: ${r.userAnswer ?? (r.skipped ? (isAr ? "تم التخطي" : "Skipped") : "-")}',
                    ),
                    Text(
                      '${isAr ? "الإجابة الصحيحة" : "Expected"}: ${r.correctAnswer}',
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${isAr ? "التفسير" : "Explanation"}: ${r.explanation}',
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
