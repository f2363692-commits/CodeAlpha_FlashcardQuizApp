import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion_physics.dart';

/// 60 FPS GPU-friendly multi-bar acoustic waveform visualizer for audio notes.
///
/// Uses a `CustomPainter` with `repaint:` so the surrounding audio player tree
/// does not rebuild on animation frames, and renders calm static bars when
/// reduced-motion is enabled or playback is paused.
class VoiceNoteVisualizer extends StatefulWidget {
  const VoiceNoteVisualizer({
    super.key,
    required this.isPlaying,
    this.barCount = 24,
    this.height = 24,
    this.activeColor,
    this.inactiveColor,
  });

  final bool isPlaying;
  final int barCount;
  final double height;
  final Color? activeColor;
  final Color? inactiveColor;

  @override
  State<VoiceNoteVisualizer> createState() => _VoiceNoteVisualizerState();
}

class _VoiceNoteVisualizerState extends State<VoiceNoteVisualizer>
    with TickerProviderStateMixin {
  late final AnimationController _waveCtrl;
  late final AnimationController _ampCtrl;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _ampCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      value: widget.isPlaying ? 1.0 : 0.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPlaybackState();
  }

  @override
  void didUpdateWidget(covariant VoiceNoteVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) {
      _syncPlaybackState();
    }
  }

  void _syncPlaybackState() {
    final reduced = MotionPreferences.reduceMotion(context);
    if (widget.isPlaying && !reduced) {
      unawaited(_ampCtrl.forward());
      if (!_waveCtrl.isAnimating) {
        unawaited(_waveCtrl.repeat());
      }
    } else {
      unawaited(_ampCtrl.reverse());
      if (_waveCtrl.isAnimating) {
        _waveCtrl.stop();
      }
    }
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    _ampCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = widget.activeColor ?? scheme.primary;
    final inactive =
        widget.inactiveColor ?? scheme.outline.withValues(alpha: 0.45);

    return RepaintBoundary(
      child: SizedBox(
        width: double.infinity,
        height: widget.height,
        child: CustomPaint(
          painter: _VoiceWavePainter(
            wave: _waveCtrl,
            amplitude: _ampCtrl,
            barCount: widget.barCount,
            activeColor: active,
            inactiveColor: inactive,
            isPlayingStatic:
                widget.isPlaying && MotionPreferences.reduceMotion(context),
          ),
        ),
      ),
    );
  }
}

class _VoiceWavePainter extends CustomPainter {
  _VoiceWavePainter({
    required Animation<double> wave,
    required Animation<double> amplitude,
    required this.barCount,
    required this.activeColor,
    required this.inactiveColor,
    required this.isPlayingStatic,
  })  : _wave = wave,
        _amplitude = amplitude,
        _merged = Listenable.merge([wave, amplitude]),
        super(repaint: Listenable.merge([wave, amplitude]));

  final Animation<double> _wave;
  final Animation<double> _amplitude;
  // Kept referenced to tie repaint listener lifecycle cleanly.
  // ignore: unused_field
  final Listenable _merged;
  final int barCount;
  final Color activeColor;
  final Color inactiveColor;
  final bool isPlayingStatic;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || barCount <= 0) return;

    final amp = isPlayingStatic ? 0.65 : _amplitude.value;
    final phase = _wave.value * math.pi * 2.0;
    final step = size.width / barCount;
    final barWidth = math.max(2.0, step * 0.55);
    final midY = size.height / 2;

    final color = Color.lerp(inactiveColor, activeColor, amp) ?? activeColor;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    for (var i = 0; i < barCount; i++) {
      final norm = i / math.max(1, barCount - 1);
      final envelope = 0.45 + 0.55 * math.sin(norm * math.pi);
      final dynamicWave = 0.5 + 0.5 * math.sin(phase + i * 0.65);
      final restHeight = 0.25 + 0.20 * math.sin(i * 1.1).abs();
      final ratio =
          (restHeight * (1.0 - amp)) + (envelope * dynamicWave * amp);
      final h = (size.height * ratio).clamp(4.0, size.height);

      final left = i * step + (step - barWidth) / 2;
      final rrect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, midY - h / 2, barWidth, h),
        Radius.circular(barWidth / 2),
      );
      canvas.drawRRect(rrect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _VoiceWavePainter oldDelegate) {
    return oldDelegate.barCount != barCount ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.inactiveColor != inactiveColor ||
        oldDelegate.isPlayingStatic != isPlayingStatic;
  }
}
