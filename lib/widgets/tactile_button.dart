import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/vela_models.dart';
import '../theme/vela_theme.dart';

/// Physical spring press wrapper (`scale 0.96`, 120ms) providing crisp tactile
/// response across mobile touch, desktop hover, and keyboard focus navigation.
class TactilePress extends StatefulWidget {
  const TactilePress({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.96,
    this.haptic = true,
    this.semanticLabel,
    this.selected,
    this.toggled,
    this.excludeChildSemantics = false,
    this.borderRadius,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final bool haptic;
  final String? semanticLabel;
  final bool? selected;
  final bool? toggled;
  final bool excludeChildSemantics;
  final BorderRadius? borderRadius;

  @override
  State<TactilePress> createState() => _TactilePressState();
}

class _TactilePressState extends State<TactilePress> {
  bool _pressed = false;
  bool _hovered = false;
  bool _focused = false;

  bool get _enabled => widget.onTap != null || widget.onLongPress != null;

  void _setPressed(bool value) {
    if (!_enabled || _pressed == value) return;
    setState(() => _pressed = value);
  }

  void _triggerTap() {
    if (widget.onTap == null) return;
    if (widget.haptic) {
      HapticFeedback.selectionClick();
    }
    widget.onTap!();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = VelaMotion.resolve(context, VelaMotion.fast);
    final radius = widget.borderRadius ?? BorderRadius.circular(VelaRadius.module);

    final decorated = AnimatedContainer(
      duration: duration,
      curve: Curves.easeOutCubic,
      foregroundDecoration: (_focused && _enabled)
          ? BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                color: p.cyan.withValues(alpha: 0.9),
                width: 2,
              ),
            )
          : (_hovered && _enabled)
              ? BoxDecoration(
                  borderRadius: radius,
                  color: (p.isDark ? Colors.white : p.inkPrimary)
                      .withValues(alpha: p.isDark ? 0.045 : 0.035),
                )
              : null,
      child: widget.child,
    );

    final core = FocusableActionDetector(
      enabled: _enabled,
      mouseCursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onShowHoverHighlight: (hovered) {
        if (_hovered != hovered) setState(() => _hovered = hovered);
      },
      onShowFocusHighlight: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
      },
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _triggerTap();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _enabled ? (_) => _setPressed(true) : null,
        onTapUp: _enabled ? (_) => _setPressed(false) : null,
        onTapCancel: _enabled ? () => _setPressed(false) : null,
        onTap: widget.onTap == null ? null : _triggerTap,
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          scale: (_pressed && !reduceMotion) ? widget.pressedScale : 1.0,
          duration: duration,
          curve: Curves.easeOutCubic,
          child: decorated,
        ),
      ),
    );

    return Semantics(
      button: true,
      enabled: _enabled,
      selected: widget.selected,
      toggled: widget.toggled,
      label: widget.semanticLabel,
      excludeSemantics: widget.excludeChildSemantics,
      child: core,
    );
  }
}

enum VelaButtonVariant { primary, secondary, ghost, danger }

/// Architectural pill button with guaranteed high-contrast foreground, single-line
/// text discipline, and physical press spring feedback.
class VelaButton extends StatelessWidget {
  const VelaButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.variant = VelaButtonVariant.primary,
    this.compact = false,
    this.loading = false,
    this.expand = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final VelaButtonVariant variant;
  final bool compact;
  final bool loading;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final enabled = onPressed != null && !loading;

    late final Color bg;
    late final Color fg;
    late final Color border;

    switch (variant) {
      case VelaButtonVariant.primary:
        bg = enabled
            ? p.ctaBackground
            : p.ctaBackground.withValues(alpha: 0.42);
        fg = p.ctaForeground;
        border = Colors.transparent;
      case VelaButtonVariant.secondary:
        bg = p.surface1;
        fg = enabled ? p.inkPrimary : p.inkMuted;
        border = p.borderHighlight;
      case VelaButtonVariant.ghost:
        bg = Colors.transparent;
        fg = enabled ? p.inkSecondary : p.inkMuted;
        border = p.borderSubtle;
      case VelaButtonVariant.danger:
        bg = enabled ? p.dangerFill : p.dangerFill.withValues(alpha: 0.45);
        fg = const Color(0xFFFFFFFF);
        border = Colors.transparent;
    }

