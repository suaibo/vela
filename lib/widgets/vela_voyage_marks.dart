import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/vela_theme.dart';

/// Architectural nautical compass + miniature sail medallion for MemoryScreen
/// ("航行日志"). Replaces the old glowing dark-navy Lottie box with calm,
/// physical porcelain/obsidian craft.
class VelaCompassSailBadge extends StatelessWidget {
  const VelaCompassSailBadge({
    super.key,
    required this.size,
  });

  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: p.surface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.borderHighlight, width: 1),
      ),
      child: CustomPaint(
        painter: _CompassSailPainter(
          ink: p.inkPrimary,
          muted: p.inkMuted,
          seaGlass: p.markerInk,
          vermilion: p.vermilion,
        ),
      ),
    );
  }
}

class _CompassSailPainter extends CustomPainter {
  const _CompassSailPainter({
    required this.ink,
    required this.muted,
    required this.seaGlass,
    required this.vermilion,
  });

  final Color ink;
  final Color muted;
  final Color seaGlass;
  final Color vermilion;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = size.shortestSide * 0.37;

    // Outer calibrated compass ring
    canvas.drawCircle(
      Offset(cx, cy),
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = muted.withValues(alpha: 0.35),
    );

    // 12 precision hairline compass ticks
    final tickPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = muted.withValues(alpha: 0.45);
    for (var i = 0; i < 12; i++) {
      final angle = i * (math.pi / 6);
      final isCardinal = i % 3 == 0;
      final inner = r - (isCardinal ? 5.0 : 2.8);
      canvas.drawLine(
        Offset(cx + math.cos(angle) * inner, cy + math.sin(angle) * inner),
        Offset(cx + math.cos(angle) * r, cy + math.sin(angle) * r),
        tickPaint,
      );
    }

    // North vermilion compass index dot
    canvas.drawCircle(
      Offset(cx, cy - r),
      2.6,
      Paint()..color = vermilion,
    );

    // Miniature sculpted mainsail
    final mainSail = Path()
      ..moveTo(cx, cy - r * 0.56)
      ..quadraticBezierTo(cx - r * 0.46, cy - r * 0.04, cx - r * 0.44, cy + r * 0.30)
      ..lineTo(cx - r * 0.04, cy + r * 0.30)
      ..close();
    canvas.drawPath(mainSail, Paint()..color = ink);

    // Sea-glass jib sail
    final jibSail = Path()
      ..moveTo(cx + r * 0.06, cy - r * 0.36)
      ..quadraticBezierTo(cx + r * 0.44, cy + r * 0.02, cx + r * 0.46, cy + r * 0.30)
      ..lineTo(cx + r * 0.06, cy + r * 0.30)
      ..close();
    canvas.drawPath(jibSail, Paint()..color = seaGlass.withValues(alpha: 0.85));

    // Whisper-thin water horizon meniscus beneath hull
    final waterY = cy + r * 0.42;
    canvas.drawLine(
      Offset(cx - r * 0.54, waterY),
      Offset(cx + r * 0.54, waterY),
      Paint()
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..color = seaGlass.withValues(alpha: 0.55),
    );
    canvas.drawLine(
      Offset(cx - r * 0.30, waterY + 4.5),
      Offset(cx + r * 0.30, waterY + 4.5),
      Paint()
        ..strokeWidth = 1.0
        ..strokeCap = StrokeCap.round
        ..color = muted.withValues(alpha: 0.35),
    );
  }

  @override
  bool shouldRepaint(covariant _CompassSailPainter oldDelegate) =>
      oldDelegate.ink != ink ||
      oldDelegate.muted != muted ||
      oldDelegate.seaGlass != seaGlass ||
      oldDelegate.vermilion != vermilion;
}

/// Precision circular tide-gauge badge for VocabScreen's daily floor cadence.
class VelaTideGaugeBadge extends StatelessWidget {
  const VelaTideGaugeBadge({
    super.key,
    required this.progress,
    required this.floorMet,
    required this.size,
  });

