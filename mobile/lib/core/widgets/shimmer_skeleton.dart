import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Smooth, centralized shimmer animation driven by [SkeletonTheme].
///
/// Honors accessibility reduce-motion settings and directionality (RTL/LTR).
class ShimmerEffect extends StatefulWidget {
  const ShimmerEffect({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  State<ShimmerEffect> createState() => _ShimmerEffectState();
}

class _ShimmerEffectState extends State<ShimmerEffect>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skeletonTheme =
        Theme.of(context).extension<SkeletonTheme>() ?? SkeletonTheme.light;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    if (disableAnimations) {
      return widget.child;
    }

    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_controller.value);
        final slide = (t * 2.4) - 1.2;
        final beginX = isRtl ? -slide - 0.8 : slide - 0.8;
        final endX = isRtl ? -slide + 0.8 : slide + 0.8;

        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) {
            return LinearGradient(
              begin: Alignment(beginX, -0.2),
              end: Alignment(endX, 0.2),
              colors: [
                skeletonTheme.baseColor,
                skeletonTheme.highlightColor,
                skeletonTheme.baseColor,
              ],
              stops: const [0.15, 0.5, 0.85],
            ).createShader(bounds);
          },
          child: child,
        );
      },
    );
  }
}

/// Rectangular skeleton placeholder using [SkeletonTheme.baseColor].
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = 10,
  });

  final double? width;
  final double height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final skeletonTheme =
        Theme.of(context).extension<SkeletonTheme>() ?? SkeletonTheme.light;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: skeletonTheme.baseColor,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
    );
  }
}

/// Proportional text-line skeleton placeholder.
class SkeletonLine extends StatelessWidget {
  const SkeletonLine({
    super.key,
    this.widthFactor = 1.0,
    this.height = 14,
  });

  final double widthFactor;
  final double height;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: widthFactor,
      child: SkeletonBox(
        height: height,
        borderRadius: height / 2,
      ),
    );
  }
}

/// Circular skeleton placeholder for avatars and icon badges.
class SkeletonCircle extends StatelessWidget {
  const SkeletonCircle({
    super.key,
    required this.size,
  });

  final double size;

  @override
  Widget build(BuildContext context) {
    final skeletonTheme =
        Theme.of(context).extension<SkeletonTheme>() ?? SkeletonTheme.light;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: skeletonTheme.baseColor,
        shape: BoxShape.circle,
      ),
    );
  }
}
