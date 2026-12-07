import '../../../core/database/app_database.dart';
import '../../spaced_repetition/domain/fsrs_models.dart';

class DailyReviewPoint {
  const DailyReviewPoint({
    required this.date,
    required this.count,
  });

  final DateTime date;
  final int count;
}

class StatisticsSummary {
  const StatisticsSummary({
    required this.totalCards,
    required this.totalDecks,
    required this.newCards,
    required this.dueToday,
    required this.overdueCards,
    required this.reviewsToday,
    required this.reviewsLast7Days,
    required this.ratingDistribution,
    required this.dailyActivity,
  });

  final int totalCards;
  final int totalDecks;
  final int newCards;
  final int dueToday;
  final int overdueCards;
  final int reviewsToday;
  final int reviewsLast7Days;
  final Map<FsrsRating, int> ratingDistribution;
  final List<DailyReviewPoint> dailyActivity;
}

/// Computes all progress indicators strictly from actual database tables
/// and append-only review logs (FR-STAT-01..05).
class StatisticsRepository {
  StatisticsRepository(this._db);

  final AppDatabase _db;

  Stream<StatisticsSummary> watchSummary() {
    final trigger = _db.customSelect(
      'SELECT 1',
      readsFrom: {
        _db.flashcards,
        _db.decks,
        _db.fsrsStates,
        _db.reviewLogs,
      },
    );

    return trigger.watch().asyncMap((_) => computeSummary());
  }

  Future<StatisticsSummary> computeSummary() async {
    final nowLocal = DateTime.now();
    final nowUtc = nowLocal.toUtc();
    final startOfTodayLocal =
        DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    final startOfTodayUtcMs = startOfTodayLocal.toUtc().millisecondsSinceEpoch;
    final sevenDaysAgoUtcMs = startOfTodayLocal
        .subtract(const Duration(days: 6))
        .toUtc()
        .millisecondsSinceEpoch;
    final fourteenDaysAgoUtcMs = startOfTodayLocal
        .subtract(const Duration(days: 13))
        .toUtc()
        .millisecondsSinceEpoch;

    final activeCards = await (_db.select(_db.flashcards)
          ..where((c) => c.deletedAt.isNull()))
        .get();
    final activeCardIds = {for (final c in activeCards) c.id};

    final activeDecks = await (_db.select(_db.decks)
          ..where((d) => d.deletedAt.isNull()))
        .get();

    final fsrsRows = await _db.select(_db.fsrsStates).get();
    var newCount = 0;
    var dueCount = 0;
    var overdueCount = 0;
    final nowUtcMs = nowUtc.millisecondsSinceEpoch;

    for (final s in fsrsRows) {
      if (!activeCardIds.contains(s.cardId)) continue;
      if (s.state == FsrsCardState.newCard.value) {
        newCount++;
      }
      if (s.dueAt <= nowUtcMs) {
        dueCount++;
      }
      if (s.state != FsrsCardState.newCard.value &&
          s.dueAt < startOfTodayUtcMs) {
        overdueCount++;
      }
    }

    final logs = await _db.select(_db.reviewLogs).get();
    var reviewsToday = 0;
    var reviewsWeek = 0;
    final distribution = <FsrsRating, int>{
      FsrsRating.again: 0,
      FsrsRating.hard: 0,
      FsrsRating.good: 0,
      FsrsRating.easy: 0,
    };

    final dailyBuckets = <DateTime, int>{};
    for (var i = 13; i >= 0; i--) {
      final d = startOfTodayLocal.subtract(Duration(days: i));
      dailyBuckets[d] = 0;
    }

    for (final log in logs) {
      final rating = FsrsRating.fromValue(log.rating);
      distribution[rating] = (distribution[rating] ?? 0) + 1;

      if (log.reviewedAt >= startOfTodayUtcMs) {
        reviewsToday++;
      }
      if (log.reviewedAt >= sevenDaysAgoUtcMs) {
        reviewsWeek++;
      }
      if (log.reviewedAt >= fourteenDaysAgoUtcMs) {
        final localDate = DateTime.fromMillisecondsSinceEpoch(
          log.reviewedAt,
          isUtc: true,
        ).toLocal();
        final dayKey = DateTime(localDate.year, localDate.month, localDate.day);
        if (dailyBuckets.containsKey(dayKey)) {
          dailyBuckets[dayKey] = dailyBuckets[dayKey]! + 1;
        }
      }
    }

    final dailyActivity = dailyBuckets.entries
        .map((e) => DailyReviewPoint(date: e.key, count: e.value))
        .toList();

    return StatisticsSummary(
      totalCards: activeCards.length,
      totalDecks: activeDecks.length,
      newCards: newCount,
      dueToday: dueCount,
      overdueCards: overdueCount,
      reviewsToday: reviewsToday,
      reviewsLast7Days: reviewsWeek,
      ratingDistribution: distribution,
      dailyActivity: dailyActivity,
    );
  }
}
