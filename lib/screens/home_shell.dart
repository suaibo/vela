import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import '../widgets/memory_pulse_toast.dart';
import '../widgets/specular_glass.dart';
import '../widgets/tactile_button.dart';
import 'memory_screen.dart';
import 'settings_screen.dart';
import 'talk_screen.dart';
import 'vocab_screen.dart';

class _NavDestination {
  const _NavDestination({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
}

/// Adaptive root chrome hosting Vela's 4 core workspaces:
/// - Mobile (`width < 768`): Floating frosted-glass pill navigation bar
/// - Desktop (`width >= 768`): 240px editorial rail + centered max-980px stage
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.controller,
  });

  final VelaController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;

  static const List<_NavDestination> _destinations = <_NavDestination>[
    _NavDestination(
      label: 'Talk',
      icon: PhosphorIconsRegular.waveform,
      activeIcon: PhosphorIconsFill.waveform,
    ),
    _NavDestination(
      label: 'Memory',
      icon: PhosphorIconsRegular.brain,
      activeIcon: PhosphorIconsFill.brain,
    ),
    _NavDestination(
      label: 'Vocab',
      icon: PhosphorIconsRegular.bookOpenText,
      activeIcon: PhosphorIconsFill.bookOpenText,
    ),
    _NavDestination(
      label: 'Studio',
      icon: PhosphorIconsRegular.slidersHorizontal,
      activeIcon: PhosphorIconsFill.slidersHorizontal,
    ),
  ];

  void _selectTab(int index) {
    if (_selectedIndex == index) return;
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 768;

    final pages = <Widget>[
      TalkScreen(controller: widget.controller),
      MemoryScreen(controller: widget.controller),
      VocabScreen(controller: widget.controller),
      SettingsScreen(controller: widget.controller),
    ];

    final stage = IndexedStack(
      index: _selectedIndex,
      children: pages,
    );

    return Scaffold(
      backgroundColor: p.canvas,
      body: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Stack(
          children: [
            if (isDesktop)
              Row(
                children: [
                  FocusTraversalOrder(
                    order: const NumericFocusOrder(1.0),
                    child: _DesktopEditorialSidebar(
                      controller: widget.controller,
                      destinations: _destinations,
                      selectedIndex: _selectedIndex,
                      onSelect: _selectTab,
                    ),
                  ),
                  Expanded(
                    child: FocusTraversalOrder(
                      order: const NumericFocusOrder(2.0),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 980),
                          child: stage,
                        ),
                      ),
                    ),
                  ),
                ],
              )
            else
              Positioned.fill(
                child: FocusTraversalOrder(
                  order: const NumericFocusOrder(1.0),
                  child: stage,
                ),
              ),

            // Mobile Floating Frosted Pill Navigation Bar
            if (!isDesktop)
              Positioned(
                left: 16,
                right: 16,
                bottom: 0,
                child: FocusTraversalOrder(
                  order: const NumericFocusOrder(2.0),
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: ListenableBuilder(
                            listenable: widget.controller,
                            builder: (context, _) {
                              final pendingCount =
                                  widget.controller.usesPersonalService
                                      ? widget.controller.pendingBorrowed.length
                                      : 0;
                              return _MobileFloatingNavCapsule(
                                destinations: _destinations,
                                selectedIndex: _selectedIndex,
                                onSelect: _selectTab,
                                vocabBadgeCount: pendingCount,
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // Top-Level Floating Memory / Vocab / Streak Pulse Toast
            Positioned.fill(
              child: MemoryPulseToastOverlay(controller: widget.controller),
            ),
          ],
        ),
      ),
    );
  }
}

class _MobileFloatingNavCapsule extends StatelessWidget {
  const _MobileFloatingNavCapsule({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
    this.vocabBadgeCount = 0,
  });

  final List<_NavDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final int vocabBadgeCount;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;

