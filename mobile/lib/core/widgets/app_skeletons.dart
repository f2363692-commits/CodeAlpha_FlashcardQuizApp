import 'package:flutter/material.dart';

import 'shimmer_skeleton.dart';

/// Realistic skeleton mirroring `StudyHomeTab`'s flashcard list layout.
class StudyHomeCardsSkeleton extends StatelessWidget {
  const StudyHomeCardsSkeleton({super.key, this.itemCount = 4});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return ShimmerEffect(
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        itemCount: itemCount,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) => const _FlashcardSkeletonItem(),
      ),
    );
  }
}

class _FlashcardSkeletonItem extends StatelessWidget {
  const _FlashcardSkeletonItem();

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonLine(widthFactor: 0.88, height: 16),
                      SizedBox(height: 8),
                      SkeletonLine(widthFactor: 0.56, height: 14),
                    ],
                  ),
                ),
                SizedBox(width: 12),
                SkeletonBox(width: 24, height: 24, borderRadius: 6),
              ],
            ),
            SizedBox(height: 14),
            Row(
              children: [
                SkeletonBox(width: 92, height: 28, borderRadius: 10),
                SizedBox(width: 8),
                SkeletonBox(width: 78, height: 28, borderRadius: 10),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Realistic skeleton mirroring `DecksTab` deck cards.
class DecksListSkeleton extends StatelessWidget {
  const DecksListSkeleton({super.key, this.itemCount = 5});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return ShimmerEffect(
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        itemCount: itemCount,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) => const Card(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                SkeletonCircle(size: 42),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonLine(widthFactor: 0.55, height: 16),
                      SizedBox(height: 8),
                      SkeletonLine(widthFactor: 0.75, height: 12),
                    ],
                  ),
                ),
                SizedBox(width: 12),
                SkeletonBox(width: 22, height: 22, borderRadius: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Realistic skeleton mirroring `DeckDetailScreen`.
class DeckDetailSkeleton extends StatelessWidget {
  const DeckDetailSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return ShimmerEffect(
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: SkeletonBox(height: 48, borderRadius: 12),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: SkeletonBox(height: 48, borderRadius: 12),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 88),
              itemCount: 4,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, _) => const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonLine(widthFactor: 0.82, height: 15),
                      SizedBox(height: 8),
                      SkeletonLine(widthFactor: 0.48, height: 12),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Realistic skeleton mirroring `StudySessionScreen`.
class StudySessionSkeleton extends StatelessWidget {
  const StudySessionSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const ShimmerEffect(
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                SkeletonBox(width: 110, height: 32, borderRadius: 10),
                Spacer(),
                SkeletonBox(width: 48, height: 18, borderRadius: 6),
              ],
            ),
          ),
          SkeletonBox(height: 4, borderRadius: 0),
          Expanded(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SkeletonLine(widthFactor: 0.35, height: 12),
                          SizedBox(height: 16),
                          SkeletonLine(widthFactor: 0.92, height: 20),
                          SizedBox(height: 10),
                          SkeletonLine(widthFactor: 0.72, height: 20),
                          SizedBox(height: 18),
                          SkeletonBox(height: 120, borderRadius: 12),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: 16),
                  SkeletonBox(height: 48, borderRadius: 12),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Row(
              children: [
                Expanded(child: SkeletonBox(height: 48, borderRadius: 12)),
                SizedBox(width: 12),
                Expanded(child: SkeletonBox(height: 48, borderRadius: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Realistic skeleton mirroring `StatisticsTab` (KPI grid, bar chart, ratings).
class StatisticsSkeleton extends StatelessWidget {
  const StatisticsSkeleton({super.key});

  static const List<double> _barHeights = [
    36,
    64,
    24,
    88,
    52,
    40,
    96,
    72,
    32,
    60,
    110,
    48,
    82,
    68,
  ];

  @override
  Widget build(BuildContext context) {
    return ShimmerEffect(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          const SkeletonLine(widthFactor: 0.36, height: 20),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.75,
            children: List.generate(
              6,
              (_) => const Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      SkeletonLine(widthFactor: 0.65, height: 12),
                      SkeletonLine(widthFactor: 0.35, height: 24),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SkeletonLine(widthFactor: 0.55, height: 16),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 160,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (final h in _barHeights)
                          SkeletonBox(
                            width: 10,
                            height: h,
                            borderRadius: 4,
                          ),
                      ],
                    ),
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
                  const SkeletonLine(widthFactor: 0.45, height: 16),
                  const SizedBox(height: 14),
                  for (var i = 0; i < 4; i++) ...[
                    const Row(
                      children: [
                        Expanded(child: SkeletonLine(widthFactor: 0.35, height: 12)),
                        SkeletonBox(width: 48, height: 12, borderRadius: 6),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const SkeletonBox(height: 8, borderRadius: 4),
                    if (i < 3) const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
