import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import '../models/vela_models.dart';
import '../theme/vela_theme.dart';
import 'tactile_button.dart';

/// Metadata entry describing one of Vela's 7 bespoke AE/Lottie motion assets.
@immutable
class VelaAnimationCatalogItem {
  const VelaAnimationCatalogItem({
    required this.id,
    required this.assetPath,
    required this.title,
    required this.subtitleZh,
    required this.dimensions,
    required this.fps,
    required this.durationLabel,
  });

  final String id;
  final String assetPath;
  final String title;
  final String subtitleZh;
  final String dimensions;
  final int fps;
  final String durationLabel;
}

/// Canonical paths and catalog for all 7 bundled After Effects Lottie assets.
abstract final class VelaAnimations {
  static const String orbIdle = 'assets/animations/vela_orb_idle.json';
  static const String orbListening =
      'assets/animations/vela_orb_listening.json';
  static const String orbSpeaking = 'assets/animations/vela_orb_speaking.json';
  static const String memoryPulse = 'assets/animations/vela_memory_pulse.json';
  static const String streakSpark = 'assets/animations/vela_streak_spark.json';
  static const String waveRibbon = 'assets/animations/vela_wave_ribbon.json';
  static const String emptyOrbit = 'assets/animations/vela_empty_orbit.json';

  static bool _orbPrecached = false;

  /// Pre-decodes the three core Orb AE/Lottie assets into Lottie's in-memory
  /// cache so state transitions (idle -> listening -> speaking) stay jank-free.
  static void precacheOrbAssets() {
    if (_orbPrecached) return;
    _orbPrecached = true;
    for (final path in const <String>[orbIdle, orbListening, orbSpeaking]) {
      AssetLottie(path).load().then<void>((_) {}, onError: (Object _, StackTrace _) {});
    }
  }

  static const List<VelaAnimationCatalogItem> catalog =
      <VelaAnimationCatalogItem>[
        VelaAnimationCatalogItem(
          id: 'orb_idle',
          assetPath: orbIdle,
          title: 'Orb · Idle',
          subtitleZh: '待机呼吸',
          dimensions: '400×400',
          fps: 60,
          durationLabel: '4.0s',
        ),
        VelaAnimationCatalogItem(
          id: 'orb_listening',
          assetPath: orbListening,
          title: 'Orb · Listening',
          subtitleZh: '倾听声波',
          dimensions: '400×400',
          fps: 60,
          durationLabel: '2.0s',
        ),
        VelaAnimationCatalogItem(
          id: 'orb_speaking',
          assetPath: orbSpeaking,
          title: 'Orb · Speaking',
          subtitleZh: '说话共振',
          dimensions: '400×400',
          fps: 60,
          durationLabel: '2.0s',
        ),
        VelaAnimationCatalogItem(
          id: 'memory_pulse',
          assetPath: memoryPulse,
          title: 'Memory Pulse',
          subtitleZh: '记忆脉冲',
          dimensions: '280×280',
          fps: 60,
          durationLabel: '2.5s',
        ),
        VelaAnimationCatalogItem(
          id: 'streak_spark',
          assetPath: streakSpark,
          title: 'Streak Spark',
          subtitleZh: '打卡星芒',
          dimensions: '240×240',
          fps: 60,
          durationLabel: '2.0s',
        ),
        VelaAnimationCatalogItem(
          id: 'wave_ribbon',
          assetPath: waveRibbon,
          title: 'Wave Ribbon',
          subtitleZh: '声波丝带',
          dimensions: '320×80',
          fps: 60,
          durationLabel: '1.5s',
        ),
        VelaAnimationCatalogItem(
          id: 'empty_orbit',
          assetPath: emptyOrbit,
          title: 'Empty Orbit',
          subtitleZh: '空态星轨',
          dimensions: '280×280',
          fps: 60,
          durationLabel: '4.0s',
        ),
      ];
}

/// Fault-tolerant Lottie renderer isolated in a [RepaintBoundary] with an
/// architectural geometric fallback if an asset cannot be loaded.
class VelaSafeLottie extends StatelessWidget {
  const VelaSafeLottie({
    super.key,
    required this.assetPath,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.repeat = true,
    this.animate = true,
    this.controller,
    this.onLoaded,
  });

