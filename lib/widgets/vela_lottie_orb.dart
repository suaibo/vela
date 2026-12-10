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
    return RepaintBoundary(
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
    );
  }
}

/// Vela's visual centerpiece: combines state-driven AE/Lottie orbital motion
/// with a real-time acoustic halo [CustomPainter] responding to live voice
/// amplitude (`0.0..1.0`).
class VelaLottieOrb extends StatelessWidget {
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

  String get _assetForState => switch (state) {
    OrbState.idle => VelaAnimations.orbIdle,
    OrbState.connecting => VelaAnimations.orbIdle,
    OrbState.reconnecting => VelaAnimations.orbIdle,
    OrbState.listening => VelaAnimations.orbListening,
    OrbState.thinking => VelaAnimations.orbListening,
    OrbState.speaking => VelaAnimations.orbSpeaking,
  };

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final clampedAmp = amplitude.clamp(0.0, 1.0);
    final ringColor = switch (state) {
      OrbState.idle => p.accent,
      OrbState.connecting => p.cyan,
      OrbState.listening => p.jade,
      OrbState.thinking => p.cyan,
      OrbState.speaking => p.accent,
      OrbState.reconnecting => p.vermilion,
    };

    return TactilePress(
      onTap: onTap,
      pressedScale: 0.96,
      semanticLabel: 'Vela Voice Orb',
      child: SizedBox(
        width: size,
        height: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: clampedAmp),
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOutCubic,
          builder: (context, animatedAmp, child) {
            return Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _AcousticHaloPainter(
                        primaryColor: ringColor,
                        secondaryColor: p.cyan,
                        borderSubtle: p.borderHighlight,
                        amplitude: animatedAmp,
                        isActive: state != OrbState.idle,
                        isDark: p.isDark,
                      ),
                    ),
                  ),
                ),
                child!,
              ],
            );
          },
          child: Padding(
            padding: EdgeInsets.all(size * 0.08),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: VelaSafeLottie(
                key: ValueKey<String>(_assetForState),
                assetPath: _assetForState,
                width: size * 0.84,
                height: size * 0.84,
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
    required this.primaryColor,
    required this.secondaryColor,
    required this.borderSubtle,
    required this.amplitude,
    required this.isActive,
    required this.isDark,
  });

  final Color primaryColor;
  final Color secondaryColor;
  final Color borderSubtle;
  final double amplitude;
  final bool isActive;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.shortestSide / 2;

    // 1. Subtle restrained radial atmospheric glow (never garish neon blur).
    final glowAlpha = isActive
        ? (isDark ? 0.16 : 0.12) + amplitude * 0.14
        : (isDark ? 0.09 : 0.06);
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          primaryColor.withValues(alpha: glowAlpha.clamp(0.0, 0.34)),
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

    // 3. Secondary inner resonant ring driven by real-time amplitude.
    final innerRadius = maxRadius * (0.76 + amplitude * 0.09);
    final innerRingPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..color = secondaryColor.withValues(
        alpha: (isActive ? 0.18 + amplitude * 0.38 : 0.08).clamp(0.0, 0.65),
      );
    canvas.drawCircle(center, innerRadius, innerRingPaint);

    // 4. Four minimal cardinal precision ticks on the calibration orbit.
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
    return oldDelegate.amplitude != amplitude ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.secondaryColor != secondaryColor ||
        oldDelegate.isActive != isActive ||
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