  final double progress;
  final bool floorMet;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final pct = (progress.clamp(0.0, 1.0) * 100).round();

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: floorMet ? p.markerBg : p.surface2,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: floorMet ? p.markerBorder : p.borderSubtle,
          width: 1,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _TideArcPainter(
              progress: progress.clamp(0.0, 1.0),
              trackColor: p.borderHighlight.withValues(alpha: 0.55),
              fillColor: floorMet ? p.markerInk : p.inkPrimary,
              dotColor: floorMet ? p.markerInk : p.vermilion,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                floorMet ? 'MET' : '$pct%',
                style: VelaTheme.mono(
                  color: floorMet ? p.markerInk : p.inkPrimary,
                  fontSize: size >= 80 ? 13 : 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (floorMet)
                Text(
                  '已达标',
                  style: TextStyle(
                    fontFamily: VelaFonts.sans,
                    fontFamilyFallback: VelaFonts.cjkFallback,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: p.markerInk,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TideArcPainter extends CustomPainter {
  const _TideArcPainter({
    required this.progress,
    required this.trackColor,
    required this.fillColor,
    required this.dotColor,
  });

  final double progress;
  final Color trackColor;
  final Color fillColor;
  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide * 0.36;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = trackColor,
    );

    if (progress > 0.01) {
      final sweep = progress * math.pi * 2;
      canvas.drawArc(
        rect,
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..color = fillColor,
      );

      final endAngle = -math.pi / 2 + sweep;
      canvas.drawCircle(
        Offset(
          center.dx + math.cos(endAngle) * radius,
          center.dy + math.sin(endAngle) * radius,
        ),
        2.6,
        Paint()..color = dotColor,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TideArcPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.dotColor != dotColor;
}

/// Calm minimalist line-art harbor sail mark for empty states (zero neon glow).
class VelaHarborEmptyMark extends StatelessWidget {
  const VelaHarborEmptyMark({
    super.key,
    this.size = 76,
  });

  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return SizedBox(
      width: size,
      height: size * 0.78,
      child: CustomPaint(
        painter: _HarborEmptyPainter(
          ink: p.inkPrimary,
          muted: p.inkMuted,
          seaGlass: p.markerInk,
          vermilion: p.vermilion,
        ),
      ),
    );
  }
}

class _HarborEmptyPainter extends CustomPainter {
  const _HarborEmptyPainter({
    required this.ink,
    required this.muted,
    required this.seaGlass,
    required this.vermilion,
  });

  final Color ink;
  final Color muted;
  final Color seaGlass;
  final Color vermilion;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final baseY = size.height * 0.68;

    // Minimalist sail outline
    final sail = Path()
      ..moveTo(cx, size.height * 0.12)
      ..quadraticBezierTo(cx - size.width * 0.24, size.height * 0.40, cx - size.width * 0.22, baseY - 6)
      ..lineTo(cx - 2, baseY - 6)
      ..close();
    canvas.drawPath(
      sail,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeJoin = StrokeJoin.round
        ..color = ink.withValues(alpha: 0.72),
    );

    // Sea-glass jib silhouette
    final jib = Path()
      ..moveTo(cx + 3, size.height * 0.24)
      ..quadraticBezierTo(cx + size.width * 0.22, size.height * 0.44, cx + size.width * 0.22, baseY - 6)
      ..lineTo(cx + 3, baseY - 6)
      ..close();
    canvas.drawPath(
      jib,
      Paint()..color = seaGlass.withValues(alpha: 0.28),
    );

    // Subtle vermilion buoy dot
    canvas.drawCircle(
      Offset(cx + size.width * 0.25, size.height * 0.24),
      2.5,
      Paint()..color = vermilion.withValues(alpha: 0.85),
    );

    // Two gentle water horizon lines
    canvas.drawLine(
      Offset(cx - size.width * 0.36, baseY),
      Offset(cx + size.width * 0.36, baseY),
      Paint()
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..color = seaGlass.withValues(alpha: 0.55),
    );
    canvas.drawLine(
      Offset(cx - size.width * 0.20, baseY + 7),
      Offset(cx + size.width * 0.20, baseY + 7),
      Paint()
        ..strokeWidth = 1.0
        ..strokeCap = StrokeCap.round
        ..color = muted.withValues(alpha: 0.35),
    );
  }

  @override
  bool shouldRepaint(covariant _HarborEmptyPainter oldDelegate) =>
      oldDelegate.ink != ink ||
      oldDelegate.muted != muted ||
      oldDelegate.seaGlass != seaGlass ||
      oldDelegate.vermilion != vermilion;
}
