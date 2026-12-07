import 'dart:math' as math;

import 'fsrs_models.dart';
import 'spaced_repetition_engine.dart';

/// Pure-Dart FSRS-5 implementation behind [SpacedRepetitionEngine].
///
/// Uses the official FSRS-5 forgetting curve, stability, difficulty, and
/// short-term learning/relearning step formulas with pinned algorithm and
/// parameter versions (FR-FSRS-06, NFR-14).
class Fsrs5Engine implements SpacedRepetitionEngine {
  const Fsrs5Engine();

  static const double _decay = -0.5;
  static final double _factor = math.pow(0.9, 1.0 / _decay) - 1.0; // 19/81

  @override
  String get algorithmVersion => 'fsrs-5';

  @override
  String get parametersVersion => 'default-w19-v5';

  @override
  Map<FsrsRating, FsrsReviewOutcome> previewAll({
    required FsrsScheduleState current,
    required DateTime now,
    required FsrsConfig config,
  }) {
    return {
      for (final rating in FsrsRating.values)
        rating: review(current: current, rating: rating, now: now, config: config),
    };
  }

  @override
  double retrievability({
    required FsrsScheduleState state,
    required DateTime now,
  }) {
    if (state.state == FsrsCardState.newCard ||
        state.lastReviewAt == null ||
        state.stability <= 0) {
      return 0.0;
    }
    final elapsedDays = math.max(
      0.0,
      now.toUtc().difference(state.lastReviewAt!.toUtc()).inSeconds / 86400.0,
    );
    return _forgettingCurve(elapsedDays, state.stability);
  }

  @override
  FsrsReviewOutcome review({
    required FsrsScheduleState current,
    required FsrsRating rating,
    required DateTime now,
    required FsrsConfig config,
  }) {
    final utcNow = now.toUtc();
    final w = config.weights;
    if (w.length < 19) {
      throw ArgumentError.value(
        w.length,
        'weights',
        'FSRS-5 requires at least 19 weights.',
      );
    }
    final stateBefore = current.state;

    final elapsedDays = current.lastReviewAt == null
        ? 0.0
        : math.max(
            0.0,
            utcNow.difference(current.lastReviewAt!.toUtc()).inSeconds /
                86400.0,
          );

    double nextDifficulty;
    double nextStability;
    FsrsCardState nextCardState;
    int nextStep = current.step;
    int nextLapses = current.lapses;
    Duration intervalDuration;

    if (current.state == FsrsCardState.newCard) {
      nextDifficulty = _initDifficulty(w, rating);
      nextStability = _initStability(w, rating);

      switch (rating) {
        case FsrsRating.again:
          nextCardState = FsrsCardState.learning;
          nextStep = 0;
          intervalDuration = config.learningSteps.isNotEmpty
              ? config.learningSteps.first
              : const Duration(minutes: 1);
        case FsrsRating.hard:
          nextCardState = FsrsCardState.learning;
          nextStep = 0;
          intervalDuration = _hardLearningDuration(config.learningSteps);
        case FsrsRating.good:
          if (config.learningSteps.length > 1) {
            nextCardState = FsrsCardState.learning;
            nextStep = 1;
            intervalDuration = config.learningSteps[1];
          } else {
            nextCardState = FsrsCardState.review;
            nextStep = 0;
            intervalDuration = Duration(
              days: _nextIntervalDays(
                nextStability,
                config.desiredRetention,
                config.maximumIntervalDays,
              ),
            );
          }
        case FsrsRating.easy:
          nextCardState = FsrsCardState.review;
          nextStep = 0;
          intervalDuration = Duration(
            days: _nextIntervalDays(
              nextStability,
              config.desiredRetention,
              config.maximumIntervalDays,
            ),
          );
      }
    } else if (current.state == FsrsCardState.learning ||
        current.state == FsrsCardState.relearning) {
      final steps = current.state == FsrsCardState.learning
          ? config.learningSteps
          : config.relearningSteps;

      if (elapsedDays < 1.0) {
        nextStability = _shortTermStability(w, current.stability, rating);
        nextDifficulty = _nextDifficulty(w, current.difficulty, rating);
      } else {
        final r = _forgettingCurve(elapsedDays, current.stability);
        nextDifficulty = _nextDifficulty(w, current.difficulty, rating);
        nextStability = rating == FsrsRating.again
            ? _forgetStability(w, nextDifficulty, current.stability, r)
            : _recallStability(
                w,
                nextDifficulty,
                current.stability,
                r,
                rating,
              );
      }

      switch (rating) {
        case FsrsRating.again:
          nextCardState = current.state;
          nextStep = 0;
          intervalDuration =
              steps.isNotEmpty ? steps.first : const Duration(minutes: 1);
        case FsrsRating.hard:
          nextCardState = current.state;
          nextStep = current.step;
          intervalDuration = _stepDurationAt(steps, current.step);
        case FsrsRating.good:
          if (current.step + 1 < steps.length) {
            nextCardState = current.state;
            nextStep = current.step + 1;
            intervalDuration = steps[nextStep];
          } else {
            nextCardState = FsrsCardState.review;
            nextStep = 0;
            intervalDuration = Duration(
              days: _nextIntervalDays(
                nextStability,
                config.desiredRetention,
                config.maximumIntervalDays,
              ),
            );
          }
        case FsrsRating.easy:
          nextCardState = FsrsCardState.review;
          nextStep = 0;
          var days = _nextIntervalDays(
            nextStability,
            config.desiredRetention,
            config.maximumIntervalDays,
          );
          if (days < 1) days = 1;
          intervalDuration = Duration(days: days);
      }
    } else {
      // Review state
      final isSameDay = elapsedDays < 1.0;
      final r = _forgettingCurve(elapsedDays, current.stability);
      nextDifficulty = _nextDifficulty(w, current.difficulty, rating);

      if (rating == FsrsRating.again) {
        nextLapses += 1;
        nextStability = isSameDay
            ? math.min(
                current.stability,
                math.max(0.1, _shortTermStability(w, current.stability, rating)),
              )
            : _forgetStability(w, nextDifficulty, current.stability, r);
        if (config.relearningSteps.isNotEmpty) {
          nextCardState = FsrsCardState.relearning;
          nextStep = 0;
          intervalDuration = config.relearningSteps.first;
        } else {
          nextCardState = FsrsCardState.review;
          nextStep = 0;
          intervalDuration = Duration(
            days: _nextIntervalDays(
              nextStability,
              config.desiredRetention,
              config.maximumIntervalDays,
            ),
          );
        }
      } else {
        nextCardState = FsrsCardState.review;
        nextStep = 0;
        nextStability = isSameDay
            ? _shortTermStability(w, current.stability, rating)
            : _recallStability(
                w,
                nextDifficulty,
                current.stability,
                r,
                rating,
              );
        final days = _nextIntervalDays(
          nextStability,
          config.desiredRetention,
          config.maximumIntervalDays,
        );
        intervalDuration = Duration(days: days);
      }
    }

    final scheduledDays = intervalDuration.inSeconds / 86400.0;
    final nextDueAt = utcNow.add(intervalDuration);

    final nextState = FsrsScheduleState(
      cardId: current.cardId,
      state: nextCardState,
      difficulty: _clampDifficulty(nextDifficulty),
      stability: math.max(0.01, nextStability),
      reps: current.reps + 1,
      lapses: nextLapses,
      step: nextStep,
      dueAt: nextDueAt,
      lastReviewAt: utcNow,
      algorithmVersion: config.algorithmVersion,
      parametersVersion: config.parametersVersion,
    );

    return FsrsReviewOutcome(
      nextState: nextState,
      stateBefore: stateBefore,
      rating: rating,
      reviewedAt: utcNow,
      elapsedDays: elapsedDays,
      scheduledDays: scheduledDays,
      intervalDuration: intervalDuration,
    );
  }

