import 'package:flutter/material.dart';

import '../theme/vela_theme.dart';

/// Grounded matte architectural modal & overlay container with crisp 1px
/// hairline framing and quiet physical contact shadow (zero AI glassmorphism glow).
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

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: p.surface1,
        borderRadius: radius,
        border: Border.all(
          color: borderColor ?? p.borderHighlight,
          width: 1,
        ),
        boxShadow: boxShadow ??
            [
              BoxShadow(
                color: Colors.black.withValues(alpha: p.isDark ? 0.52 : 0.10),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
      ),
      child: child,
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
