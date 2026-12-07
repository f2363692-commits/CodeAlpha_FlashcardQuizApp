/// User recall rating after seeing the flashcard answer (FR-FSRS-02).
enum FsrsRating {
  again(1),
  hard(2),
  good(3),
  easy(4);

  const FsrsRating(this.value);
  final int value;

  static FsrsRating fromValue(int value) {
    return FsrsRating.values.firstWhere(
      (r) => r.value == value,
      orElse: () => FsrsRating.good,
    );
  }
}

/// Memory state of a flashcard in the FSRS state machine.
enum FsrsCardState {
  newCard(0),
  learning(1),
  review(2),
  relearning(3);

  const FsrsCardState(this.value);
  final int value;

  static FsrsCardState fromValue(int value) {
    return FsrsCardState.values.firstWhere(
      (s) => s.value == value,
      orElse: () => FsrsCardState.newCard,
    );
  }
}

/// User-configurable FSRS parameters persisted in preferences.
class FsrsConfig {
  const FsrsConfig({
    this.desiredRetention = 0.90,
    this.maximumIntervalDays = 36500,
    this.learningSteps = const [
      Duration(minutes: 1),
      Duration(minutes: 10),
    ],
    this.relearningSteps = const [
      Duration(minutes: 10),
    ],
    this.weights = defaultWeights,
    this.algorithmVersion = 'fsrs-5',
    this.parametersVersion = 'default-w19-v5',
  });

  final double desiredRetention;
  final int maximumIntervalDays;
  final List<Duration> learningSteps;
  final List<Duration> relearningSteps;
  final List<double> weights;
  final String algorithmVersion;
  final String parametersVersion;

  /// Official FSRS-5 default 19 weights (open-spaced-repetition).
  static const List<double> defaultWeights = [
    0.40255,
    1.18385,
    3.173,
    15.69105,
    7.1949,
    0.5345,
    1.4604,
    0.0046,
    1.54575,
    0.1192,
    1.01925,
    1.9395,
    0.11,
    0.29605,
    2.2698,
    0.2315,
    2.9898,
    0.51655,
    0.6621,
  ];

  FsrsConfig copyWith({
    double? desiredRetention,
    int? maximumIntervalDays,
  }) {
    return FsrsConfig(
      desiredRetention: desiredRetention ?? this.desiredRetention,
      maximumIntervalDays: maximumIntervalDays ?? this.maximumIntervalDays,
      learningSteps: learningSteps,
      relearningSteps: relearningSteps,
      weights: weights,
      algorithmVersion: algorithmVersion,
      parametersVersion: parametersVersion,
    );
  }
}

/// Immutable snapshot of a card's scheduling parameters.
class FsrsScheduleState {
  const FsrsScheduleState({
    required this.cardId,
    required this.state,
    required this.difficulty,
    required this.stability,
    required this.reps,
    required this.lapses,
    required this.step,
    required this.dueAt,
    this.lastReviewAt,
    this.algorithmVersion = 'fsrs-5',
    this.parametersVersion = 'default-w19-v5',
  });

  factory FsrsScheduleState.initial({
    required String cardId,
    required DateTime now,
  }) {
    return FsrsScheduleState(
      cardId: cardId,
      state: FsrsCardState.newCard,
      difficulty: 0.0,
      stability: 0.0,
      reps: 0,
      lapses: 0,
      step: 0,
      dueAt: now.toUtc(),
    );
  }

  final String cardId;
  final FsrsCardState state;
  final double difficulty;
  final double stability;
  final int reps;
  final int lapses;
  final int step;
  final DateTime dueAt;
  final DateTime? lastReviewAt;
  final String algorithmVersion;
  final String parametersVersion;
}

/// Result of scheduling one review rating.
class FsrsReviewOutcome {
  const FsrsReviewOutcome({
    required this.nextState,
    required this.stateBefore,
    required this.rating,
    required this.reviewedAt,
    required this.elapsedDays,
    required this.scheduledDays,
    required this.intervalDuration,
  });

  final FsrsScheduleState nextState;
  final FsrsCardState stateBefore;
  final FsrsRating rating;
  final DateTime reviewedAt;
  final double elapsedDays;
  final double scheduledDays;
  final Duration intervalDuration;
}
