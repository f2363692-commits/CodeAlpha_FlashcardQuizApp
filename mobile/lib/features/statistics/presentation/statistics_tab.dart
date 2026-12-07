import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/providers.dart';
import '../../../core/localization/l10n/app_localizations.dart';
import '../../../core/motion/motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_skeletons.dart';
import '../../spaced_repetition/domain/fsrs_models.dart';
import '../data/statistics_repository.dart';

class StatisticsTab extends ConsumerWidget {
  const StatisticsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final statsAsync = ref.watch(statisticsSummaryProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.navStats)),
      body: statsAsync.when(
        skipLoadingOnReload: true,
        data: (summary) => _StatisticsBody(summary: summary),
        loading: () => const StatisticsSkeleton(),
        error: (_, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.errorGeneric),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () => ref.invalidate(statisticsSummaryProvider),
                child: Text(l10n.retry),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatisticsBody extends StatelessWidget {
  const _StatisticsBody({required this.summary});

  final StatisticsSummary summary;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final totalRatings = summary.ratingDistribution.values.fold<int>(
      0,
      (sum, v) => sum + v,
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        MetaballShaderBanner(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(
                Icons.insights_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.statsOverview,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text(l10n.dueCountLabel(summary.dueToday)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.75,
          children: [
            _StatMetricCard(
              label: l10n.statsTotalCards,
              value: '${summary.totalCards}',
              icon: Icons.style_outlined,
            ),
            _StatMetricCard(
              label: l10n.statsTotalDecks,
              value: '${summary.totalDecks}',
              icon: Icons.folder_outlined,
            ),
            _StatMetricCard(
              label: l10n.statsNewCards,
              value: '${summary.newCards}',
              icon: Icons.fiber_new_outlined,
            ),
            _StatMetricCard(
              label: l10n.statsDueToday,
              value: '${summary.dueToday}',
              icon: Icons.schedule,
            ),
            _StatMetricCard(
              label: l10n.statsOverdue,
              value: '${summary.overdueCards}',
              icon: Icons.warning_amber_outlined,
            ),
            _StatMetricCard(
              label: l10n.statsReviewsToday,
              value: '${summary.reviewsToday} / ${summary.reviewsLast7Days}',
              subtitle: l10n.statsReviewsWeek,
              icon: Icons.check_circle_outline,
            ),
          ],
        ),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.statsActivityTitle,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 196,
                  child: _ActivityBarChart(points: summary.dailyActivity),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.statsRatingsTitle,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                if (totalRatings == 0)
                  Text(l10n.statsNoReviews)
                else ...[
                  _RatingDistributionRow(
                    label: l10n.ratingAgain,
                    icon: Icons.replay,
                    count: summary.ratingDistribution[FsrsRating.again] ?? 0,
                    total: totalRatings,
                    color: context.semanticColors.ratingAgain,
                  ),
                  _RatingDistributionRow(
                    label: l10n.ratingHard,
                    icon: Icons.trending_flat,
                    count: summary.ratingDistribution[FsrsRating.hard] ?? 0,
                    total: totalRatings,
                    color: context.semanticColors.ratingHard,
                  ),
                  _RatingDistributionRow(
                    label: l10n.ratingGood,
                    icon: Icons.check,
                    count: summary.ratingDistribution[FsrsRating.good] ?? 0,
                    total: totalRatings,
                    color: context.semanticColors.ratingGood,
                  ),
                  _RatingDistributionRow(
                    label: l10n.ratingEasy,
                    icon: Icons.bolt,
                    count: summary.ratingDistribution[FsrsRating.easy] ?? 0,
                    total: totalRatings,
                    color: context.semanticColors.ratingEasy,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _StatMetricCard extends StatelessWidget {
  const _StatMetricCard({
    required this.label,
    required this.value,
    required this.icon,
    this.subtitle,
  });

  final String label;
  final String value;
  final IconData icon;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
              ],
            ),
            Text(
              value,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                style: Theme.of(context).textTheme.labelSmall,
              ),
          ],
        ),
      ),
    );
  }
}

class _ActivityBarChart extends StatelessWidget {
  const _ActivityBarChart({required this.points});

  final List<DailyReviewPoint> points;

  @override
  Widget build(BuildContext context) {
    final maxY = points.fold<int>(
      0,
      (prev, p) => p.count > prev ? p.count : prev,
    );
    final interval = maxY <= 4 ? 1.0 : (maxY / 4).ceilToDouble();
    final chartMaxY = maxY == 0
        ? 4.0
        : ((maxY / interval).ceil() * interval).toDouble();
    final leftReservedSize = chartMaxY >= 1000
        ? 44.0
        : chartMaxY >= 100
            ? 38.0
            : 34.0;
    final barColor = Theme.of(context).colorScheme.primary;
    final gridColor = context.semanticColors.chartGrid;
    final dateFmt = DateFormat('M/d');

    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: BarChart(
        BarChartData(
          minY: 0,
          maxY: chartMaxY,
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: interval,
            getDrawingHorizontalLine: (_) => FlLine(
              color: gridColor,
              strokeWidth: 1,
            ),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: leftReservedSize,
                interval: interval,
                getTitlesWidget: (value, meta) {
                  if ((value % 1).abs() > 0.01) {
                    return const SizedBox.shrink();
                  }
                  return SideTitleWidget(
                    meta: meta,
                    space: 8,
                    child: Text(
                      '${value.toInt()}',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  );
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 28,
                getTitlesWidget: (value, meta) {
                  final idx = value.toInt();
                  if (idx < 0 || idx >= points.length || idx % 3 != 0) {
                    return const SizedBox.shrink();
                  }
                  return SideTitleWidget(
                    meta: meta,
                    space: 8,
                    child: Text(
                      dateFmt.format(points[idx].date),
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  );
                },
              ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < points.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: points[i].count.toDouble(),
                    color: barColor,
                    width: 12,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _RatingDistributionRow extends StatelessWidget {
  const _RatingDistributionRow({
    required this.label,
    required this.icon,
    required this.count,
    required this.total,
    required this.color,
  });

  final String label;
  final IconData icon;
  final int count;
  final int total;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final ratio = total == 0 ? 0.0 : count / total;
    final pct = (ratio * 100).round();

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(child: Text(label)),
              Text('$count ($pct%)'),
            ],
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: ratio,
            color: color,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
          ),
        ],
      ),
    );
  }
}
