import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'motion_physics.dart';

/// Reusable "Liquid Copy" button using 2D SDF metaball (`smin`) droplet physics
/// and spring transitions to morph from copy to confirmed state cleanly.
class LiquidCopyButton extends StatefulWidget {
  const LiquidCopyButton({
    super.key,
    required this.textToCopy,
    required this.copyLabel,
    required this.copiedLabel,
    this.resetDelay = const Duration(milliseconds: 1600),
    this.onCopied,
  });

  final String textToCopy;
  final String copyLabel;
  final String copiedLabel;
  final Duration resetDelay;
  final VoidCallback? onCopied;

  @override
  State<LiquidCopyButton> createState() => _LiquidCopyButtonState();
}

class _LiquidCopyButtonState extends State<LiquidCopyButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _resetTimer;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController.unbounded(vsync: this);
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _handleCopy() async {
    await Clipboard.setData(ClipboardData(text: widget.textToCopy));
    await HapticFeedback.selectionClick();
    widget.onCopied?.call();

    _resetTimer?.cancel();
    if (!mounted) return;

    setState(() => _copied = true);
    if (MotionPreferences.reduceMotion(context)) {
      _controller.value = 1.0;
    } else {
      unawaited(
        AppSprings.animate(
          _controller,
          from: _controller.value,
          to: 1.0,
          spring: AppSprings.elastic,
        ),
      );
    }

    _resetTimer = Timer(widget.resetDelay, () {
      if (!mounted) return;
      setState(() => _copied = false);
      if (MotionPreferences.reduceMotion(context)) {
        _controller.value = 0.0;
      } else {
        unawaited(
          AppSprings.animate(
            _controller,
            from: _controller.value,
            to: 0.0,
            spring: AppSprings.snappy,
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final activeColor = scheme.primary;
    final surfaceColor = scheme.surfaceContainerHigh;

    return Semantics(
      button: true,
      label: _copied ? widget.copiedLabel : widget.copyLabel,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: _handleCopy,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _LiquidCopyPainter(
              progress: _controller,
              activeColor: activeColor,
              surfaceColor: surfaceColor,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: Icon(
                      _copied ? Icons.check : Icons.content_copy_outlined,
                      key: ValueKey(_copied),
                      size: 16,
                      color: _copied ? scheme.onPrimary : scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _copied ? widget.copiedLabel : widget.copyLabel,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: _copied
                              ? scheme.onPrimary
                              : scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LiquidCopyPainter extends CustomPainter {
  _LiquidCopyPainter({
    required Animation<double> progress,
    required this.activeColor,
    required this.surfaceColor,
  })  : _progress = progress,
        super(repaint: progress);

  final Animation<double> _progress;
  final Color activeColor;
  final Color surfaceColor;

  @override
  void paint(Canvas canvas, Size size) {
    final p = _progress.value.clamp(0.0, 1.25);
    final pillRect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    canvas.drawRRect(pillRect, Paint()..color = surfaceColor);

    if (p <= 0.01) return;

    canvas.save();
    canvas.clipRRect(pillRect);

    // 2D SDF metaball droplet expanding from the icon end via smin geometry.
    final startCenter = Offset(14, size.height * 0.5);
    final endCenter = Offset(size.width * 0.65, size.height * 0.5);
    final t = p.clamp(0.0, 1.0);
    final dropletCenter = Offset.lerp(startCenter, endCenter, t)!;
    final r1 = size.height * (0.45 + t * 1.4);
    final r2 = size.height * (0.25 + (1.0 - (t - 0.5).abs() * 2.0) * 0.45);

    final path = Path()
      ..addOval(Rect.fromCircle(center: startCenter, radius: r1))
      ..addOval(Rect.fromCircle(center: dropletCenter, radius: r2));
    // Smooth organic bridge evaluated using SdfMath2D around midpoint.
    final mid = Offset.lerp(startCenter, dropletCenter, 0.5)!;
    final bridgeDist = SdfMath2D.smoothMin(
      SdfMath2D.circle(mid, startCenter, r1),
      SdfMath2D.circle(mid, dropletCenter, r2),
      8.0,
    );
    if (bridgeDist < 0) {
      path.addOval(
        Rect.fromCircle(center: mid, radius: bridgeDist.abs() + 6.0),
      );
    }

    canvas.drawPath(
      path,
      Paint()..color = activeColor.withValues(alpha: t),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LiquidCopyPainter oldDelegate) {
    return oldDelegate.activeColor != activeColor ||
        oldDelegate.surfaceColor != surfaceColor;
  }
}
