import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'motion_physics.dart';

/// Interactive Sun <-> Crescent Moon theme switch driven by spring physics
/// and geometric SDF subtraction on a `CustomPainter`.
class InteractiveThemeSwitch extends StatefulWidget {
  const InteractiveThemeSwitch({
    super.key,
    required this.value,
    required this.title,
    required this.onChanged,
    this.subtitle,
  });

  final bool value;
  final String title;
  final String? subtitle;
  final ValueChanged<bool> onChanged;

  @override
  State<InteractiveThemeSwitch> createState() => _InteractiveThemeSwitchState();
}

class _InteractiveThemeSwitchState extends State<InteractiveThemeSwitch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _morphCtrl;

  @override
  void initState() {
    super.initState();
    _morphCtrl = AnimationController.unbounded(
      vsync: this,
      value: widget.value ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant InteractiveThemeSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      final target = widget.value ? 1.0 : 0.0;
      if (MotionPreferences.reduceMotion(context)) {
        _morphCtrl.value = target;
      } else {
        unawaited(
          AppSprings.animate(
            _morphCtrl,
            from: _morphCtrl.value,
            to: target,
            spring: AppSprings.gentle,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _morphCtrl.dispose();
    super.dispose();
  }

  void _toggle() {
    unawaited(HapticFeedback.selectionClick());
    widget.onChanged(!widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Semantics(
      toggled: widget.value,
      label: widget.title,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _toggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              RepaintBoundary(
                child: SizedBox(
                  width: 32,
                  height: 32,
                  child: CustomPaint(
                    painter: _SunMoonPainter(
                      progress: _morphCtrl,
                      sunColor: Colors.amber.shade600,
                      moonColor: scheme.primary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    if (widget.subtitle != null)
                      Text(
                        widget.subtitle!,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _ThemePillThumb(
                isDark: widget.value,
                progress: _morphCtrl,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThemePillThumb extends StatelessWidget {
  const _ThemePillThumb({
    required this.isDark,
    required Animation<double> progress,
  }) : _progress = progress;

  final bool isDark;
  final Animation<double> _progress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _progress,
        builder: (context, child) {
          final t = _progress.value.clamp(0.0, 1.0);
          final trackColor = Color.lerp(
            scheme.surfaceContainerHighest,
            scheme.primaryContainer,
            t,
          )!;
          final thumbColor = Color.lerp(
            scheme.outline,
            scheme.primary,
            t,
          )!;
          final xTravel = isRtl ? 22.0 * (1.0 - t) : 22.0 * t;

          return Container(
            width: 52,
            height: 30,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: trackColor,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(
                color: isDark ? scheme.primary : scheme.outlineVariant,
              ),
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Transform.translate(
                offset: Offset(xTravel, 0),
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: thumbColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SunMoonPainter extends CustomPainter {
  _SunMoonPainter({
    required Animation<double> progress,
    required this.sunColor,
    required this.moonColor,
  })  : _progress = progress,
        super(repaint: progress);

  final Animation<double> _progress;
  final Color sunColor;
  final Color moonColor;

  @override
  void paint(Canvas canvas, Size size) {
    final t = _progress.value.clamp(0.0, 1.0);
    final center = Offset(size.width / 2, size.height / 2);
    final discColor = Color.lerp(sunColor, moonColor, t) ?? moonColor;

    // 8 solar rays shrink smoothly as sun morphs into moon.
    final rayAlpha = (1.0 - t * 1.4).clamp(0.0, 1.0);
    if (rayAlpha > 0.01) {
      final rayPaint = Paint()
        ..color = sunColor.withValues(alpha: rayAlpha)
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round;
      final baseR = size.width * 0.28;
      final rayLen = 4.2 * rayAlpha;
      for (var i = 0; i < 8; i++) {
        final angle = i * (math.pi / 4) + t * 0.8;
        final dir = Offset(math.cos(angle), math.sin(angle));
        canvas.drawLine(
          center + dir * (baseR + 2.0),
          center + dir * (baseR + 2.0 + rayLen),
          rayPaint,
        );
      }
    }

    final radius = size.width * (0.24 + 0.08 * t);
    final discPath = Path()
      ..addOval(Rect.fromCircle(center: center, radius: radius));

    // True geometric boolean subtraction for crescent cutout regardless of background.
    if (t > 0.05) {
      final cutoutCenter =
          center + Offset(radius * (1.2 - 0.72 * t), -radius * 0.28 * t);
      final cutoutPath = Path()
        ..addOval(
          Rect.fromCircle(
            center: cutoutCenter,
            radius: radius * 0.78 * t,
          ),
        );
      final crescentPath = Path.combine(
        PathOperation.difference,
        discPath,
        cutoutPath,
      );
      canvas.drawPath(crescentPath, Paint()..color = discColor);
    } else {
      canvas.drawPath(discPath, Paint()..color = discColor);
    }
  }

  @override
  bool shouldRepaint(covariant _SunMoonPainter oldDelegate) {
    return oldDelegate.sunColor != sunColor ||
        oldDelegate.moonColor != moonColor;
  }
}