    return SpecularGlass(
      borderRadius: VelaRadius.pill,
      sigma: 24,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: p.isDark ? 0.36 : 0.12),
          blurRadius: 24,
          offset: const Offset(0, 10),
        ),
      ],
      child: SizedBox(
        height: 52,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: List<Widget>.generate(destinations.length, (i) {
            final dest = destinations[i];
            final selected = i == selectedIndex;
            final showDot = i == 2 && vocabBadgeCount > 0;
            return TactilePress(
              key: ValueKey<String>('nav_tab_${dest.label.toLowerCase()}'),
              onTap: () => onSelect(i),
              pressedScale: 0.95,
              selected: selected,
              semanticLabel: showDot ? '${dest.label}（$vocabBadgeCount 条待收表达）' : dest.label,
              excludeChildSemantics: true,
              borderRadius: BorderRadius.circular(VelaRadius.pill),
              child: AnimatedSize(
                duration: VelaMotion.resolve(context, VelaMotion.normal),
                curve: Curves.easeOutCubic,
                child: Container(
                  height: 46,
                  constraints: BoxConstraints(
                    minWidth: selected ? 0 : 48,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? p.accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(VelaRadius.pill),
                  ),
                  padding: selected
                      ? const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        )
                      : const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Icon(
                            selected ? dest.activeIcon : dest.icon,
                            size: 19,
                            color: selected ? Colors.white : p.inkSecondary,
                          ),
                          if (showDot)
                            Positioned(
                              right: -4,
                              top: -3,
                              child: Container(
                                key: const ValueKey<String>('nav_vocab_dot'),
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: selected ? Colors.white : p.dangerFill,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: selected ? p.accent : p.surface1,
                                    width: 1.2,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (selected) ...[
                        const SizedBox(width: 7),
                        Text(
                          dest.label,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.visible,
                          style: const TextStyle(
                            fontFamily: VelaFonts.sans,
                            fontFamilyFallback: VelaFonts.cjkFallback,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            height: 1.15,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

class _DesktopEditorialSidebar extends StatelessWidget {
  const _DesktopEditorialSidebar({
    required this.controller,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
  });

  final VelaController controller;
  final List<_NavDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;

    return Container(
      width: 240,
      decoration: BoxDecoration(
        color: p.surface1,
        border: Border(
          right: BorderSide(color: p.borderSubtle, width: 1),
        ),
      ),
      child: SafeArea(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final isDark = controller.settings.darkMode;
            final floorMet = controller.todayProgress.floorMet;
            final streak = controller.currentStreakDays;
            final progress = controller.todayFloorProgress;

            return LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: IntrinsicHeight(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 22, 16, 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                  // Minimal Geometric Emblem + Editorial Wordmark
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 34,
                          height: 34,
                          child: CustomPaint(
                            painter: _VelaMarkPainter(
                              accent: p.accent,
                              cyan: p.cyan,
                            ),
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(
                            'VELA',
                            style: TextStyle(
                              fontFamily: VelaFonts.sans,
                              fontFamilyFallback: VelaFonts.cjkFallback,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.8,
                              color: p.inkPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),

                  // 4 Clean Navigation Items
                  ...List<Widget>.generate(destinations.length, (i) {
                    final dest = destinations[i];
                    final selected = i == selectedIndex;
                    final badgeCount =
                        (i == 2 && controller.usesPersonalService)
                            ? controller.pendingBorrowed.length
                            : 0;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: TactilePress(
                        key: ValueKey<String>(
                          'nav_tab_${dest.label.toLowerCase()}',
                        ),
                        onTap: () => onSelect(i),
                        selected: selected,
                        semanticLabel: badgeCount > 0
                            ? '${dest.label}（$badgeCount 条待收表达）'
                            : dest.label,
                        excludeChildSemantics: true,
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: selected ? p.accentSoft : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected
                                  ? p.accent.withValues(alpha: 0.45)
                                  : Colors.transparent,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                selected ? dest.activeIcon : dest.icon,
                                size: 19,
                                color: selected ? p.accent : p.inkSecondary,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  dest.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: VelaFonts.sans,
                                    fontFamilyFallback: VelaFonts.cjkFallback,
                                    fontSize: 14,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: selected
                                        ? p.inkPrimary
                                        : p.inkSecondary,
                                  ),
                                ),
                              ),
                              if (badgeCount > 0)
                                Container(
                                  key: const ValueKey<String>(
                                    'sidebar_vocab_badge',
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.dangerFill,
                                    borderRadius: BorderRadius.circular(
                                      VelaRadius.pill,
                                    ),
                                  ),
                                  child: Text(
                                    badgeCount > 99 ? '99+' : '$badgeCount',
                                    style: VelaTheme.mono(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),

                  const Spacer(),

                  // Mini Floor Streak Telemetry Card
                  VelaSurfaceCard(
                    padding: const EdgeInsets.all(14),
                    borderRadius: VelaRadius.module,
                    color: p.surface2,
                    borderColor: floorMet
                        ? p.jade.withValues(alpha: 0.4)
                        : p.borderSubtle,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              PhosphorIconsRegular.flame,
                              size: 14,
                              color: floorMet ? p.jade : p.accent,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                floorMet ? 'FLOOR MET' : 'FLOOR STREAK',
                                style: VelaTheme.mono(
                                  color: floorMet ? p.jade : p.inkMuted,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(
                              '${streak}d',
                              style: VelaTheme.mono(
                                color: p.inkPrimary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(VelaRadius.pill),
                          child: Container(
                            height: 5,
                            color: p.surface1,
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: progress.clamp(0.06, 1.0),
                              child: Container(
                                color: floorMet ? p.jade : p.accent,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: controller.isDemoMode ? p.cyan : p.jade,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                controller.isDemoMode
                                    ? 'Studio Demo'
                                    : 'Gemini Live',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: VelaTheme.mono(
                                  color: p.inkSecondary,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Quick Dark / Light Ceramic Theme Toggle
                  TactilePress(
                    key: const ValueKey<String>('sidebar_theme_toggle'),
                    onTap: controller.toggleDarkMode,
                    semanticLabel: 'Toggle theme',
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: p.surface2,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.borderSubtle),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isDark
                                ? PhosphorIconsRegular.moon
                                : PhosphorIconsRegular.sun,
                            size: 16,
                            color: isDark ? p.cyan : p.accent,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              isDark ? 'Nocturne Ceramic' : 'Porcelain Light',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: p.inkPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
          },
        ),
      ),
    );
  }
}

/// Minimal architectural geometric star-orbit emblem for Vela (zero emoji).
class _VelaMarkPainter extends CustomPainter {
  const _VelaMarkPainter({required this.accent, required this.cyan});

  final Color accent;
  final Color cyan;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.shortestSide / 2;

    canvas.drawCircle(
      center,
      r * 0.9,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = accent.withValues(alpha: 0.7),
    );
    canvas.drawCircle(
      center,
      r * 0.56,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = cyan.withValues(alpha: 0.85),
    );
    canvas.drawCircle(
      center,
      r * 0.22,
      Paint()..color = accent,
    );
    canvas.drawCircle(
      Offset(center.dx + r * 0.62, center.dy - r * 0.62),
      r * 0.12,
      Paint()..color = cyan,
    );
  }

  @override
  bool shouldRepaint(covariant _VelaMarkPainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.cyan != cyan;
}
