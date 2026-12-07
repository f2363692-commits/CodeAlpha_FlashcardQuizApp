import 'dart:async';

import 'package:flutter/material.dart';

import 'motion_physics.dart';

/// Physics-smoothed progress stepper header with damped-spring bar fill and
/// optional discrete step indicators for compact study decks.
class AnimatedStepper extends StatefulWidget {
  const AnimatedStepper({
    super.key,
    required this.currentStep,
    required this.totalSteps,
    this.leading,
  });

  /// Zero-based index of the active step.
  final int currentStep;
  final int totalSteps;
  final Widget? leading;

  @override
  State<AnimatedStepper> createState() => _AnimatedStepperState();
}

class _AnimatedStepperState extends State<AnimatedStepper>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progressCtrl;

  double get _targetRatio {
    if (widget.totalSteps <= 0) return 0;
    return ((widget.currentStep + 1) / widget.totalSteps).clamp(0.0, 1.0);
  }

  @override
  void initState() {
    super.initState();
    _progressCtrl = AnimationController.unbounded(
      vsync: this,
      value: _targetRatio,
    );
  }

  @override
  void didUpdateWidget(covariant AnimatedStepper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentStep != widget.currentStep ||
        oldWidget.totalSteps != widget.totalSteps) {
      if (MotionPreferences.reduceMotion(context)) {
        _progressCtrl.value = _targetRatio;
      } else {
        unawaited(
          AppSprings.animate(
            _progressCtrl,
            from: _progressCtrl.value,
            to: _targetRatio,
            spring: AppSprings.snappy,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _progressCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final displayCurrent =
        widget.totalSteps == 0 ? 0 : (widget.currentStep + 1).clamp(1, widget.totalSteps);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              if (widget.leading != null) widget.leading!,
              const Spacer(),
              AnimatedSwitcher(
                duration: MotionPreferences.reduceMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                child: Text(
                  '$displayCurrent / ${widget.totalSteps}',
                  key: ValueKey('$displayCurrent/${widget.totalSteps}'),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ],
          ),
        ),
        RepaintBoundary(
          child: SizedBox(
            height: 6,
            width: double.infinity,
            child: CustomPaint(
              painter: _StepperTrackPainter(
                progress: _progressCtrl,
                activeColor: scheme.primary,
                trackColor: scheme.surfaceContainerHighest,
                isRtl: isRtl,
                stepCount: widget.totalSteps <= 10 ? widget.totalSteps : 0,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StepperTrackPainter extends CustomPainter {
  _StepperTrackPainter({
    required Animation<double> progress,
    required this.activeColor,
    required this.trackColor,
    required this.isRtl,
    required this.stepCount,
  })  : _progress = progress,
        super(repaint: progress);

  final Animation<double> _progress;
  final Color activeColor;
  final Color trackColor;
  final bool isRtl;
  final int stepCount;

  @override
  void paint(Canvas canvas, Size size) {
    final p = _progress.value.clamp(0.0, 1.0);
    final trackRect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(3),
    );
    canvas.drawRRect(trackRect, Paint()..color = trackColor);

    if (p > 0.001) {
      final fillWidth = size.width * p;
      final fillRect = isRtl
          ? Rect.fromLTWH(size.width - fillWidth, 0, fillWidth, size.height)
          : Rect.fromLTWH(0, 0, fillWidth, size.height);
      canvas.drawRRect(
        RRect.fromRectAndRadius(fillRect, const Radius.circular(3)),
        Paint()..color = activeColor,
      );
    }

    if (stepCount > 1) {
      final notchPaint = Paint()
        ..color = trackColor.withValues(alpha: 0.6)
        ..strokeWidth = 1.5;
      for (var i = 1; i < stepCount; i++) {
        final x = size.width * (i / stepCount);
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), notchPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StepperTrackPainter oldDelegate) {
    return oldDelegate.activeColor != activeColor ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.isRtl != isRtl ||
        oldDelegate.stepCount != stepCount;
  }
}
