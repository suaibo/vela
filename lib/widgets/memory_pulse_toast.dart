import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/vela_models.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import 'specular_glass.dart';

/// Floating top-center editorial micro-toast listening to
/// [VelaController.pulseEvents]. Displays a miniature `vela_memory_pulse.json`
/// animation and auto-dismisses cleanly after 3.5 seconds.
class MemoryPulseToastOverlay extends StatefulWidget {
  const MemoryPulseToastOverlay({
    super.key,
    required this.controller,
  });

  final VelaController controller;

  @override
  State<MemoryPulseToastOverlay> createState() =>
      _MemoryPulseToastOverlayState();
}

class _MemoryPulseToastOverlayState extends State<MemoryPulseToastOverlay> {
  StreamSubscription<MemoryPulseEvent>? _sub;
  Timer? _dismissTimer;
  MemoryPulseEvent? _activeEvent;

  @override
  void initState() {
    super.initState();
    _sub = widget.controller.pulseEvents.listen(_showEvent);
  }

  @override
  void didUpdateWidget(covariant MemoryPulseToastOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _sub?.cancel();
      _sub = widget.controller.pulseEvents.listen(_showEvent);
    }
  }

  void _showEvent(MemoryPulseEvent event) {
    _dismissTimer?.cancel();
    if (!mounted) return;
    setState(() => _activeEvent = event);
    _dismissTimer = Timer(const Duration(milliseconds: 3500), () {
      if (mounted) {
        setState(() => _activeEvent = null);
      }
    });
  }

  void _dismissNow() {
    _dismissTimer?.cancel();
    if (mounted) {
      setState(() => _activeEvent = null);
    }
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final event = _activeEvent;
    final media = MediaQuery.of(context);
    final isDesktop = media.size.width >= 768;
    // Always clears the top telemetry header bar (height ~44px + top padding)
    // so the toast floats cleanly in the open breathing space above the Orb.
    final topOffset = media.padding.top + (isDesktop ? 72.0 : 64.0);

    return IgnorePointer(
      ignoring: event == null,
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.only(top: topOffset, left: 16, right: 16),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) {
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, -0.25),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              );
            },
            child: event == null
                ? const SizedBox.shrink(key: ValueKey<String>('empty'))
                : Semantics(
                    container: true,
                    liveRegion: true,
                    label: '${event.title}，${event.subtitle}',
                    child: GestureDetector(
                      key: const ValueKey<String>('memory_pulse_toast_card'),
                      onTap: _dismissNow,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: SpecularGlass(
                          borderRadius: VelaRadius.pill,
                          opacity: p.isDark ? 0.90 : 0.94,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 9,
                          ),
                          borderColor: _accentForKind(event.kind, p)
                              .withValues(alpha: 0.5),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: p.isDark ? 0.48 : 0.16,
                              ),
                              blurRadius: 24,
                              offset: const Offset(0, 10),
                            ),
                          ],
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  color: event.kind == MemoryPulseKind.floorMet
                                      ? p.vermilionSoft
                                      : p.markerBg,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color:
                                        event.kind == MemoryPulseKind.floorMet
                                            ? p.vermilion.withValues(
                                                alpha: 0.35,
                                              )
                                            : p.markerBorder,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Icon(
                                  event.kind == MemoryPulseKind.floorMet
                                      ? PhosphorIconsFill.flame
                                      : PhosphorIconsRegular.compass,
                                  size: 13.5,
                                  color: event.kind == MemoryPulseKind.floorMet
                                      ? p.vermilion
                                      : p.markerInk,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      event.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelLarge
                                          ?.copyWith(
                                            fontSize: 12.5,
                                            color: p.inkPrimary,
                                          ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      event.subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            fontSize: 11.5,
                                            color: p.inkSecondary,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Color _accentForKind(MemoryPulseKind kind, VelaPalette p) {
    return switch (kind) {
      MemoryPulseKind.memorySaved => p.cyan,
      MemoryPulseKind.vocabHit => p.jade,
      MemoryPulseKind.polishReady => p.accent,
      MemoryPulseKind.floorMet => p.jade,
      MemoryPulseKind.sessionResumed => p.cyan,
    };
  }
}
