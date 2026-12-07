import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'motion_physics.dart';

/// Reusable "Hold to Delete" pill with continuous SDF/arc fill progress,
/// spring recoil on early release, and reduced-motion/TalkBack tap fallback.
class HoldToDeleteButton extends StatefulWidget {
  const HoldToDeleteButton({
    super.key,
    required this.label,
    required this.onConfirmed,
    this.holdDuration = const Duration(milliseconds: 900),
    this.color,
  });

  final String label;
  final VoidCallback onConfirmed;
  final Duration holdDuration;
  final Color? color;

  @override
  State<HoldToDeleteButton> createState() => _HoldToDeleteButtonState();
}

class _HoldToDeleteButtonState extends State<HoldToDeleteButton>
    with TickerProviderStateMixin {
  late final AnimationController _holdCtrl;
  late final AnimationController _scaleCtrl;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    _holdCtrl = AnimationController(
      vsync: this,
      duration: widget.holdDuration,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && !_completed) {
          _completeAction();
        }
      });

    _scaleCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void dispose() {
    _holdCtrl.dispose();
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _completeAction() {
    _completed = true;
    unawaited(HapticFeedback.heavyImpact());
    if (!MotionPreferences.reduceMotion(context)) {
      unawaited(
        AppSprings.animate(
          _scaleCtrl,
          from: _scaleCtrl.value,
          to: 1.0,
          velocity: 2.0,
          spring: AppSprings.elastic,
        ),
      );
    }
    widget.onConfirmed();
  }

  void _startHold() {
    if (_completed) return;
    if (MotionPreferences.reduceMotion(context) ||
        MotionPreferences.accessibleNavigation(context)) {
      _completeAction();
      return;
    }
    unawaited(HapticFeedback.lightImpact());
    unawaited(_holdCtrl.forward());
    unawaited(
      AppSprings.animate(
        _scaleCtrl,
        from: _scaleCtrl.value,
        to: 0.96,
        spring: AppSprings.snappy,
      ),
    );
  }

  void _cancelHold() {
    if (_completed) return;
    if (_holdCtrl.isAnimating || _holdCtrl.value > 0) {
      unawaited(_holdCtrl.reverse());
    }
    unawaited(
      AppSprings.animate(
        _scaleCtrl,
        from: _scaleCtrl.value,
        to: 1.0,
        spring: AppSprings.elastic,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dangerColor = widget.color ?? scheme.error;

    return Semantics(
      button: true,
      label: widget.label,
      onLongPress: _completeAction,
      child: GestureDetector(
        onTapDown: (_) => _startHold(),
        onTapUp: (_) => _cancelHold(),
        onTapCancel: _cancelHold,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _scaleCtrl,
            builder: (context, child) => Transform.scale(
              scale: _scaleCtrl.value.clamp(0.90, 1.06),
              child: child,
            ),
            child: CustomPaint(
              painter: _HoldProgressPainter(
                progress: _holdCtrl,
                dangerColor: dangerColor,
                trackColor: dangerColor.withValues(alpha: 0.12),
              ),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.delete_outline, color: dangerColor, size: 20),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        widget.label,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              color: dangerColor,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HoldProgressPainter extends CustomPainter {
  _HoldProgressPainter({
    required Animation<double> progress,
    required this.dangerColor,
    required this.trackColor,
  })  : _progress = progress,
        super(repaint: progress);

  final Animation<double> _progress;
  final Color dangerColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(14));

    canvas.drawRRect(rrect, Paint()..color = trackColor);
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = dangerColor.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25,
    );

    final p = _progress.value.clamp(0.0, 1.0);
    if (p <= 0.001) return;

    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width * p, size.height),
      Paint()
        ..color = dangerColor.withValues(alpha: 0.22 + (0.18 * math.sin(p * math.pi))),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HoldProgressPainter oldDelegate) {
    return oldDelegate.dangerColor != dangerColor ||
        oldDelegate.trackColor != trackColor;
  }
}