  final String assetPath;
  final double? width;
  final double? height;
  final BoxFit fit;
  final bool repeat;
  final bool animate;
  final Animation<double>? controller;
  final void Function(LottieComposition)? onLoaded;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final effectiveAnimate = animate && !reduceMotion;
    final effectiveRepeat = repeat && !reduceMotion;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: Lottie.asset(
          assetPath,
          width: width,
          height: height,
          fit: fit,
          repeat: effectiveRepeat,
          animate: effectiveAnimate,
          controller: controller,
          onLoaded: onLoaded,
          frameBuilder: (context, child, composition) {
            if (composition == null) {
              return SizedBox(
                width: width,
                height: height,
                child: Center(
                  child: Container(
                    width: (width ?? 48) * 0.48,
                    height: (height ?? 48) * 0.48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: p.accent.withValues(alpha: 0.25),
                        width: 1.2,
                      ),
                    ),
                  ),
                ),
              );
            }
            return child;
          },
          errorBuilder: (context, error, stackTrace) {
            return SizedBox(
              width: width,
              height: height,
              child: Center(
                child: CustomPaint(
                  size: Size.square(math.min(width ?? 64, height ?? 64) * 0.7),
                  painter: _FallbackOrbitPainter(
                    accent: p.accent,
                    cyan: p.cyan,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Vela's visual centerpiece: combines state-driven AE/Lottie orbital motion
/// with a state-aware acoustic halo [CustomPainter] responding to live voice
/// amplitude (`0.0..1.0`) and 6 distinct [OrbState] motion signatures.
class VelaLottieOrb extends StatefulWidget {
  const VelaLottieOrb({
    super.key,
    required this.state,
    required this.amplitude,
    this.size = 248,
    this.onTap,
  });

  final OrbState state;
  final double amplitude;
  final double size;
  final VoidCallback? onTap;

  @override
  State<VelaLottieOrb> createState() => _VelaLottieOrbState();
}

class _VelaLottieOrbState extends State<VelaLottieOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _orbitController;

  String get _assetForState => switch (widget.state) {
    OrbState.idle => VelaAnimations.orbIdle,
    OrbState.connecting => VelaAnimations.orbIdle,
    OrbState.reconnecting => VelaAnimations.orbIdle,
    OrbState.listening => VelaAnimations.orbListening,
    OrbState.thinking => VelaAnimations.orbListening,
    OrbState.speaking => VelaAnimations.orbSpeaking,
  };

  bool get _needsOrbitalSweep => switch (widget.state) {
    OrbState.connecting ||
    OrbState.reconnecting ||
    OrbState.thinking ||
    OrbState.listening => true,
    OrbState.idle || OrbState.speaking => false,
  };

  @override
  void initState() {
    super.initState();
    _orbitController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncOrbitTicker();
  }

  @override
  void didUpdateWidget(covariant VelaLottieOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      _syncOrbitTicker();
    }
  }

  void _syncOrbitTicker() {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_needsOrbitalSweep && !reduceMotion) {
      if (!_orbitController.isAnimating) {
        _orbitController.repeat();
      }
    } else if (_orbitController.isAnimating) {
      _orbitController.stop();
    }
  }

  @override
  void dispose() {
    _orbitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final clampedAmp = widget.amplitude.clamp(0.0, 1.0);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final ringColor = switch (widget.state) {
      OrbState.idle => p.accent,
      OrbState.connecting => p.cyan,
      OrbState.listening => p.jade,
      OrbState.thinking => p.cyan,
      OrbState.speaking => p.accent,
      OrbState.reconnecting => p.vermilion,
    };

    final stateSemantic = switch (widget.state) {
      OrbState.idle => '语音球待机，点击开始对话',
      OrbState.connecting => '正在建立语音连接',
      OrbState.listening => '正在倾听，点击切换静音',
      OrbState.thinking => '正在思考回复',
      OrbState.speaking => '搭子正在说话，点击可打断或静音',
      OrbState.reconnecting => '连接波动，正在重连',
    };

    return TactilePress(
      onTap: widget.onTap,
      pressedScale: 0.96,
      semanticLabel: stateSemantic,
      excludeChildSemantics: true,
      borderRadius: BorderRadius.circular(VelaRadius.pill),
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: clampedAmp),
          duration: VelaMotion.resolve(context, VelaMotion.fast),
          curve: Curves.easeOutCubic,
          builder: (context, animatedAmp, child) {
            return AnimatedBuilder(
              animation: _orbitController,
              builder: (context, innerChild) {
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: _AcousticHaloPainter(
                            orbState: widget.state,
                            primaryColor: ringColor,
                            secondaryColor: p.cyan,
                            borderSubtle: p.borderHighlight,
                            amplitude: animatedAmp,
                            phase: reduceMotion ? 0.0 : _orbitController.value,
                            isDark: p.isDark,
                          ),
                        ),
                      ),
                    ),
                    innerChild!,
                  ],
                );
              },
              child: child,
            );
          },
          child: Padding(
            padding: EdgeInsets.all(widget.size * 0.08),
            child: AnimatedSwitcher(
              duration: VelaMotion.resolve(context, VelaMotion.gentle),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: VelaSafeLottie(
                key: ValueKey<String>(_assetForState),
                assetPath: _assetForState,
                width: widget.size * 0.84,
                height: widget.size * 0.84,
                fit: BoxFit.contain,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AcousticHaloPainter extends CustomPainter {
  const _AcousticHaloPainter({
    required this.orbState,
    required this.primaryColor,
    required this.secondaryColor,
    required this.borderSubtle,
    required this.amplitude,
    required this.phase,
    required this.isDark,
  });

  final OrbState orbState;
  final Color primaryColor;
  final Color secondaryColor;
  final Color borderSubtle;
  final double amplitude;
  final double phase;
  final bool isDark;

  bool get isActive => orbState != OrbState.idle;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.shortestSide / 2;

    // 1. Subtle restrained radial atmospheric glow (never garish neon blur).
    final pulse = 0.5 + 0.5 * math.sin(phase * math.pi * 2);
    final glowBoost = orbState == OrbState.thinking ? pulse * 0.08 : 0.0;
    final glowAlpha = isActive
        ? (isDark ? 0.16 : 0.12) + amplitude * 0.14 + glowBoost
        : (isDark ? 0.09 : 0.06);
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          primaryColor.withValues(alpha: glowAlpha.clamp(0.0, 0.36)),
          secondaryColor.withValues(alpha: (glowAlpha * 0.45).clamp(0.0, 0.18)),
          Colors.transparent,
        ],
        stops: const [0.15, 0.58, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: maxRadius));
    canvas.drawCircle(center, maxRadius, glowPaint);

    // 2. Precision outer calibration hairline ring.
    final baseOuterRadius = maxRadius * (0.87 + amplitude * 0.06);
    final outerRingPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = primaryColor.withValues(
        alpha: (isActive ? 0.28 + amplitude * 0.26 : 0.14).clamp(0.0, 0.6),
      );
    canvas.drawCircle(center, baseOuterRadius, outerRingPaint);

    // 3. State-distinct orbital cue layer.
    if (orbState == OrbState.connecting || orbState == OrbState.reconnecting) {
      // Rotating radar sweep arc signaling active handshake or reconnect.
      final sweepRect = Rect.fromCircle(center: center, radius: baseOuterRadius);
      final startAngle = phase * math.pi * 2 - math.pi / 2;
      final sweepPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..color = primaryColor.withValues(alpha: isDark ? 0.9 : 0.85);
      canvas.drawArc(sweepRect, startAngle, math.pi * 0.58, false, sweepPaint);
    } else if (orbState == OrbState.listening) {
      // Outward expanding acoustic ripple confirming live microphone capture.
      final rippleRadius = maxRadius * (0.74 + phase * 0.23);
      final rippleAlpha = ((1.0 - phase) * (0.34 + amplitude * 0.22)).clamp(0.0, 0.52);
      final ripplePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = primaryColor.withValues(alpha: rippleAlpha);
      canvas.drawCircle(center, rippleRadius, ripplePaint);
    } else if (orbState == OrbState.thinking) {
      // Counter-breathing focus arc signaling model/tool reasoning.
      final focusRadius = maxRadius * (0.78 + pulse * 0.05);
      final focusRect = Rect.fromCircle(center: center, radius: focusRadius);
      final angle = phase * math.pi * 2;
      final arcPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9
        ..strokeCap = StrokeCap.round
        ..color = secondaryColor.withValues(alpha: 0.72);
      canvas.drawArc(focusRect, angle, math.pi * 0.35, false, arcPaint);
      canvas.drawArc(focusRect, angle + math.pi, math.pi * 0.35, false, arcPaint);
    }

    // 4. Secondary inner resonant ring driven by real-time amplitude.
    final innerRadius = maxRadius * (0.76 + amplitude * 0.09);
    final innerRingPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..color = secondaryColor.withValues(
        alpha: (isActive ? 0.18 + amplitude * 0.38 : 0.08).clamp(0.0, 0.65),
      );
    canvas.drawCircle(center, innerRadius, innerRingPaint);

    // 5. Four minimal cardinal precision ticks on the calibration orbit.
    final tickPaint = Paint()
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round
      ..color = borderSubtle.withValues(alpha: isDark ? 0.28 : 0.32);
    for (var i = 0; i < 4; i++) {
      final angle = i * (math.pi / 2);
      final p1 = Offset(
        center.dx + math.cos(angle) * (baseOuterRadius - 4),
        center.dy + math.sin(angle) * (baseOuterRadius - 4),
      );
      final p2 = Offset(
        center.dx + math.cos(angle) * (baseOuterRadius + 4),
        center.dy + math.sin(angle) * (baseOuterRadius + 4),
      );
      canvas.drawLine(p1, p2, tickPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _AcousticHaloPainter oldDelegate) {
    return oldDelegate.orbState != orbState ||
        oldDelegate.amplitude != amplitude ||
        oldDelegate.phase != phase ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.secondaryColor != secondaryColor ||
        oldDelegate.isDark != isDark;
  }
}

class _FallbackOrbitPainter extends CustomPainter {
  const _FallbackOrbitPainter({required this.accent, required this.cyan});

  final Color accent;
  final Color cyan;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.shortestSide / 2;
    canvas.drawCircle(
      center,
      r * 0.85,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = accent.withValues(alpha: 0.45),
    );
    canvas.drawCircle(
      center,
      r * 0.55,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = cyan.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(covariant _FallbackOrbitPainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.cyan != cyan;
}
