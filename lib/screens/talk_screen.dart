import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/vela_models.dart';
import '../services/demo_companion_engine.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import '../widgets/active_context_sheet.dart';
import '../widgets/how_do_you_say_sheet.dart';
import '../widgets/liquid_streaming_text.dart';
import '../widgets/native_polish_drawer.dart';
import '../widgets/session_reflection_sheet.dart';
import '../widgets/specular_glass.dart';
import '../widgets/tactile_button.dart';
import '../widgets/vela_lottie_orb.dart';

/// Hero page — Vela Talk Studio.
/// Balances an expansive celestial Orb stage, minimal live telemetry,
/// non-intrusive subtitles, scenario selection, and zero-friction Demo/Live controls.
class TalkScreen extends StatefulWidget {
  const TalkScreen({
    super.key,
    required this.controller,
  });

  final VelaController controller;

  @override
  State<TalkScreen> createState() => _TalkScreenState();
}

class _TalkScreenState extends State<TalkScreen> {
  final TextEditingController _composerController = TextEditingController();
  final ScrollController _transcriptScroll = ScrollController();
  bool _showTranscript = false;
  bool _hideAssistantCaptions = false;
  int _lastTurnCount = 0;

  @override
  void initState() {
    super.initState();
    VelaAnimations.precacheOrbAssets();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant TalkScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  void _onControllerChanged() {
    final turns = widget.controller.currentTranscript.length;
    if (turns != _lastTurnCount) {
      _lastTurnCount = turns;
      if (_showTranscript && _transcriptScroll.hasClients) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_transcriptScroll.hasClients) {
            _transcriptScroll.animateTo(
              _transcriptScroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
            );
          }
        });
      }
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _composerController.dispose();
    _transcriptScroll.dispose();
    super.dispose();
  }

  String _formatTimer(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _orbStatusLabel(VelaController c) {
    return switch (c.orbState) {
      OrbState.idle => '轻触光球开始',
      OrbState.connecting => '正在连接…',
      OrbState.listening => c.isMicMuted ? '已静音' : '正在倾听',
      OrbState.thinking => '思考中…',
      OrbState.speaking => '${c.settings.companionName} 说话中',
      OrbState.reconnecting => '无感续连中 (#${c.reconnectCount})',
    };
  }

  Future<void> _handleOrbTap() async {
    final c = widget.controller;
    if (!c.isSessionActive) {
      await c.startSession();
    } else if (c.orbState == OrbState.speaking) {
      await c.interruptSpeaking();
    } else {
      c.toggleMute();
    }
  }

  Future<void> _handleSend([String? preset]) async {
    final text = (preset ?? _composerController.text).trim();
    if (text.isEmpty) return;
    if (preset == null) {
      _composerController.clear();
    }
    await widget.controller.sendUserMessage(text);
  }

  Future<void> _handleEndSession() async {
    final bundle = await widget.controller.endSession();
    if (!mounted || bundle == null) return;
    await showSessionReflectionSheet(
      context,
      controller: widget.controller,
      bundle: bundle,
    );
  }

  void _openHowToSay() {
    showHowDoYouSaySheet(
      context,
      controller: widget.controller,
      onUsePhrase: (phrase) {
        _composerController.text = phrase;
        _handleSend(phrase);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final p = context.vela;
        final width = MediaQuery.sizeOf(context).width;
        final isDesktop = width >= 768;
        final orbSize = isDesktop
            ? (_showTranscript ? 216.0 : 268.0)
            : (_showTranscript ? 164.0 : 212.0);

        final latestTurn = c.currentTranscript.isNotEmpty
            ? c.currentTranscript.last
            : null;
        final showComposer =
            c.isDemoMode || c.isTextInputMode || c.isSessionActive;

        return SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final horizontalPad = isDesktop ? 32.0 : 18.0;
              final topPad = isDesktop ? 22.0 : 10.0;
              final bottomPad = isDesktop ? 36.0 : 96.0;
              final minContentHeight =
                  (constraints.maxHeight - topPad - bottomPad).clamp(
                    0.0,
                    double.infinity,
                  );

              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  horizontalPad,
                  topPad,
                  horizontalPad,
                  bottomPad,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: minContentHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Top Telemetry Header
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildTelemetryHeader(context, c, p),
                          if (c.lastError != null) ...[
                            const SizedBox(height: 8),
                            _ErrorBanner(
                              message: c.lastError!,
                              actionLabel: c.canReconnectLive ? '重新连接' : null,
                              onAction: c.canReconnectLive
                                  ? c.reconnectLiveSession
                                  : null,
                            ),
                          ],
                        ],
                      ),

                      // Center Hero Orb + Full Live Caption Stage
                      Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: isDesktop ? 18 : 12,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(
                              child: VelaLottieOrb(
                                state: c.orbState,
                                amplitude: c.audioAmplitude,
                                size: orbSize,
                                onTap: _handleOrbTap,
                              ),
                            ),
                            SizedBox(height: isDesktop ? 12 : 8),
                            Center(
                              child: Column(
                                children: [
                                  Text(
                                    _orbStatusLabel(c),
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: p.inkSecondary,
                                          fontWeight: FontWeight.w500,
                                        ),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      _MicroTelemetryBadge(
                                        icon: PhosphorIconsRegular.flame,
                                        color: c.todayProgress.floorMet
                                            ? p.jade
                                            : p.inkSecondary,
                                        label: c.todayProgress.floorMet
                                            ? '保底已达 · ${c.currentStreakDays}d'
                                            : '保底 ${c.todayProgress.turnsCount}/3',
                                      ),
                                      _MicroTelemetryBadge(
                                        icon: PhosphorIconsRegular.sparkle,
                                        color: p.cyan,
                                        label:
                                            '注入词 ${c.activeTodayVocab.length}',
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(height: isDesktop ? 16 : 12),

                            // Inline muted-mic reminder above caption card (Claude voice pattern)
                            if (c.isSessionActive && c.isMicMuted) ...[
                              Center(
                                child: TactilePress(
                                  key: const ValueKey<String>(
                                    'talk_mic_muted_banner',
                                  ),
                                  onTap: c.toggleMute,
                                  semanticLabel: '麦克风已静音，点击恢复拾音',
                                  borderRadius: BorderRadius.circular(
                                    VelaRadius.pill,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.vermilion.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(
                                        VelaRadius.pill,
                                      ),
                                      border: Border.all(
                                        color: p.vermilion.withValues(
                                          alpha: 0.45,
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          PhosphorIconsRegular.microphoneSlash,
                                          size: 14,
                                          color: p.vermilion,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          '麦克风已静音 · 点此恢复',
                                          style: VelaTheme.mono(
                                            color: p.vermilion,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],

                            // 3. Live Caption & Acoustic Ribbon Card (no premature truncation!)
                            _LiveCaptionCard(
                              turn: latestTurn,
                              companionName: c.settings.companionName,
                              orbState: c.orbState,
                              turnCount: c.currentTranscript.length,
                              transcriptExpanded: _showTranscript,
                              blindListening: _hideAssistantCaptions,
                              onToggleBlindListening: () => setState(
                                () => _hideAssistantCaptions =
                                    !_hideAssistantCaptions,
                              ),
                              onToggleTranscript: () => setState(
                                () => _showTranscript = !_showTranscript,
                              ),
                              onReplayVoice: c.supportsVoiceReplay &&
                                      latestTurn != null &&
                                      !latestTurn.isUser &&
                                      latestTurn.text.trim().isNotEmpty
                                  ? () => c.replayMessageVoice(latestTurn.text)
                                  : null,
                            ),

                            // 4. Optional Collapsible Multi-Turn Transcript Drawer
                            AnimatedSize(
                              duration: const Duration(milliseconds: 240),
                              curve: Curves.easeOutCubic,
                              child: _showTranscript
                                  ? Padding(
                                      padding: const EdgeInsets.only(top: 10),
                                      child: _TranscriptPanel(
                                        turns: c.currentTranscript,
                                        companionName:
                                            c.settings.companionName,
                                        scrollController: _transcriptScroll,
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ),
                      ),

                      // Bottom Interactive Control Deck (Scenarios + Controls + Quick Prompts + Composer)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AnimatedSize(
                            duration: VelaMotion.resolve(
                              context,
                              VelaMotion.normal,
                            ),
                            curve: Curves.easeOutCubic,
                            child: (c.isDemoMode ||
                                    !c.isSessionActive ||
                                    c.isTextInputMode)
                                ? Padding(
                                    padding: EdgeInsets.only(
                                      bottom: isDesktop ? 14 : 12,
                                    ),
                                    child: SingleChildScrollView(
                                      key: const ValueKey<String>(
                                        'talk_scenario_strip',
                                      ),
                                      scrollDirection: Axis.horizontal,
                                      child: Row(
                                        children: List<Widget>.generate(
                                          DemoScenario.values.length,
                                          (index) {
                                            final scenario =
                                                DemoScenario.values[index];
                                            final selected =
                                                c.activeDemoScenario ==
                                                scenario;
                                            return Padding(
                                              padding: EdgeInsets.only(
                                                right:
                                                    index <
                                                            DemoScenario
                                                                    .values
                                                                    .length -
                                                                1
                                                        ? 8
                                                        : 0,
                                              ),
                                              child: TactilePress(
                                                onTap: () => c
                                                    .selectDemoScenario(
                                                      scenario,
                                                    ),
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      VelaRadius.pill,
                                                    ),
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 13,
                                                        vertical: 8,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: selected
                                                        ? p.accentSoft
                                                        : p.surface1,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          VelaRadius.pill,
                                                        ),
                                                    border: Border.all(
                                                      color: selected
                                                          ? p.accent.withValues(
                                                              alpha: 0.65,
                                                            )
                                                          : p.borderSubtle,
                                                    ),
                                                  ),
                                                  alignment: Alignment.center,
                                                  child: Text(
                                                    scenario.titleEn,
                                                    maxLines: 1,
                                                    softWrap: false,
                                                    overflow:
                                                        TextOverflow.visible,
                                                    style: TextStyle(
                                                      fontFamily:
                                                          VelaFonts.sans,
                                                      fontFamilyFallback:
                                                          VelaFonts.cjkFallback,
                                                      fontSize: 12.5,
                                                      fontWeight: selected
                                                          ? FontWeight.w600
                                                          : FontWeight.w500,
                                                      color: selected
                                                          ? p.inkPrimary
                                                          : p.inkSecondary,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                          _buildControlDeck(context, c, p),
                          if (showComposer) ...[
                            SizedBox(height: isDesktop ? 12 : 10),
                            _QuickStarterRow(
                              prompts: c.activeDemoScenario.suggestedPrompts,
                              onPick: (prompt) => _handleSend(prompt),
                            ),
                            const SizedBox(height: 10),
                            _ComposerBar(
                              controller: _composerController,
                              onSend: () => _handleSend(),
                              isSessionActive: c.isSessionActive,
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildTelemetryHeader(
    BuildContext context,
    VelaController c,
    VelaPalette p,
  ) {
    final statusColor = c.isSessionActive
        ? (c.orbState == OrbState.reconnecting ? p.vermilion : p.jade)
        : (c.isDemoMode ? p.cyan : p.accent);
    final compactHeader = MediaQuery.sizeOf(context).width < 430;
    final modeText = c.isSessionActive && c.orbState == OrbState.reconnecting
        ? '重连中'
        : (c.isDemoMode
              ? (compactHeader ? 'Demo' : 'Studio Demo')
              : (compactHeader ? 'Live' : 'Live · Continuous'));

    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: SpecularGlass(
              borderRadius: VelaRadius.pill,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              sigma: 14,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: statusColor,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: statusColor.withValues(alpha: 0.55),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      modeText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 12,
                    margin: const EdgeInsets.symmetric(horizontal: 9),
                    color: p.borderHighlight,
                  ),
                  Text(
                    _formatTimer(c.sessionElapsed),
                    style: VelaTheme.mono(
                      color: c.isSessionActive ? p.inkPrimary : p.inkSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (c.settings.enableContextCompression &&
                      c.settings.enableSessionResumption &&
                      MediaQuery.sizeOf(context).width >= 430) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: p.accentSoft,
                        borderRadius: BorderRadius.circular(VelaRadius.pill),
                      ),
                      child: Text(
                        'AUTO',
                        style: VelaTheme.mono(
                          color: p.cyan,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 2),
        VelaIconButton(
          key: const ValueKey<String>('talk_speaker_toggle'),
          icon: c.isSpeakerMuted
              ? PhosphorIconsRegular.speakerSlash
              : PhosphorIconsRegular.speakerHigh,
          tooltip: '外放开关',
          size: 36,
          active: c.isSpeakerMuted,
          activeColor: p.vermilion,
          onPressed: c.toggleSpeakerMute,
        ),
        VelaIconButton(
          icon: PhosphorIconsRegular.listBullets,
          tooltip: '对话记录',
          size: 36,
          active: _showTranscript,
          onPressed: () => setState(() => _showTranscript = !_showTranscript),
        ),
        VelaIconButton(
          icon: PhosphorIconsRegular.sparkle,
          tooltip: '地道表达',
          size: 36,
          activeColor: p.vermilion,
          badgeCount: c.polishCards.length,
          onPressed: () => showNativePolishDrawer(context, controller: c),
        ),
        VelaIconButton(
          icon: PhosphorIconsRegular.terminalWindow,
          tooltip: 'System Instruction',
          size: 36,
          onPressed: () => showActiveContextSheet(context, controller: c),
        ),
      ],
    );
  }

  Widget _buildControlDeck(
    BuildContext context,
    VelaController c,
    VelaPalette p,
  ) {
    final isWide = MediaQuery.sizeOf(context).width >= 520;

    if (!c.isSessionActive) {
      return Row(
        children: [
          VelaButton(
            label: 'How to say?',
            icon: PhosphorIconsRegular.translate,
            variant: VelaButtonVariant.secondary,
            compact: true,
            onPressed: _openHowToSay,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: VelaButton(
              label: 'Start Talking',
              icon: PhosphorIconsRegular.microphone,
              variant: VelaButtonVariant.primary,
              expand: true,
              onPressed: () => c.startSession(),
            ),
          ),
        ],
      );
    }

    return Row(
      children: [
        if (isWide)
          VelaButton(
            label: 'How to say?',
            icon: PhosphorIconsRegular.translate,
            variant: VelaButtonVariant.secondary,
            compact: true,
            onPressed: _openHowToSay,
          )
        else
          VelaIconButton(
            icon: PhosphorIconsRegular.translate,
            tooltip: 'How to say?',
            size: 42,
            onPressed: _openHowToSay,
          ),
        const SizedBox(width: 8),
        VelaIconButton(
          icon: c.isMicMuted
              ? PhosphorIconsRegular.microphoneSlash
              : PhosphorIconsRegular.microphone,
          tooltip: c.isMicMuted ? '取消静音' : '静音麦克风',
          active: c.isMicMuted,
          activeColor: p.vermilion,
          size: 42,
          onPressed: c.toggleMute,
        ),
        const SizedBox(width: 8),
        VelaIconButton(
          icon: PhosphorIconsRegular.keyboard,
          tooltip: '切换静默文字模式',
          active: c.isTextInputMode,
          activeColor: p.cyan,
          size: 42,
          onPressed: () => c.setTextInputMode(!c.isTextInputMode),
        ),
        if (isWide) const Spacer() else const SizedBox(width: 10),
        if (isWide)
          VelaButton(
            label: 'End & Reflect',
            icon: PhosphorIconsRegular.stopCircle,
            variant: VelaButtonVariant.danger,
            compact: true,
            loading: c.isFinalizingSession,
            onPressed: _handleEndSession,
          )
        else
          Expanded(
            child: VelaButton(
              label: 'End & Reflect',
              icon: PhosphorIconsRegular.stopCircle,
              variant: VelaButtonVariant.danger,
              compact: true,
              expand: true,
              loading: c.isFinalizingSession,
              onPressed: _handleEndSession,
            ),
          ),
      ],
    );
  }
}

class _MicroTelemetryBadge extends StatelessWidget {
  const _MicroTelemetryBadge({
    required this.icon,
    required this.color,
    required this.label,
  });

  final IconData icon;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: p.surface1,
        borderRadius: BorderRadius.circular(VelaRadius.pill),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: VelaTheme.mono(
              color: p.inkSecondary,
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveCaptionCard extends StatelessWidget {
  const _LiveCaptionCard({
    required this.turn,
    required this.companionName,
    required this.orbState,
    required this.turnCount,
    required this.transcriptExpanded,
    required this.blindListening,
    required this.onToggleBlindListening,
    required this.onToggleTranscript,
    this.onReplayVoice,
  });

  final TranscriptTurn? turn;
  final String companionName;
  final OrbState orbState;
  final int turnCount;
  final bool transcriptExpanded;
  final bool blindListening;
  final VoidCallback onToggleBlindListening;
  final VoidCallback onToggleTranscript;
  final VoidCallback? onReplayVoice;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final showRibbon =
        orbState == OrbState.speaking || orbState == OrbState.listening;

    return VelaSurfaceCard(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      borderRadius: VelaRadius.card,
      borderColor: showRibbon
          ? p.accent.withValues(alpha: 0.35)
          : p.borderSubtle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (turn != null || showRibbon || turnCount > 0) ...[
            Row(
              children: [
                if (turn != null) ...[
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: turn!.isUser ? p.jade : p.cyan,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      turn!.isUser ? 'YOU' : companionName.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VelaTheme.mono(
                        color: turn!.isUser ? p.jade : p.cyan,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.85,
                      ),
                    ),
                  ),
                ],
                AnimatedSwitcher(
                  duration: VelaMotion.resolve(context, VelaMotion.normal),
                  child: showRibbon
                      ? Padding(
                          key: const ValueKey<String>('wave_ribbon_active'),
                          padding: EdgeInsets.only(left: turn != null ? 8 : 0),
                          child: const SizedBox(
                            width: 68,
                            height: 20,
                            child: VelaSafeLottie(
                              assetPath: VelaAnimations.waveRibbon,
                              width: 68,
                              height: 20,
                              fit: BoxFit.contain,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey<String>('wave_ribbon_idle'),
                        ),
                ),
                const Spacer(),
                if (turn != null && !turn!.isUser) ...[
                  Tooltip(
                    message: blindListening ? '显示字幕' : '盲听隐藏字幕',
                    child: TactilePress(
                      key: const ValueKey<String>('caption_blind_toggle'),
                      onTap: onToggleBlindListening,
                      semanticLabel: blindListening ? '显示字幕' : '盲听隐藏字幕',
                      borderRadius: BorderRadius.circular(VelaRadius.pill),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        child: Icon(
                          blindListening
                              ? PhosphorIconsRegular.eyeSlash
                              : PhosphorIconsRegular.eye,
                          size: 16,
                          color: blindListening ? p.accent : p.inkSecondary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                ],
                if (onReplayVoice != null) ...[
                  Tooltip(
                    message: '重听',
                    child: TactilePress(
                      key: const ValueKey<String>('caption_replay_voice'),
                      onTap: onReplayVoice,
                      semanticLabel: 'Replay voice',
                      borderRadius: BorderRadius.circular(VelaRadius.pill),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        child: Icon(
                          PhosphorIconsRegular.speakerSimpleHigh,
                          size: 16,
                          color: p.cyan,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                if (turnCount > 0)
                  TactilePress(
                    onTap: onToggleTranscript,
                    semanticLabel: transcriptExpanded ? '收起对话记录' : '展开对话记录',
                    borderRadius: BorderRadius.circular(VelaRadius.pill),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.accentSoft,
                        borderRadius: BorderRadius.circular(VelaRadius.pill),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            transcriptExpanded ? '收起' : '$turnCount 条',
                            maxLines: 1,
                            softWrap: false,
                            style: VelaTheme.mono(
                              color: p.accent,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 3),
                          Icon(
                            transcriptExpanded
                                ? PhosphorIconsRegular.caretUp
                                : PhosphorIconsRegular.caretDown,
                            size: 12,
                            color: p.accent,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          if (turn == null)
            Text(
              '点击开始，直接开口聊英语',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: p.inkSecondary,
                height: 1.5,
              ),
            )
          else if (!turn!.isUser && blindListening)
            TactilePress(
              key: const ValueKey<String>('caption_blind_reveal'),
              onTap: onToggleBlindListening,
              semanticLabel: '已隐藏搭子字幕，点击查看原句',
              borderRadius: BorderRadius.circular(VelaRadius.module),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: p.surface2,
                  borderRadius: BorderRadius.circular(VelaRadius.module),
                  border: Border.all(color: p.borderSubtle),
                ),
                child: Row(
                  children: [
                    Icon(
                      PhosphorIconsRegular.ear,
                      size: 16,
                      color: p.cyan,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '盲听模式已开启 · 点此查看这句原文',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: p.inkSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (!turn!.isUser)
            LiquidStreamingText(
              text: turn!.text,
              turnId: turn!.id,
              isStreaming: turn!.isStreaming,
              accentColor: p.cyan,
              highlightedWords: turn!.highlightedVocab,
              maxLines: transcriptExpanded ? null : 6,
              overflow: transcriptExpanded
                  ? TextOverflow.clip
                  : TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyLarge!.copyWith(
                height: 1.5,
              ),
            )
          else
            _HighlightedTranscriptText(
              text: turn!.text.isEmpty ? '…' : turn!.text,
              highlights: turn!.highlightedVocab,
              maxLines: transcriptExpanded ? null : 6,
              style: Theme.of(context).textTheme.bodyLarge!.copyWith(
                height: 1.5,
              ),
            ),
          if (turn != null && turn!.highlightedVocab.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: turn!.highlightedVocab.map((word) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: p.jade.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(VelaRadius.pill),
                    border: Border.all(color: p.jade.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    'HIT · $word',
                    style: VelaTheme.mono(
                      color: p.jade,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _TranscriptPanel extends StatelessWidget {
  const _TranscriptPanel({
    required this.turns,
    required this.companionName,
    required this.scrollController,
  });

  final List<TranscriptTurn> turns;
  final String companionName;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return VelaSurfaceCard(
      padding: const EdgeInsets.all(14),
      borderRadius: VelaRadius.module,
      color: p.surface1,
      child: turns.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: Text(
                  '暂无记录',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            )
          : ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: ListView.separated(
                controller: scrollController,
                shrinkWrap: true,
                itemCount: turns.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final turn = turns[index];
                  return Align(
                    alignment: turn.isUser
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 480),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: turn.isUser ? p.accentSoft : p.surface2,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: turn.isUser
                              ? p.accent.withValues(alpha: 0.35)
                              : p.borderSubtle,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            turn.isUser ? 'YOU' : companionName.toUpperCase(),
                            style: VelaTheme.mono(
                              color: turn.isUser ? p.accent : p.cyan,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          _HighlightedTranscriptText(
                            text: turn.text,
                            highlights: turn.highlightedVocab,
                            style: Theme.of(context).textTheme.bodyMedium!
                                .copyWith(color: p.inkPrimary),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}

class _HighlightedTranscriptText extends StatelessWidget {
  const _HighlightedTranscriptText({
    required this.text,
    required this.highlights,
    required this.style,
    this.maxLines,
  });

  final String text;
  final List<String> highlights;
  final TextStyle style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    if (highlights.isEmpty) {
      return Text(
        text,
        style: style,
        maxLines: maxLines,
        overflow: maxLines != null ? TextOverflow.ellipsis : null,
      );
    }

    final p = context.vela;
    final escaped = highlights
        .where((w) => w.trim().isNotEmpty)
        .map((w) {
          final lower = w.trim().toLowerCase();
          final stem = lower.endsWith('e') && lower.length > 4
              ? lower.substring(0, lower.length - 1)
              : lower;
          return '${RegExp.escape(lower)}|${RegExp.escape(stem)}(?:s|es|ed|ing|ly|ce|cy)?';
        })
        .join('|');
    if (escaped.isEmpty) {
      return Text(
        text,
        style: style,
        maxLines: maxLines,
        overflow: maxLines != null ? TextOverflow.ellipsis : null,
      );
    }

    final regex = RegExp('\\b($escaped)\\b', caseSensitive: false);
    final spans = <TextSpan>[];
    var start = 0;

    for (final match in regex.allMatches(text)) {
      if (match.start > start) {
        spans.add(TextSpan(text: text.substring(start, match.start)));
      }
      spans.add(
        TextSpan(
          text: text.substring(match.start, match.end),
          style: style.copyWith(
            color: p.cyan,
            fontWeight: FontWeight.w700,
            decoration: TextDecoration.underline,
            decorationColor: p.cyan.withValues(alpha: 0.6),
          ),
        ),
      );
      start = match.end;
    }

    if (start < text.length) {
      spans.add(TextSpan(text: text.substring(start)));
    }

    return Text.rich(
      TextSpan(style: style, children: spans),
      maxLines: maxLines,
      overflow: maxLines != null ? TextOverflow.ellipsis : TextOverflow.clip,
    );
  }
}

class _QuickStarterRow extends StatelessWidget {
  const _QuickStarterRow({
    required this.prompts,
    required this.onPick,
  });

  final List<String> prompts;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: List<Widget>.generate(prompts.length, (index) {
          final prompt = prompts[index];
          return Padding(
            padding: EdgeInsets.only(right: index < prompts.length - 1 ? 8 : 0),
            child: TactilePress(
              key: ValueKey<String>('quick_starter_$index'),
              onTap: () => onPick(prompt),
              borderRadius: BorderRadius.circular(VelaRadius.pill),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: p.surface2,
                  borderRadius: BorderRadius.circular(VelaRadius.pill),
                  border: Border.all(color: p.borderSubtle),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      PhosphorIconsRegular.chatTeardropText,
                      size: 13,
                      color: p.cyan,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      prompt,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: p.inkPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _ComposerBar extends StatelessWidget {
  const _ComposerBar({
    required this.controller,
    required this.onSend,
    required this.isSessionActive,
  });

  final TextEditingController controller;
  final VoidCallback onSend;
  final bool isSessionActive;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: const ValueKey<String>('talk_composer_field'),
            controller: controller,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => onSend(),
            decoration: InputDecoration(
              hintText: isSessionActive ? '用英语回复…' : '输入英文开始对话…',
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 13,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        TactilePress(
          key: const ValueKey<String>('talk_send_button'),
          onTap: onSend,
          semanticLabel: 'Send message',
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: p.accent,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: const Icon(
              PhosphorIconsRegular.paperPlaneTilt,
              size: 19,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: p.vermilion.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(VelaRadius.module),
          border: Border.all(color: p.vermilion.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            Icon(
              PhosphorIconsRegular.warningCircle,
              size: 17,
              color: p.vermilion,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: p.inkPrimary,
                ),
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(width: 8),
              VelaButton(
                label: actionLabel!,
                icon: PhosphorIconsRegular.arrowsClockwise,
                variant: VelaButtonVariant.secondary,
                compact: true,
                onPressed: onAction,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
