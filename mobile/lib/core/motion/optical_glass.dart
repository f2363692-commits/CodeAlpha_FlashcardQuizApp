import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'motion_physics.dart';

/// Reusable optical glass container combining background blur, subtle specular
/// rim gradient, and clean surface fallback when blur is disabled.
class OpticalGlassSurface extends StatelessWidget {
  const OpticalGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = 16,
    this.blurSigma = 12,
    this.opacity,
    this.borderColor,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final double borderRadius;
  final double blurSigma;
  final double? opacity;
  final Color? borderColor;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseTint = isDark ? scheme.surfaceContainerLow : scheme.surface;
    final fillAlpha = opacity ?? (isDark ? 0.72 : 0.80);
    final rimColor = borderColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.12)
            : Colors.white.withValues(alpha: 0.72));

    final surfaceDecoration = BoxDecoration(
      borderRadius: BorderRadius.circular(borderRadius),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          baseTint.withValues(alpha: (fillAlpha + 0.08).clamp(0.0, 1.0)),
          baseTint.withValues(alpha: fillAlpha),
        ],
      ),
      border: Border.all(color: rimColor),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.05),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ],
    );

    final content = Container(
      decoration: surfaceDecoration,
      padding: padding,
      child: child,
    );

    if (blurSigma <= 0.1 || MotionPreferences.reduceMotion(context)) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: content,
      );
    }

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: content,
        ),
      ),
    );
  }
}

/// GPU-accelerated GLSL 2D SDF metaball banner with automatic CPU `CustomPainter`
/// fallback on unsupported GPUs/tests and static equilibrium mode when
/// reduce-motion is enabled.
class MetaballShaderBanner extends StatefulWidget {
  const MetaballShaderBanner({
    super.key,
    required this.child,
    this.borderRadius = 20,
    this.padding = const EdgeInsets.all(16),
    this.height,
    this.enableShader = true,
    this.continuous = false,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final double? height;
  final bool enableShader;
  final bool continuous;

  @override
  State<MetaballShaderBanner> createState() => _MetaballShaderBannerState();
}

class _MetaballShaderBannerState extends State<MetaballShaderBanner>
    with SingleTickerProviderStateMixin {
  static ui.FragmentProgram? _cachedProgram;
  static bool _loadFailed = false;

  ui.FragmentProgram? _program;
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.continuous
          ? const Duration(seconds: 12)
          : const Duration(milliseconds: 1400),
    );
    _program = _cachedProgram;
    if (widget.enableShader && _program == null && !_loadFailed) {
      unawaited(_loadShader());
    }
  }

  Future<void> _loadShader() async {
    try {
      final loaded =
          await ui.FragmentProgram.fromAsset('shaders/metaball_glass.frag');
      _cachedProgram = loaded;
      if (mounted) {
        setState(() => _program = loaded);
      }
    } catch (_) {
      _loadFailed = true;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MotionPreferences.reduceMotion(context);
    if (reduced) {
      if (_controller.isAnimating) {
        _controller.stop();
      }
      _controller.value = 0.25;
    } else if (widget.continuous) {
      if (!_controller.isAnimating) {
        unawaited(_controller.repeat());
      }
    } else if (_controller.status == AnimationStatus.dismissed) {
      unawaited(_controller.animateTo(0.28, curve: Curves.easeOutCubic));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorA = scheme.primary.withValues(alpha: isDark ? 0.24 : 0.16);
    final colorB = scheme.secondary.withValues(alpha: isDark ? 0.22 : 0.14);
    final bgColor = isDark ? scheme.surfaceContainerLow : scheme.surface;
    final reduced = MotionPreferences.reduceMotion(context);

    final rimColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: 0.72);

    // Outer ClipRRect + DecoratedBox renders optical glass rim & sheen directly
    // over the single-pass shader/gradient backdrop without an extra
    // BackdropFilter offscreen saveLayer per animation frame (FND-007).
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: SizedBox(
          height: widget.height,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _MetaballBackdropPainter(
                    animation: _controller,
                    program: widget.enableShader ? _program : null,
                    colorA: colorA,
                    colorB: colorB,
                    bgColor: bgColor,
                    frozenPhase: reduced ? 0.25 : null,
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(widget.borderRadius),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      bgColor.withValues(alpha: isDark ? 0.36 : 0.44),
                      bgColor.withValues(alpha: isDark ? 0.24 : 0.32),
                    ],
                  ),
                  border: Border.all(color: rimColor),
                ),
                child: Padding(
                  padding: widget.padding,
                  child: widget.child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaballBackdropPainter extends CustomPainter {
  _MetaballBackdropPainter({
    required Animation<double> animation,
    required this.program,
    required this.colorA,
    required this.colorB,
    required this.bgColor,
    this.frozenPhase,
  })  : _animation = animation,
        super(repaint: animation);

  final Animation<double> _animation;
  final ui.FragmentProgram? program;
  final Color colorA;
  final Color colorB;
  final Color bgColor;
  final double? frozenPhase;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = (frozenPhase ?? _animation.value) * math.pi * 2.0;

    final shaderProgram = program;
    if (shaderProgram != null) {
      try {
        final shader = shaderProgram.fragmentShader();
        shader
          ..setFloat(0, size.width)
          ..setFloat(1, size.height)
          ..setFloat(2, t)
          ..setFloat(3, colorA.r)
          ..setFloat(4, colorA.g)
          ..setFloat(5, colorA.b)
          ..setFloat(6, colorA.a)
          ..setFloat(7, colorB.r)
          ..setFloat(8, colorB.g)
          ..setFloat(9, colorB.b)
          ..setFloat(10, colorB.a)
          ..setFloat(11, bgColor.r)
          ..setFloat(12, bgColor.g)
          ..setFloat(13, bgColor.b)
          ..setFloat(14, 1.0);
        canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
        return;
      } catch (_) {
        // Fall through cleanly to Canvas SDF approximation on fallback devices.
      }
    }

    canvas.drawRect(Offset.zero & size, Paint()..color = bgColor);
    final minDim = math.min(size.width, size.height);
    final c1 = Offset(
      size.width * 0.5 + math.sin(t) * minDim * 0.35,
      size.height * 0.5 + math.cos(t * 0.8) * minDim * 0.14,
    );
    final c2 = Offset(
      size.width * 0.5 + math.cos(t * 0.9 + 1.6) * minDim * 0.38,
      size.height * 0.5 + math.sin(t * 1.1 + 0.7) * minDim * 0.16,
    );

    final r1 = minDim * 0.56;
    canvas.drawCircle(
      c1,
      r1,
      Paint()
        ..shader = ui.Gradient.radial(
          c1,
          r1,
          [colorA, colorA.withValues(alpha: colorA.a * 0.35), colorA.withValues(alpha: 0)],
          const [0.0, 0.55, 1.0],
        ),
    );
    final r2 = minDim * 0.48;
    canvas.drawCircle(
      c2,
      r2,
      Paint()
        ..shader = ui.Gradient.radial(
          c2,
          r2,
          [colorB, colorB.withValues(alpha: colorB.a * 0.35), colorB.withValues(alpha: 0)],
          const [0.0, 0.55, 1.0],
        ),
    );
  }

  @override
  bool shouldRepaint(covariant _MetaballBackdropPainter oldDelegate) {
    return oldDelegate.program != program ||
        oldDelegate.colorA != colorA ||
        oldDelegate.colorB != colorB ||
        oldDelegate.bgColor != bgColor ||
        oldDelegate.frozenPhase != frozenPhase;
  }
}
