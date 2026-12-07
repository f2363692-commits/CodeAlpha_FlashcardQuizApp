import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'motion_physics.dart';

/// Physics-based horizontal "Slide to Confirm" control with damped spring
/// snap-back, RTL directionality mirroring, and accessibility fallback.
class SlideToConfirm extends StatefulWidget {
  const SlideToConfirm({
    super.key,
    required this.label,
    required this.confirmedLabel,
    required this.onConfirmed,
    this.confirmThreshold = 0.82,
    this.accentColor,
  });

  final String label;
  final String confirmedLabel;
  final VoidCallback onConfirmed;
  final double confirmThreshold;
  final Color? accentColor;

  @override
  State<SlideToConfirm> createState() => _SlideToConfirmState();
}

class _SlideToConfirmState extends State<SlideToConfirm>
    with SingleTickerProviderStateMixin {
  late final AnimationController _dragCtrl;
  final GlobalKey _trackKey = GlobalKey();
  bool _confirmed = false;

  static const double _height = 56;
  static const double _thumbSize = 48;
  static const double _padding = 4;
  static const double _minWidth = 240;

  @override
  void initState() {
    super.initState();
    _dragCtrl = AnimationController.unbounded(vsync: this);
  }

  @override
  void dispose() {
    _dragCtrl.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_confirmed) return;
    setState(() => _confirmed = true);
    unawaited(HapticFeedback.heavyImpact());
    if (MotionPreferences.reduceMotion(context)) {
      _dragCtrl.value = 1.0;
    } else {
      unawaited(
        AppSprings.animate(
          _dragCtrl,
          from: _dragCtrl.value,
          to: 1.0,
          spring: AppSprings.snappy,
        ),
      );
    }
    widget.onConfirmed();
  }

  void _onDragUpdate(DragUpdateDetails details, double maxTravel, bool isRtl) {
    if (_confirmed || maxTravel <= 0) return;
    final signedDelta = isRtl ? -details.delta.dx : details.delta.dx;
    final next = (_dragCtrl.value + signedDelta / maxTravel).clamp(0.0, 1.0);
    _dragCtrl.value = next;
  }

  void _onDragEnd(DragEndDetails details, double maxTravel, bool isRtl) {
    if (_confirmed || maxTravel <= 0) return;
    final primaryVel = details.primaryVelocity ?? 0.0;
    final directedVel = (isRtl ? -primaryVel : primaryVel) / maxTravel;

    if (_dragCtrl.value >= widget.confirmThreshold || directedVel > 1.8) {
      _confirm();
      return;
    }

    if (MotionPreferences.reduceMotion(context)) {
      _dragCtrl.value = 0.0;
    } else {
      unawaited(
        AppSprings.animate(
          _dragCtrl,
          from: _dragCtrl.value,
          to: 0.0,
          velocity: directedVel,
          spring: AppSprings.elastic,
        ),
      );
    }
  }

  double _resolveMaxTravel() {
    final box = _trackKey.currentContext?.findRenderObject() as RenderBox?;
    final width = (box != null && box.hasSize) ? box.size.width : _minWidth;
    return (width - _thumbSize - _padding * 2).clamp(1.0, width);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = widget.accentColor ?? scheme.error;
    final thumbIconColor =
        ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
            ? Colors.white
            : Colors.black87;
    final direction = Directionality.of(context);
    final isRtl = direction == TextDirection.rtl;
    final accessible = MotionPreferences.accessibleNavigation(context) ||
        MotionPreferences.reduceMotion(context);

    // Avoid LayoutBuilder so AlertDialog/IntrinsicWidth measurement succeeds.
    return Semantics(
      button: true,
      label: _confirmed ? widget.confirmedLabel : widget.label,
      onTap: accessible ? _confirm : null,
      child: GestureDetector(
        onTap: accessible && !_confirmed ? _confirm : null,
        onHorizontalDragUpdate: (d) =>
            _onDragUpdate(d, _resolveMaxTravel(), isRtl),
        onHorizontalDragEnd: (d) =>
            _onDragEnd(d, _resolveMaxTravel(), isRtl),
        child: RepaintBoundary(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: _minWidth,
              minHeight: _height,
              maxHeight: _height,
            ),
            child: Container(
              key: _trackKey,
              height: _height,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(_height / 2),
                border: Border.all(color: accent.withValues(alpha: 0.4)),
              ),
              child: AnimatedBuilder(
                animation: _dragCtrl,
                builder: (context, child) {
                  final t = _dragCtrl.value.clamp(0.0, 1.0);

                  return CustomPaint(
                    painter: _SlideTrackFillPainter(
                      progress: t,
                      fillColor: accent.withValues(alpha: 0.18 + 0.16 * t),
                      radius: _height / 2,
                      thumbExtent: _thumbSize + _padding * 2,
                      textDirection: direction,
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: _thumbSize + _padding * 2,
                          ),
                          child: Text(
                            _confirmed ? widget.confirmedLabel : widget.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .labelLarge
                                ?.copyWith(
                                  color: accent.withValues(
                                    alpha: _confirmed
                                        ? 1.0
                                        : (1.0 - t * 0.8).clamp(0.2, 1.0),
                                  ),
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                        Padding(
                          padding:
                              const EdgeInsets.symmetric(horizontal: _padding),
                          child: Align(
                            alignment: AlignmentDirectional(-1.0 + 2.0 * t, 0),
                            child: Container(
                              width: _thumbSize,
                              height: _thumbSize,
                              decoration: BoxDecoration(
                                color: accent,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: accent.withValues(alpha: 0.32),
                                    blurRadius: 10,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: Icon(
                                _confirmed ? Icons.check : Icons.arrow_forward,
                                color: thumbIconColor,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SlideTrackFillPainter extends CustomPainter {
  const _SlideTrackFillPainter({
    required this.progress,
    required this.fillColor,
    required this.radius,
    required this.thumbExtent,
    required this.textDirection,
  });

  final double progress;
  final Color fillColor;
  final double radius;
  final double thumbExtent;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    final startExtent = thumbExtent.clamp(0.0, size.width);
    final fillWidth =
        (startExtent + progress * (size.width - startExtent)).clamp(0.0, size.width);
    final left = textDirection == TextDirection.rtl
        ? size.width - fillWidth
        : 0.0;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, 0, fillWidth, size.height),
      Radius.circular(radius),
    );
    canvas.drawRRect(rect, Paint()..color = fillColor);
  }

  @override
  bool shouldRepaint(covariant _SlideTrackFillPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.fillColor != fillColor ||
        oldDelegate.radius != radius ||
        oldDelegate.thumbExtent != thumbExtent ||
        oldDelegate.textDirection != textDirection;
  }
}
