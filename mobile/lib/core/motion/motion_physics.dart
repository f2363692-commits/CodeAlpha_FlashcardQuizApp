import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Shared spring presets and 2D Signed Distance Field (SDF) math helpers
/// for physics-driven motion across the application.
abstract final class AppSprings {
  /// Crisp, lightly damped response for buttons, tabs, and copy feedback.
  static const snappy = SpringDescription(
    mass: 1.0,
    stiffness: 420.0,
    damping: 26.0,
  );

  /// Smooth, critically balanced spring for theme morphs and search pills.
  static const gentle = SpringDescription(
    mass: 1.0,
    stiffness: 240.0,
    damping: 22.0,
  );

  /// Underdamped elastic spring for slider snap-back and bloom reveals.
  static const elastic = SpringDescription(
    mass: 1.0,
    stiffness: 300.0,
    damping: 14.0,
  );

  /// Helper to animate an unbounded [AnimationController] with a [SpringSimulation].
  static TickerFuture animate(
    AnimationController controller, {
    required double from,
    required double to,
    double velocity = 0.0,
    SpringDescription spring = snappy,
  }) {
    final simulation = SpringSimulation(spring, from, to, velocity);
    return controller.animateWith(simulation);
  }
}

/// Evaluates user accessibility preferences for motion reduction.
abstract final class MotionPreferences {
  static bool reduceMotion(BuildContext context) {
    return MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  static bool accessibleNavigation(BuildContext context) {
    return MediaQuery.maybeAccessibleNavigationOf(context) ?? false;
  }
}

/// 2D Signed Distance Field (SDF) primitives and polynomial smooth minimum (`smin`).
abstract final class SdfMath2D {
  static double circle(Offset p, Offset center, double radius) {
    return (p - center).distance - radius;
  }

  /// Polynomial smooth minimum (`smin`) for organic metaball blending.
  static double smoothMin(double a, double b, double k) {
    if (k <= 0.0001) return math.min(a, b);
    final h = ((0.5 + 0.5 * (b - a) / k)).clamp(0.0, 1.0);
    return b * (1.0 - h) + a * h - k * h * (1.0 - h);
  }
}
