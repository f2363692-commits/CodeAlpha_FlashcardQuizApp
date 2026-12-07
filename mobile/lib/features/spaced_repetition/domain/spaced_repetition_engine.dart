import 'fsrs_models.dart';

/// Abstraction isolating FSRS implementation details from application/UI layers
/// (FR-FSRS-07, NFR-16).
abstract interface class SpacedRepetitionEngine {
  String get algorithmVersion;
  String get parametersVersion;

  /// Calculates the next scheduling state for a card given a [rating] at [now].
  FsrsReviewOutcome review({
    required FsrsScheduleState current,
    required FsrsRating rating,
    required DateTime now,
    required FsrsConfig config,
  });

  /// Returns preview outcomes for all 4 ratings to show interval hints on buttons.
  Map<FsrsRating, FsrsReviewOutcome> previewAll({
    required FsrsScheduleState current,
    required DateTime now,
    required FsrsConfig config,
  });

  /// Computes probability of recall R(t, S) in [0, 1].
  double retrievability({
    required FsrsScheduleState state,
    required DateTime now,
  });
}