    final horizontalPad = compact ? 14.0 : 20.0;
    final verticalPad = compact ? 9.0 : 13.0;

    final content = Container(
      padding: EdgeInsets.symmetric(
        horizontal: horizontalPad,
        vertical: verticalPad,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(VelaRadius.pill),
        border: Border.all(color: border, width: 1),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (loading) ...[
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(fg),
              ),
            ),
            const SizedBox(width: 8),
          ] else if (icon != null) ...[
            Icon(icon, size: compact ? 15 : 17, color: fg),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: VelaFonts.sans,
                fontFamilyFallback: VelaFonts.cjkFallback,
                fontSize: compact ? 13 : 14,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.1,
                height: 1.15,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );

    return TactilePress(
      onTap: enabled ? onPressed : null,
      semanticLabel: label,
      excludeChildSemantics: true,
      borderRadius: BorderRadius.circular(VelaRadius.pill),
      child: content,
    );
  }
}

/// Tactile circular icon button with hairline framing and optional numeric badge.
class VelaIconButton extends StatelessWidget {
  const VelaIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.active = false,
    this.activeColor,
    this.badgeCount,
    this.size = 42,
    this.borderless = false,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool active;
  final Color? activeColor;
  final int? badgeCount;
  final double size;
  final bool borderless;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final tint = activeColor ?? p.accent;
    final bg = active
        ? tint.withValues(alpha: 0.16)
        : (borderless ? Colors.transparent : p.surface1);
    final border = active
        ? tint.withValues(alpha: 0.5)
        : (borderless ? Colors.transparent : p.borderSubtle);
    final fg = active
        ? tint
        : (borderless ? p.inkSecondary : p.inkPrimary);

    final targetSize = size < 44 ? 44.0 : size;
    final hasBadge = badgeCount != null && badgeCount! > 0;
    final semanticName = tooltip == null
        ? null
        : (hasBadge ? '$tooltip（$badgeCount 条）' : tooltip);
    final button = TactilePress(
      onTap: onPressed,
      semanticLabel: semanticName,
      toggled: active,
      excludeChildSemantics: semanticName != null,
      borderRadius: BorderRadius.circular(VelaRadius.pill),
      child: SizedBox(
        width: targetSize,
        height: targetSize,
        child: Center(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: bg,
                  shape: BoxShape.circle,
                  border: Border.all(color: border, width: 1),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: size * 0.45, color: fg),
              ),
              if (hasBadge)
                Positioned(
                  right: -2,
                  top: -2,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    decoration: BoxDecoration(
                      color: p.dangerFill,
                      borderRadius: BorderRadius.circular(VelaRadius.pill),
                      border: Border.all(color: p.canvas, width: 1.5),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      badgeCount! > 99 ? '99+' : '$badgeCount',
                      style: VelaTheme.mono(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (tooltip != null) {
      return Tooltip(
        message: tooltip!,
        excludeFromSemantics: true,
        child: button,
      );
    }
    return button;
  }
}

/// Maps [MemoryCategory] semantic keys cleanly to Phosphor linear icons
/// (strictly zero emojis).
IconData phosphorIconForMemoryCategory(MemoryCategory category) {
  return switch (category) {
    MemoryCategory.lifeAndStudy => PhosphorIconsRegular.bookOpenText,
    MemoryCategory.preferences => PhosphorIconsRegular.slidersHorizontal,
    MemoryCategory.peopleAndStories => PhosphorIconsRegular.usersThree,
    MemoryCategory.goalsAndHabits => PhosphorIconsRegular.target,
    MemoryCategory.englishStyle => PhosphorIconsRegular.chatCircleDots,
  };
}
