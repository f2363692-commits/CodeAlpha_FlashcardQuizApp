import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'motion_physics.dart';

/// Share button with radial 2D SDF petal bloom feedback driven by spring physics.
class ShareBloomButton extends StatefulWidget {
  const ShareBloomButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    this.petalCount = 6,
  });

  final String tooltip;
  final FutureOr<void> Function() onPressed;
  final int petalCount;

  @override
  State<ShareBloomButton> createState() => _ShareBloomButtonState();
}

class _ShareBloomButtonState extends State<ShareBloomButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bloomCtrl;

  @override
  void initState() {
    super.initState();
    _bloomCtrl = AnimationController.unbounded(vsync: this);
  }

  @override
  void dispose() {
    _bloomCtrl.dispose();
    super.dispose();
  }

  Future<void> _trigger() async {
    unawaited(HapticFeedback.lightImpact());
    if (!MotionPreferences.reduceMotion(context)) {
      _bloomCtrl.value = 0.0;
      await AppSprings.animate(
        _bloomCtrl,
        from: 0.0,
        to: 1.0,
        spring: AppSprings.elastic,
      );
      if (mounted) {
        _bloomCtrl.value = 0.0;
      }
    }
    await widget.onPressed();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Semantics(
      button: true,
      label: widget.tooltip,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _ShareBloomPainter(
            progress: _bloomCtrl,
            petalCount: widget.petalCount,
            color: scheme.primary,
          ),
          child: IconButton(
            tooltip: widget.tooltip,
            icon: const Icon(Icons.share_outlined),
            onPressed: _trigger,
          ),
        ),
      ),
    );
  }
}

class _ShareBloomPainter extends CustomPainter {
  _ShareBloomPainter({
    required Animation<double> progress,
    required this.petalCount,
    required this.color,
  })  : _progress = progress,
        super(repaint: progress);

  final Animation<double> _progress;
  final int petalCount;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final t = _progress.value.clamp(0.0, 1.25);
    if (t <= 0.01) return;

    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = math.min(size.width, size.height) * 0.56;
    final fade = (1.0 - (t / 1.15)).clamp(0.0, 1.0);
    final paint = Paint()..color = color.withValues(alpha: 0.55 * fade);

    for (var i = 0; i < petalCount; i++) {
      final angle = (i * 2 * math.pi / petalCount) + (t * 0.45);
      final dist = maxRadius * t;
      final petalCenter = center + Offset(math.cos(angle), math.sin(angle)) * dist;
      final r = 4.2 * (1.0 - 0.5 * (t / 1.2).clamp(0.0, 1.0));
      canvas.drawCircle(petalCenter, r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ShareBloomPainter oldDelegate) {
    return oldDelegate.petalCount != petalCount || oldDelegate.color != color;
  }
}
