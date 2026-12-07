import 'package:flashcard_quiz_app/features/spaced_repetition/domain/fsrs5_engine.dart';
import 'package:flashcard_quiz_app/features/spaced_repetition/domain/fsrs_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const engine = Fsrs5Engine();
  const config = FsrsConfig();
  final baseNow = DateTime.utc(2026, 12, 6, 10, 0);

  group('Fsrs5Engine reference tests (FR-FSRS-01..07, NFR-14)', () {
    test('pins algorithmVersion and parametersVersion', () {
      expect(engine.algorithmVersion, 'fsrs-5');
      expect(engine.parametersVersion, 'default-w19-v5');

      final initial = FsrsScheduleState.initial(cardId: 'c1', now: baseNow);
      final outcome = engine.review(
        current: initial,
        rating: FsrsRating.good,
        now: baseNow,
        config: config,
      );
      expect(outcome.nextState.algorithmVersion, 'fsrs-5');
      expect(outcome.nextState.parametersVersion, 'default-w19-v5');
      expect(outcome.nextState.reps, 1);
    });

    test('new card transitions across Again / Hard / Good / Easy', () {
      final initial = FsrsScheduleState.initial(cardId: 'c1', now: baseNow);
      final previews = engine.previewAll(
        current: initial,
        now: baseNow,
        config: config,
      );

      expect(
        previews[FsrsRating.again]!.nextState.state,
        FsrsCardState.learning,
      );
      expect(
        previews[FsrsRating.again]!.intervalDuration,
        const Duration(minutes: 1),
      );
      expect(
        previews[FsrsRating.good]!.nextState.state,
        FsrsCardState.learning,
      );
      expect(
        previews[FsrsRating.good]!.intervalDuration,
        const Duration(minutes: 10),
      );
      expect(
        previews[FsrsRating.easy]!.nextState.state,
        FsrsCardState.review,
      );
      expect(previews[FsrsRating.easy]!.intervalDuration.inDays, greaterThanOrEqualTo(1));
    });

    test('difficulty stays clamped in [1.0, 10.0] and lapses increment on Again', () {
      var state = FsrsScheduleState.initial(cardId: 'c2', now: baseNow);
      state = engine
          .review(
            current: state,
            rating: FsrsRating.easy,
            now: baseNow,
            config: config,
          )
          .nextState;

      expect(state.state, FsrsCardState.review);
      expect(state.difficulty, inInclusiveRange(1.0, 10.0));

      final afterDay = state.dueAt;
      final lapseOutcome = engine.review(
        current: state,
        rating: FsrsRating.again,
        now: afterDay,
        config: config,
      );

      expect(lapseOutcome.nextState.state, FsrsCardState.relearning);
      expect(lapseOutcome.nextState.lapses, 1);
      expect(lapseOutcome.nextState.difficulty, inInclusiveRange(1.0, 10.0));
    });

    test('respects maximumIntervalDays and retrievability decays over time', () {
      const cappedConfig = FsrsConfig(maximumIntervalDays: 30);
      final initial = FsrsScheduleState.initial(cardId: 'c3', now: baseNow);
      var state = engine
          .review(
            current: initial,
            rating: FsrsRating.easy,
            now: baseNow,
            config: cappedConfig,
          )
          .nextState;

      for (var i = 0; i < 6; i++) {
        final outcome = engine.review(
          current: state,
          rating: FsrsRating.easy,
          now: state.dueAt,
          config: cappedConfig,
        );
        state = outcome.nextState;
        expect(outcome.intervalDuration.inDays, lessThanOrEqualTo(30));
      }

      final rAtReview = engine.retrievability(
        state: state,
        now: state.lastReviewAt!,
      );
      final rLater = engine.retrievability(
        state: state,
        now: state.lastReviewAt!.add(const Duration(days: 15)),
      );
      expect(rAtReview, closeTo(1.0, 0.001));
      expect(rLater, lessThan(rAtReview));
      expect(rLater, greaterThan(0.0));
    });

    test('DEF-003 same-day Review updates stability via short-term formula & validates weights', () {
      final initial = FsrsScheduleState.initial(cardId: 'c4', now: baseNow);
      final afterEasy = engine
          .review(
            current: initial,
            rating: FsrsRating.easy,
            now: baseNow,
            config: config,
          )
          .nextState;
      expect(afterEasy.state, FsrsCardState.review);
      expect(afterEasy.stability, closeTo(15.69105, 0.0001));

      // Same-day review (elapsedDays == 0) should apply w17/w18 short-term update
      final sameDayGood = engine.review(
        current: afterEasy,
        rating: FsrsRating.good,
        now: baseNow,
        config: config,
      );
      expect(sameDayGood.nextState.state, FsrsCardState.review);
      expect(sameDayGood.nextState.stability, closeTo(22.08941, 0.001));

      final sameDayAgain = engine.review(
        current: afterEasy,
        rating: FsrsRating.again,
        now: baseNow,
        config: config,
      );
      expect(sameDayAgain.nextState.state, FsrsCardState.relearning);
      expect(sameDayAgain.nextState.lapses, 1);
      expect(sameDayAgain.nextState.stability, lessThan(afterEasy.stability));

      expect(
        () => engine.review(
          current: initial,
          rating: FsrsRating.good,
          now: baseNow,
          config: const FsrsConfig(weights: [1.0, 2.0]),
        ),
        throwsArgumentError,
      );
    });
  });
}