  double _forgettingCurve(double elapsedDays, double stability) {
    return math.pow(1.0 + _factor * elapsedDays / stability, _decay).toDouble();
  }

  double _initStability(List<double> w, FsrsRating rating) {
    return math.max(0.1, w[rating.value - 1]);
  }

  double _initDifficulty(List<double> w, FsrsRating rating) {
    final d = w[4] - math.exp(w[5] * (rating.value - 1)) + 1.0;
    return _clampDifficulty(d);
  }

  double _nextDifficulty(List<double> w, double d, FsrsRating rating) {
    final deltaD = -w[6] * (rating.value - 3);
    final nextD = d + deltaD * (10.0 - d) / 9.0;
    final d0Easy = _initDifficulty(w, FsrsRating.easy);
    final meanReverted = w[7] * d0Easy + (1.0 - w[7]) * nextD;
    return _clampDifficulty(meanReverted);
  }

  double _shortTermStability(List<double> w, double s, FsrsRating rating) {
    final base = math.max(0.1, s);
    return base * math.exp(w[17] * (rating.value - 3 + w[18]));
  }

  double _recallStability(
    List<double> w,
    double d,
    double s,
    double r,
    FsrsRating rating,
  ) {
    final hardPenalty = rating == FsrsRating.hard ? w[15] : 1.0;
    final easyBonus = rating == FsrsRating.easy ? w[16] : 1.0;
    final factor = math.exp(w[8]) *
        (11.0 - d) *
        math.pow(s, -w[9]) *
        (math.exp((1.0 - r) * w[10]) - 1.0) *
        hardPenalty *
        easyBonus;
    return s * (1.0 + factor);
  }

  double _forgetStability(List<double> w, double d, double s, double r) {
    final newS = w[11] *
        math.pow(d, -w[12]) *
        (math.pow(s + 1.0, w[13]) - 1.0) *
        math.exp((1.0 - r) * w[14]);
    return math.min(s, math.max(0.1, newS));
  }

  int _nextIntervalDays(
    double stability,
    double desiredRetention,
    int maxIntervalDays,
  ) {
    final raw =
        stability / _factor * (math.pow(desiredRetention, 1.0 / _decay) - 1.0);
    return raw.round().clamp(1, maxIntervalDays);
  }

  double _clampDifficulty(double d) => d.clamp(1.0, 10.0).toDouble();

  Duration _hardLearningDuration(List<Duration> steps) {
    if (steps.isEmpty) return const Duration(minutes: 5);
    if (steps.length == 1) {
      return Duration(seconds: (steps.first.inSeconds * 1.5).round());
    }
    return Duration(
      seconds: ((steps[0].inSeconds + steps[1].inSeconds) / 2).round(),
    );
  }

  Duration _stepDurationAt(List<Duration> steps, int step) {
    if (steps.isEmpty) return const Duration(minutes: 5);
    final idx = step.clamp(0, steps.length - 1);
    return steps[idx];
  }
}
