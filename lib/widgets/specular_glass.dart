import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/vela_theme.dart';

/// Frosted architectural glass container with a hairline 1px border and crisp
/// top specular highlight edge. Reserved deliberately for floating chrome,
/// capsules, and modal surfaces.
class SpecularGlass extends StatelessWidget {
  const SpecularGlass({
    super.key,
    required this.child,
    this.borderRadius = VelaRadius.card,
    this.padding,
    this.sigma = 20,
    this.opacity,
    this.borderColor,
    this.boxShadow,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final double sigma;
  final double? opacity;
  final Color? borderColor;
  final List<BoxShadow>? boxShadow;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final radius = BorderRadius.circular(borderRadius);
    final fillAlpha = opacity ?? (p.isDark ? 0.80 : 0.88);

    final glass = ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: p.surface1.withValues(alpha: fillAlpha),
            borderRadius: radius,
            border: Border.all(
              color: borderColor ?? p.borderHighlight,
              width: 1,
            ),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.28, 1.0],
              colors: [
                Colors.white.withValues(
                  alpha: p.isDark ? 0.08 : 0.72,
                ),
                p.surface1.withValues(alpha: fillAlpha),
                p.surface1.withValues(alpha: (fillAlpha + 0.08).clamp(0.0, 1.0)),
              ],
            ),
          ),
          child: child,
        ),
      ),
    );

    if (boxShadow == null || boxShadow!.isEmpty) return glass;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: boxShadow,
      ),
      child: glass,
    );
  }
}

/// Editorial ceramic surface card separated by elevation tone and a crisp 1px
/// hairline border (never heavy generic Material drop shadows).
class VelaSurfaceCard extends StatelessWidget {
  const VelaSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.borderRadius = VelaRadius.card,
    this.color,
    this.borderColor,
    this.elevated = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color? color;
  final Color? borderColor;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final bg = color ?? (elevated ? p.surface2 : p.surface1);

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: borderColor ?? p.borderSubtle,
          width: 1,
        ),
      ),
      child: child,
    );
  }
}
