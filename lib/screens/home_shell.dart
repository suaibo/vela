import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import '../widgets/memory_pulse_toast.dart';
import '../widgets/specular_glass.dart';
import '../widgets/tactile_button.dart';
import '../widgets/vela_onboarding_sheet.dart';
import 'memory_screen.dart';
import 'settings_screen.dart';
import 'talk_screen.dart';
import 'vocab_screen.dart';

class _NavDestination {
  const _NavDestination({
    required this.id,
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String id;
  final String label;
  final IconData icon;
  final IconData activeIcon;
}

/// Adaptive root chrome hosting Vela's 4 core workspaces:
/// - Mobile (`width < 768`): Grounded matte architectural capsule bar (auto-hides during live voice call)
/// - Desktop (`width >= 768`): 240px editorial rail + centered max-980px stage
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.controller,
    this.offerFirstRun = false,
  });

  final VelaController controller;
  final bool offerFirstRun;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    if (widget.offerFirstRun && widget.controller.settings.apiKey.trim().isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _offerFirstRun());
    }
  }

  Future<void> _offerFirstRun() async {
    const seen = 'vela.firstRun.seen';
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(seen) == true) return;
    } catch (_) {
      // A missing optional preference must not block startup.
      return;
    }
    if (!mounted || _selectedIndex != 0 || widget.controller.isSessionActive ||
        widget.controller.settings.apiKey.trim().isNotEmpty ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    final outcome = await showVelaOnboardingSheet(context, widget.controller);
    try {
      await prefs.setBool(seen, true);
    } catch (_) {
      // Dismissal is still valid for this run.
    }
    if (!mounted) return;
    if (outcome == VelaOnboardingOutcome.tryDemo) {
      await widget.controller.setTextInputMode(true);
    } else if (outcome == VelaOnboardingOutcome.configuredVoice) {
      await showSeedClearPromptIfNeeded(context, widget.controller);
    }
  }
  // The tabs already listen to the controller. A navigation change only
  // changes visibility and ticker activity, not the contents of every page.
  late List<Widget> _pages = _createPages();

  List<Widget> _createPages() => [
    TalkScreen(
      controller: widget.controller,
      offerMicPrePrompt: widget.offerFirstRun,
    ),
    MemoryScreen(controller: widget.controller),
    VocabScreen(controller: widget.controller),
    SettingsScreen(controller: widget.controller),
  ];

  @override
  void didUpdateWidget(covariant HomeShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) _pages = _createPages();
  }

  static const List<_NavDestination> _destinations = <_NavDestination>[
    _NavDestination(
      id: 'talk',
      label: '对话',
      icon: PhosphorIconsRegular.waveform,
      activeIcon: PhosphorIconsFill.waveform,
    ),
    _NavDestination(
      id: 'memory',
      label: '记忆',
      icon: PhosphorIconsRegular.listBullets,
      activeIcon: PhosphorIconsFill.listBullets,
    ),
    _NavDestination(
      id: 'vocab',
      label: '词库',
      icon: PhosphorIconsRegular.bookOpenText,
      activeIcon: PhosphorIconsFill.bookOpenText,
    ),
    _NavDestination(
      id: 'studio',
      label: '设置',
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

    final stage = IndexedStack(
      index: _selectedIndex,
      children: [
        for (int i = 0; i < _pages.length; i++)
          TickerMode(
            enabled: i == _selectedIndex,
            child: RepaintBoundary(child: _pages[i]),
          ),
      ],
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

            // Mobile Grounded Matte Capsule Navigation Bar
            // Automatically yields space during an active voice session on Talk.
            if (!isDesktop)
              Positioned(
                left: 18,
                right: 18,
                bottom: 0,
                child: FocusTraversalOrder(
                  order: const NumericFocusOrder(2.0),
                  child: ListenableBuilder(
                    listenable: widget.controller,
                    builder: (context, _) {
                      final hideForActiveCall =
                          _selectedIndex == 0 &&
                          widget.controller.isSessionActive;
                      if (hideForActiveCall) {
                        return const SizedBox.shrink();
                      }
                      final pendingCount =
                          widget.controller.usesPersonalService
                              ? widget.controller.pendingBorrowed.length
                              : 0;
                      return SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 420),
                              child: RepaintBoundary(
                                child: _MobileMatteNavBar(
                                  destinations: _destinations,
                                  selectedIndex: _selectedIndex,
                                  onSelect: _selectTab,
                                  vocabBadgeCount: pendingCount,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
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

/// Clean grounded matte tab capsule (Atoms / Granola aesthetic — zero neon glow).
class _MobileMatteNavBar extends StatelessWidget {
  const _MobileMatteNavBar({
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

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.isDark
            ? p.surface1.withValues(alpha: 0.90)
            : p.surface1.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: p.borderSubtle.withValues(alpha: p.isDark ? 0.52 : 0.72),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.isDark ? 0.24 : 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: SizedBox(
        height: 52,
        child: Row(
          children: List<Widget>.generate(destinations.length, (i) {
            final dest = destinations[i];
            final selected = i == selectedIndex;
            final showDot = i == 2 && vocabBadgeCount > 0;
            return Expanded(
              child: TactilePress(
                key: ValueKey<String>('nav_tab_${dest.id}'),
                onTap: () => onSelect(i),
                pressedScale: 0.96,
                selected: selected,
                semanticLabel: showDot
                    ? '${dest.label}（$vocabBadgeCount 条待收表达）'
                    : dest.label,
                excludeChildSemantics: true,
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    color: selected
                        ? (p.isDark
                            ? p.inkPrimary.withValues(alpha: 0.07)
                            : p.surface2)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Icon(
                            selected ? dest.activeIcon : dest.icon,
                            size: 18,
                            color: selected ? p.inkPrimary : p.inkMuted,
                          ),
                          if (showDot)
                            Positioned(
                              right: -5,
                              top: -3,
                              child: Container(
                                key: const ValueKey<String>('nav_vocab_dot'),
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: p.dangerFill,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: selected ? p.surface1 : p.surface2,
                                    width: 1.1,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        dest.label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        style: TextStyle(
                          fontFamily: VelaFonts.sans,
                          fontFamilyFallback: VelaFonts.cjkFallback,
                          fontSize: 10.5,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500,
                          height: 1.1,
                          color: selected ? p.inkPrimary : p.inkMuted,
                        ),
                      ),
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
                            // Minimalist Sailboat + Vermilion Dot Architectural Wordmark
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 30,
                                    height: 30,
                                    child: CustomPaint(
                                      painter: _VelaSailEmblemPainter(
                                        ink: p.inkPrimary,
                                        seaGlass: p.markerInk,
                                        vermilion: p.vermilion,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Text(
                                      'VELA',
                                      style: TextStyle(
                                        fontFamily: VelaFonts.sans,
                                        fontFamilyFallback:
                                            VelaFonts.cjkFallback,
                                        fontSize: 16.5,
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
                                  key: ValueKey<String>('nav_tab_${dest.id}'),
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
                                      color: selected
                                          ? p.surface2
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: selected
                                            ? p.borderHighlight
                                            : Colors.transparent,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          selected ? dest.activeIcon : dest.icon,
                                          size: 19,
                                          color: selected
                                              ? p.inkPrimary
                                              : p.inkSecondary,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            dest.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontFamily: VelaFonts.sans,
                                              fontFamilyFallback:
                                                  VelaFonts.cjkFallback,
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
                                              borderRadius:
                                                  BorderRadius.circular(
                                                VelaRadius.pill,
                                              ),
                                            ),
                                            child: Text(
                                              badgeCount > 99
                                                  ? '99+'
                                                  : '$badgeCount',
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
                                  ? p.markerBorder
                                  : p.borderSubtle,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        PhosphorIconsRegular.flame,
                                        size: 14,
                                        color: floorMet
                                            ? p.markerInk
                                            : p.vermilion,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          floorMet
                                              ? 'FLOOR MET'
                                              : 'FLOOR STREAK',
                                          style: VelaTheme.mono(
                                            color: floorMet
                                                ? p.markerInk
                                                : p.inkMuted,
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
                                    borderRadius: BorderRadius.circular(
                                      VelaRadius.pill,
                                    ),
                                    child: Container(
                                      height: 4,
                                      color: p.surface1,
                                      alignment: Alignment.centerLeft,
                                      child: FractionallySizedBox(
                                        widthFactor: progress.clamp(0.06, 1.0),
                                        child: Container(
                                          color: floorMet
                                              ? p.markerInk
                                              : p.inkPrimary,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Container(
                                        width: 6.5,
                                        height: 6.5,
                                        decoration: BoxDecoration(
                                          color: controller.isDemoMode
                                              ? p.inkMuted
                                              : p.markerInk,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          controller.isDemoMode
                                              ? '文字演示'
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

                            // Quick Dark / Light Porcelain Theme Toggle
                            TactilePress(
                              key: const ValueKey<String>(
                                'sidebar_theme_toggle',
                              ),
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
                                      color: p.inkPrimary,
                                    ),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Text(
                                        isDark ? '炭石深色' : '白瓷浅色',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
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

/// Minimal architectural sailboat + vermilion anchor emblem for Vela sidebar.
class _VelaSailEmblemPainter extends CustomPainter {
  const _VelaSailEmblemPainter({
    required this.ink,
    required this.seaGlass,
    required this.vermilion,
  });

  final Color ink;
  final Color seaGlass;
  final Color vermilion;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Mainsail silhouette
    final mainSail = Path()
      ..moveTo(w * 0.50, h * 0.14)
      ..quadraticBezierTo(w * 0.22, h * 0.44, w * 0.18, h * 0.72)
      ..lineTo(w * 0.48, h * 0.72)
      ..close();
    canvas.drawPath(mainSail, Paint()..color = ink);

    // Sea-glass jib sail
    final jibSail = Path()
      ..moveTo(w * 0.55, h * 0.28)
      ..quadraticBezierTo(w * 0.76, h * 0.50, w * 0.80, h * 0.72)
      ..lineTo(w * 0.55, h * 0.72)
      ..close();
    canvas.drawPath(
      jibSail,
      Paint()..color = seaGlass.withValues(alpha: 0.75),
    );

    // Hull crescent
    final hull = Path()
      ..moveTo(w * 0.14, h * 0.78)
      ..lineTo(w * 0.84, h * 0.78)
      ..quadraticBezierTo(w * 0.72, h * 0.90, w * 0.28, h * 0.90)
      ..close();
    canvas.drawPath(hull, Paint()..color = ink);

    // Signature vermilion dot
    canvas.drawCircle(
      Offset(w * 0.76, h * 0.22),
      w * 0.085,
      Paint()..color = vermilion,
    );
  }

  @override
  bool shouldRepaint(covariant _VelaSailEmblemPainter oldDelegate) =>
      oldDelegate.ink != ink ||
      oldDelegate.seaGlass != seaGlass ||
      oldDelegate.vermilion != vermilion;
}
