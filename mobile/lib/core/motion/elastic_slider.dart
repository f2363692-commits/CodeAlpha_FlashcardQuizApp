import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion_physics.dart';

/// Elastic rubber-band slider with spring thumb recoil, edge overscroll bend,
/// quantized step support, and accessible Slider semantics.
class ElasticSlider extends StatefulWidget {
  const ElasticSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.semanticLabel,
    this.valueFormatter,
  });

  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final int? divisions;
  final String? semanticLabel;
  final String Function(double)? valueFormatter;

  @override
  State<ElasticSlider> createState() => _ElasticSliderState();
}

class _ElasticSliderState extends State<ElasticSlider>
    with SingleTickerProviderStateMixin {
  late final AnimationController _stretchCtrl;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _stretchCtrl = AnimationController.unbounded(vsync: this);
  }

  @override
  void dispose() {
    _stretchCtrl.dispose();
    super.dispose();
  }

  double get _normalized {
    final span = (widget.max - widget.min).abs();
    if (span <= 0) return 0;
    return ((widget.value - widget.min) / span).clamp(0.0, 1.0);
  }

  double _quantize(double raw) {
    final clamped = raw.clamp(widget.min, widget.max);
    final div = widget.divisions;
    if (div == null || div <= 0) return clamped;
    final step = (widget.max - widget.min) / div;
    return widget.min + ((clamped - widget.min) / step).round() * step;
  }

  void _updateFromLocalDx(double dx, double trackWidth, bool isRtl) {
    if (trackWidth <= 0) return;
    final ratioRaw = isRtl ? 1.0 - (dx / trackWidth) : dx / trackWidth;
    final clamped = ratioRaw.clamp(0.0, 1.0);
    final overscroll = ratioRaw - clamped;
    if (!MotionPreferences.reduceMotion(context)) {
      _stretchCtrl.value = (overscroll * 24.0).clamp(-10.0, 10.0);
    }
    widget.onChanged(_quantize(widget.min + clamped * (widget.max - widget.min)));
  }

  void _releaseSpring() {
    if (!mounted) return;
    setState(() => _dragging = false);
    if (MotionPreferences.reduceMotion(context)) {
      _stretchCtrl.value = 0.0;
    } else {
      unawaited(
        AppSprings.animate(
          _stretchCtrl,
          from: _stretchCtrl.value,
          to: 0.0,
          spring: AppSprings.elastic,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final fmt = widget.valueFormatter ?? (double v) => v.toStringAsFixed(2);
    final formatted = fmt(widget.value);
    final stepDelta = widget.divisions != null && widget.divisions! > 0
        ? (widget.max - widget.min) / widget.divisions!
        : (widget.max - widget.min) * 0.05;

    return Semantics(
      slider: true,
      label: widget.semanticLabel,
      value: formatted,
      increasedValue:
          fmt((widget.value + stepDelta).clamp(widget.min, widget.max)),
      decreasedValue:
          fmt((widget.value - stepDelta).clamp(widget.min, widget.max)),
      onIncrease: () => widget.onChanged(_quantize(widget.value + stepDelta)),
      onDecrease: () => widget.onChanged(_quantize(widget.value - stepDelta)),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 240.0;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) {
              setState(() => _dragging = true);
              _updateFromLocalDx(d.localPosition.dx, width, isRtl);
            },
            onHorizontalDragUpdate: (d) =>
                _updateFromLocalDx(d.localPosition.dx, width, isRtl),
            onHorizontalDragEnd: (_) => _releaseSpring(),
            onHorizontalDragCancel: _releaseSpring,
            onTapDown: (d) =>
                _updateFromLocalDx(d.localPosition.dx, width, isRtl),
            child: RepaintBoundary(
              child: SizedBox(
                width: double.infinity,
                height: 44,
                child: CustomPaint(
                  painter: _ElasticSliderPainter(
                    normalized: _normalized,
                    stretch: _stretchCtrl,
                    isRtl: isRtl,
                    dragging: _dragging,
                    activeColor: scheme.primary,
                    trackColor: scheme.surfaceContainerHighest,
                    thumbBorderColor: scheme.surface,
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

class _ElasticSliderPainter extends CustomPainter {
  _ElasticSliderPainter({
    required this.normalized,
    required Animation<double> stretch,
    required this.isRtl,
    required this.dragging,
    required this.activeColor,
    required this.trackColor,
    required this.thumbBorderColor,
  })  : _stretch = stretch,
        super(repaint: stretch);

  final double normalized;
  final Animation<double> _stretch;
  final bool isRtl;
  final bool dragging;
  final Color activeColor;
  final Color trackColor;
  final Color thumbBorderColor;

  @override
  void paint(Canvas canvas, Size size) {
    const horizontalPad = 14.0;
    if (size.width <= horizontalPad * 2 || size.height <= 0) return;
    final usableWidth = math.max(1.0, size.width - horizontalPad * 2);
    final visualNorm = isRtl ? 1.0 - normalized : normalized;
    final pull = _stretch.value;
    final cy = size.height / 2;

    final startX = horizontalPad + (pull < 0 ? pull * 0.45 : 0);
    final endX = size.width - horizontalPad + (pull > 0 ? pull * 0.45 : 0);
    final thumbX = (horizontalPad + visualNorm * usableWidth + pull * 0.7)
        .clamp(horizontalPad - 4, size.width - horizontalPad + 4);

    final trackPaint = Paint()
      ..color = trackColor
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(startX, cy), Offset(endX, cy), trackPaint);

    final activeStartX = isRtl ? endX : startX;
    final activePaint = Paint()
      ..color = activeColor
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(activeStartX, cy), Offset(thumbX, cy), activePaint);

    final radius = dragging ? 13.0 : 11.0;
    canvas.drawCircle(
      Offset(thumbX, cy),
      radius + 5,
      Paint()..color = activeColor.withValues(alpha: dragging ? 0.20 : 0.0),
    );
    canvas.drawCircle(
      Offset(thumbX, cy),
      radius,
      Paint()..color = activeColor,
    );
    canvas.drawCircle(
      Offset(thumbX, cy),
      radius,
      Paint()
        ..color = thumbBorderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(covariant _ElasticSliderPainter oldDelegate) {
    return oldDelegate.normalized != normalized ||
        oldDelegate.isRtl != isRtl ||
        oldDelegate.dragging != dragging ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.trackColor != trackColor;
  }
}
