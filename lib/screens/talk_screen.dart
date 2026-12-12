import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/vela_models.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import '../widgets/active_context_sheet.dart';
import '../widgets/how_do_you_say_sheet.dart';
import '../widgets/liquid_streaming_text.dart';
import '../widgets/native_polish_drawer.dart';
import '../widgets/session_reflection_sheet.dart';
import '../widgets/specular_glass.dart';
import '../widgets/tactile_button.dart';
import '../widgets/vela_sailboat_stage.dart';
import '../widgets/vocab_detail_sheet.dart';
import 'settings_screen.dart' show showEngineConfigSheet;

/// Hero page — Vela Talk Studio (V2 Editorial & Sculptural Craft).
/// Anchors the sculptural sailboat + real-time optical translucent mirror-river,
/// active-word index, unboxed live transcript with sea-glass
/// highlighter strokes, precision 1px audio ruler, and tactile hardware controls.
class TalkScreen extends StatefulWidget {
  const TalkScreen({
    super.key,
    required this.controller,
    this.offerMicPrePrompt = false,
  });

  final VelaController controller;
  final bool offerMicPrePrompt;

  @override
  State<TalkScreen> createState() => _TalkScreenState();
}

class _TalkScreenState extends State<TalkScreen> {
  final TextEditingController _composerController = TextEditingController();
  final FocusNode _composerFocusNode = FocusNode();
  bool _showTranscript = false;
  bool _hideAssistantCaptions = false;
  int _wordInfusedToken = 0;
  StreamSubscription<MemoryPulseEvent>? _pulseSub;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    _pulseSub = widget.controller.pulseEvents.listen((event) {
      if (event.kind == MemoryPulseKind.vocabHit && mounted) {
        setState(() => _wordInfusedToken += 1);
      }
    });
  }

  @override
  void didUpdateWidget(covariant TalkScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      _pulseSub?.cancel();
      widget.controller.addListener(_onControllerChanged);
      _pulseSub = widget.controller.pulseEvents.listen((event) {
        if (event.kind == MemoryPulseKind.vocabHit && mounted) {
          setState(() => _wordInfusedToken += 1);
        }
      });
    }
  }

  void _onControllerChanged() {
    if (_showTranscript && !widget.controller.isSessionActive) {
      setState(() => _showTranscript = false);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _pulseSub?.cancel();
    _composerFocusNode.dispose();
    _composerController.dispose();
    super.dispose();
  }

  void _toggleIdleTextInputMode(VelaController c) {
    final enteringText = !c.isTextInputMode;
    c.setTextInputMode(enteringText);
    if (enteringText) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.controller.isTextInputMode) {
          _composerFocusNode.requestFocus();
        }
      });
    } else {
      _composerFocusNode.unfocus();
    }
  }

  String _formatTimer(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _rulerStatusLabel(VelaController c) {
    if (c.isDemoMode) return '文字演示';
    if (c.isTextInputMode) return '打字中';
    return switch (c.orbState) {
      OrbState.idle => '',
      OrbState.connecting => '正在连接…',
      OrbState.listening => c.isMicMuted ? '麦克风已静音' : (c.isMicReady ? '在听' : '正在开启麦克风…'),
      OrbState.thinking => '正在想…',
      OrbState.speaking => '${c.settings.companionName} 在说话',
      OrbState.reconnecting => '正在重连 · 第 ${c.reconnectCount} 次',
    };
  }

  Future<void> _handleSailTap() async {
    final c = widget.controller;
    if (c.isFinalizingSession) return;
    if (!c.isSessionActive) {
      if (c.isDemoMode) {
        await showEngineConfigSheet(context, c, forVoice: true);
        return;
      }
      if (widget.offerMicPrePrompt) {
        final decision = await _confirmMicPrePrompt(c);
        if (!mounted || decision == _MicPrePromptDecision.cancel) return;
        if (decision == _MicPrePromptDecision.useText) {
          if (!c.isTextInputMode) _toggleIdleTextInputMode(c);
          return;
        }
      }
      if (c.isTextInputMode) await c.setTextInputMode(false);
      await c.startSession();
    } else if (c.orbState == OrbState.speaking) {
      await c.interruptSpeaking();
    } else if (c.isDemoMode) {
      return;
    } else if (c.isTextInputMode) {
      await c.setTextInputMode(false);
    } else {
      c.toggleMute();
    }
  }

  Future<_MicPrePromptDecision> _confirmMicPrePrompt(VelaController c) async {
    const seenKey = 'vela.micPrePrompt.seen';
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(seenKey) == true) {
        return _MicPrePromptDecision.allowMic;
      }
    } catch (_) {
      return _MicPrePromptDecision.allowMic;
    }
    if (!mounted) return _MicPrePromptDecision.cancel;
    final p = context.vela;
    final decision = await showModalBottomSheet<_MicPrePromptDecision>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 520,
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.9,
            ),
            child: Container(
              key: const ValueKey<String>('mic_pre_prompt_sheet'),
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
              decoration: BoxDecoration(
                color: p.surface1,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: p.borderHighlight),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: p.borderHighlight,
                            borderRadius: BorderRadius.circular(VelaRadius.pill),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Center(
                        child: Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: p.markerBg,
                            shape: BoxShape.circle,
                            border: Border.all(color: p.markerBorder),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            PhosphorIconsRegular.microphone,
                            size: 22,
                            color: p.markerInk,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: p.surface2,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: p.borderSubtle),
                          ),
                          child: Text(
                            '“I kept putting off my workout today.”',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: p.inkPrimary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '开启麦克风，和 ${c.settings.companionName} 实时聊',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Vela 需要麦克风听你说英语并实时回应。通话中随时可以一键静音或切回打字。',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '实时音频仅用于当前对话回复，不会在后台录音。',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 18),
                      VelaButton(
                        key: const ValueKey<String>('mic_pre_prompt_allow'),
                        label: '允许使用麦克风',
                        expand: true,
                        onPressed: () =>
                            Navigator.of(ctx).pop(_MicPrePromptDecision.allowMic),
                      ),
                      const SizedBox(height: 8),
                      VelaButton(
                        key: const ValueKey<String>('mic_pre_prompt_text'),
                        label: '先改用打字聊',
                        variant: VelaButtonVariant.secondary,
                        expand: true,
                        onPressed: () =>
                            Navigator.of(ctx).pop(_MicPrePromptDecision.useText),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (decision == _MicPrePromptDecision.allowMic) {
      try {
        await prefs.setBool(seenKey, true);
      } catch (_) {
        // Proceeding is still valid even if preference persistence fails.
      }
      return _MicPrePromptDecision.allowMic;
    }
    return decision ?? _MicPrePromptDecision.cancel;
  }

  Future<void> _handleSend([String? preset]) async {
    if (widget.controller.isFinalizingSession) return;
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

  void _openWordByText(String matchedWord) {
    final lower = matchedWord.trim().toLowerCase();
    final c = widget.controller;
    VocabItem? found;
    for (final item in c.vocab) {
      final w = item.word.trim().toLowerCase();
      final stem = w.endsWith('e') && w.length > 4
          ? w.substring(0, w.length - 1)
          : w;
      if (w == lower || lower.startsWith(stem)) {
        found = item;
        break;
      }
    }
    if (found != null) {
      _showDetail(found);
    }
  }

  void _openOverflowMenu(BuildContext context, VelaController c) {
    final p = context.vela;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
                decoration: BoxDecoration(
                  color: p.surface1,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: p.borderHighlight),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: p.borderHighlight,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '对话选项',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        c.isDemoMode
                            ? '文字演示'
                            : 'Gemini Live',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      _OverflowSheetRow(
                        icon: PhosphorIconsRegular.sparkle,
                        title: '地道表达',
                        trailing: c.polishCards.isNotEmpty
                            ? '${c.polishCards.length} 条'
                            : '查看',
                        onTap: () {
                          Navigator.of(ctx).pop();
                          showNativePolishDrawer(context, controller: c);
                        },
                      ),
                      const SizedBox(height: 8),
                      _OverflowSheetRow(
                        icon: PhosphorIconsRegular.terminalWindow,
                        title: '对话提示词',
                        trailing: '查看',
                        onTap: () {
                          Navigator.of(ctx).pop();
                          showActiveContextSheet(context, controller: c);
                        },
                      ),
                      const SizedBox(height: 8),
                      _OverflowSheetRow(
                        icon: c.settings.darkMode
                            ? PhosphorIconsRegular.sun
                            : PhosphorIconsRegular.moon,
                        title: c.settings.darkMode
                            ? '切换至浅色'
                            : '切换至深色',
                        trailing: c.settings.darkMode ? '白瓷' : '炭石',
                        onTap: () {
                          Navigator.of(ctx).pop();
                          c.toggleDarkMode();
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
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
        final isActive = c.isSessionActive;

        final latestTurn = c.latestTranscriptTurn;
        final prevTurn = c.previousTranscriptTurn;

        final saving = c.isFinalizingSession;
        final showComposer =
            !saving && (c.isTextInputMode || (isActive && c.isDemoMode));

        // Combine turn's highlighted vocab with activeTodayVocab so words glow in sea-glass marker
        final activeWordNames = c.activeTodayVocab
            .map((v) => v.word)
            .toList(growable: false);
        final highlightWords = <String>{
          if (latestTurn != null) ...latestTurn.highlightedVocab,
          ...activeWordNames,
        }.toList(growable: false);

        final expanded = isActive && _showTranscript;
        final pad = isDesktop ? 32.0 : 20.0;
        final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
        return PopScope(
          canPop: !expanded,
          onPopInvokedWithResult: (popped, _) {
            if (!popped && expanded) setState(() => _showTranscript = false);
          },
          child: SafeArea(
            child: Padding(
              padding: EdgeInsets.only(
                top: isDesktop ? 18 : 8,
                bottom: isDesktop ? 24 : (isActive ? 12 : 86),
              ),
              child: LayoutBuilder(
                builder: (context, viewport) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: pad),
                    child: _buildTopBar(context, c, p, isActive),
                  ),
                  Expanded(
                    child: LayoutBuilder(builder: (context, area) {
                      final height = isDesktop ? 276.0 : 248.0;
                      final tight = isActive && (area.maxHeight < height + 150 || keyboard);
                      final hideBoat = expanded || tight;
                      final idleTop = ((area.maxHeight - height) / 2).clamp(0.0, double.infinity);
                      final belowBoat = area.maxHeight - (idleTop + height);
                      final voicePillSpace =
                          MediaQuery.textScalerOf(context).scale(34.0).clamp(44.0, 72.0) + 12.0;
                      // Anchor captions near the old center line, leaving space for the dock.
                      final activeTop = (MediaQuery.sizeOf(context).height * .52 - height - 62)
                          .clamp(0.0, (area.maxHeight - height - 178).clamp(0.0, double.infinity));
                      final motion = VelaMotion.resolve(context, VelaMotion.gentle);
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          AnimatedPositioned(
                            top: isActive ? activeTop : idleTop,
                            left: 0,
                            right: 0,
                            duration: motion,
                            curve: Curves.easeOutCubic,
                            child: Offstage(
                              offstage: hideBoat,
                              child: TickerMode(
                                enabled: !hideBoat,
                                child: _StageVisibility(
                                  child: VelaSailboatStage(
                                    key: const ValueKey('vela_sailboat_stage'),
                                    orbState: c.orbState,
                                    amplitude: c.voiceLevel,
                                    isActiveSession: isActive,
                                    isDesktop: isDesktop,
                                    wordInfusedToken: _wordInfusedToken,
                                    statusLabel: isActive && !c.isDemoMode ? _rulerStatusLabel(c) : null,
                                    onTap: saving ? null : _handleSailTap,
                                    semanticLabel: saving
                                        ? '通话已结束'
                                        : isActive ? _rulerStatusLabel(c)
                                        : c.isDemoMode ? '设置语音' : '开始说话',
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (!isActive &&
                              c.isDemoMode &&
                              !hideBoat &&
                              belowBoat >= voicePillSpace)
                            Positioned(
                              top: idleTop + height + 8,
                              left: pad,
                              right: pad,
                              child: Center(
                                child: TactilePress(
                                  key: const ValueKey<String>(
                                    'talk_voice_status_pill',
                                  ),
                                  onTap: saving ? null : _handleSailTap,
                                  semanticLabel: '语音未配置，点按设置语音',
                                  excludeChildSemantics: true,
                                  borderRadius: BorderRadius.circular(
                                    VelaRadius.pill,
                                  ),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minHeight: 44,
                                    ),
                                    child: Center(
                                      widthFactor: 1,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 7,
                                        ),
                                        decoration: BoxDecoration(
                                          color: p.surface2,
                                          borderRadius: BorderRadius.circular(
                                            VelaRadius.pill,
                                          ),
                                          border: Border.all(
                                            color: p.borderSubtle,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Container(
                                              width: 7,
                                              height: 7,
                                              decoration: BoxDecoration(
                                                color: p.vermilion,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Flexible(
                                              child: Text(
                                                '语音未配置',
                                                maxLines: 1,
                                                softWrap: false,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontFamily: VelaFonts.sans,
                                                  fontFamilyFallback:
                                                      VelaFonts.cjkFallback,
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w500,
                                                  color: p.inkSecondary,
                                                ),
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
                          if (expanded)
                            Padding(
                              padding: EdgeInsets.symmetric(horizontal: pad),
                              child: _TranscriptPanel(
                                key: const ValueKey('fullscreen_transcript'),
                                controller: c,
                                onWordTap: _openWordByText,
                              ),
                            )
                          else if (isActive)
                            Positioned.fill(
                              top: tight ? 0 : activeTop + height,
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(begin: 0, end: 1),
                                duration: motion,
                                curve: const Interval(.4, 1, curve: Curves.easeOut),
                                builder: (_, value, child) => Opacity(opacity: value, child: child),
                                child: SingleChildScrollView(
                                  key: const ValueKey('live_captions'),
                                  padding: EdgeInsets.symmetric(horizontal: pad),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      if (c.isMicMuted && !c.isDemoMode)
                                        TextButton(
                                          key: const ValueKey('talk_mic_muted_banner'),
                                          onPressed: c.toggleMute,
                                          child: const Text('麦克风已静音 · 点此恢复'),
                                        ),
                                      _buildActiveEditorialTranscript(
                                        context, c, p,
                                        prevTurn: prevTurn,
                                        latestTurn: latestTurn,
                                        highlightWords: highlightWords,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    }),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: pad),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (c.micIssue != null)
                          _ErrorBanner(
                            message: c.micIssue!,
                            actionLabel: '重试麦克风',
                            onAction: () => c.setTextInputMode(false),
                          ),
                        if (c.lastError != null)
                          _ErrorBanner(
                            message: c.lastError!,
                            actionLabel: c.canReconnectLive ? '重新连接' : null,
                            onAction: c.canReconnectLive ? c.reconnectLiveSession : null,
                          ),
                        const SizedBox(height: 8),
                        if (showComposer) ...[
                          if (isActive)
                            _ComposerBar(
                              controller: _composerController,
                              focusNode: _composerFocusNode,
                              onSend: () => _handleSend(),
                              isSessionActive: true,
                            )
                          else ...[
                            if (c.isDemoMode &&
                                !keyboard &&
                                viewport.maxHeight >=
                                    (isDesktop ? 276.0 : 248.0) + 250.0) ...[
                              Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 520),
                                  child: _DemoStarterTray(
                                    hasProcrastinateVocab: c.vocab.any(
                                      (v) =>
                                          v.word.trim().toLowerCase() ==
                                          'procrastinate',
                                    ),
                                    onSelect: (phrase) => _handleSend(phrase),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                            Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 520),
                                child: _ComposerBar(
                                  controller: _composerController,
                                  focusNode: _composerFocusNode,
                                  onSend: () => _handleSend(),
                                  isSessionActive: false,
                                  onExitTextMode: () {
                                    _composerFocusNode.unfocus();
                                    c.setTextInputMode(false);
                                  },
                                ),
                              ),
                            ),
                          ],
                          if (isActive) const SizedBox(height: 10),
                        ],
                        if (isActive || !showComposer)
                          _buildActionDock(context, c, p, isActive),
                      ],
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
  }

  Widget _buildTopBar(BuildContext context, VelaController c, VelaPalette p, bool isActive) {
    if (!isActive) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final maxW = constraints.maxWidth;
          final textScale = MediaQuery.textScalerOf(context).scale(1.0);
          final leftMax = (maxW * 0.42).clamp(96.0, 180.0);
          final balanceWidth =
              textScale <= 1.15 ? (maxW - 310.0).clamp(0.0, 52.0) : 0.0;

          return Row(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: leftMax),
                child: TactilePress(
                  key: const ValueKey<String>('talk_words'),
                  onTap: _openTodayWords,
                  semanticLabel: '今日词单',
                  excludeChildSemantics: true,
                  borderRadius: BorderRadius.circular(VelaRadius.pill),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Center(
                      widthFactor: 1,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 38),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: p.surface1,
                          borderRadius: BorderRadius.circular(VelaRadius.pill),
                          border: Border.all(color: p.borderSubtle),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              PhosphorIconsRegular.bookOpenText,
                              size: 15,
                              color: p.inkSecondary,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                '今日词单',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: VelaFonts.sans,
                                  fontFamilyFallback: VelaFonts.cjkFallback,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: p.inkSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Center(
                  child: Container(
                    key: const ValueKey<String>('talk_identity_pill'),
                    padding: EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: c.isDemoMode ? 8 : 5,
                    ),
                    decoration: BoxDecoration(
                      color: p.surface1,
                      borderRadius: BorderRadius.circular(VelaRadius.pill),
                      border: Border.all(color: p.borderSubtle),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          c.settings.companionName,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: VelaFonts.sans,
                            fontFamilyFallback: VelaFonts.cjkFallback,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            height: 1.15,
                            color: p.inkPrimary,
                          ),
                        ),
                        if (!c.isDemoMode) ...[
                          const SizedBox(height: 2),
                          Text(
                            'Gemini Live',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: VelaTheme.mono(
                              color: p.inkMuted,
                              fontSize: 10,
                              height: 1.1,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (balanceWidth > 0) SizedBox(width: balanceWidth),
              VelaIconButton(
                key: const ValueKey('talk_more_menu'),
                icon: PhosphorIconsRegular.dotsThree,
                tooltip: '更多选项',
                size: 38,
                onPressed: () => _openOverflowMenu(context, c),
              ),
            ],
          );
        },
      );
    }

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                c.isDemoMode ? '文字演示' : c.settings.companionName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text(_formatTimer(c.sessionElapsed), style: VelaTheme.mono(color: p.inkMuted, fontSize: 11.5)),
            ],
          ),
        ),
        if (!c.isDemoMode || c.supportsVoiceReplay)
          VelaIconButton(
            key: const ValueKey('talk_speaker_toggle'),
            icon: c.isSpeakerMuted ? PhosphorIconsRegular.speakerSlash : PhosphorIconsRegular.speakerHigh,
            tooltip: c.isSpeakerMuted ? '打开声音' : '关闭声音',
            size: 38,
            active: c.isSpeakerMuted,
            activeColor: p.vermilion,
            onPressed: c.toggleSpeakerMute,
          ),
        VelaIconButton(
          key: const ValueKey('expand_transcript'),
          icon: _showTranscript ? PhosphorIconsRegular.arrowsIn : PhosphorIconsRegular.arrowsOut,
          tooltip: _showTranscript ? '收起全文' : '全屏字幕',
          size: 38,
          onPressed: () => setState(() => _showTranscript = !_showTranscript),
        ),
        VelaIconButton(
          key: const ValueKey('talk_more_menu'),
          icon: PhosphorIconsRegular.dotsThree,
          tooltip: '更多选项',
          size: 38,
          onPressed: () => _openOverflowMenu(context, c),
        ),
      ],
    );
  }

  void _openTodayWords() {
    final words = widget.controller.activeTodayVocab;
    VocabItem? selected;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (context, update) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SpecularGlass(
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('今日词单', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    if (words.isEmpty)
                      const Text('在词库里选择今天想用的词。')
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final word in words)
                            ChoiceChip(
                              key: ValueKey('idle_vocab_tag_${word.word}'),
                              label: Text(word.word),
                              selected: selected == word,
                              onSelected: (on) => update(() => selected = on ? word : null),
                            ),
                        ],
                      ),
                    if (selected != null) ...[
                      const SizedBox(height: 14),
                      _PrintedWordCard(
                        item: selected!,
                        onClose: () => update(() => selected = null),
                        onOpenDetail: () {
                          Navigator.pop(ctx);
                          _showDetail(selected!);
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  void _showDetail(VocabItem word) {
    showVocabDetailSheet(context, controller: widget.controller, item: word);
  }

  Widget _buildActiveEditorialTranscript(
    BuildContext context,
    VelaController c,
    VelaPalette p, {
    required TranscriptTurn? prevTurn,
    required TranscriptTurn? latestTurn,
    required List<String> highlightWords,
  }) {
    final canReplay =
        c.supportsVoiceReplay &&
        latestTurn != null &&
        !latestTurn.isUser &&
        latestTurn.text.trim().isNotEmpty;

    return Container(
      padding: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: p.borderSubtle, width: 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Dimmed previous turn for natural reading flow
          if (prevTurn != null) ...[
            Opacity(
              opacity: 0.56,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    prevTurn.isUser
                        ? 'YOU'
                        : c.settings.companionName.toUpperCase(),
                    style: VelaTheme.mono(
                      color: p.inkMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    prevTurn.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: p.inkSecondary,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Current Turn Header
          Row(
            children: [
              Text(
                latestTurn == null
                    ? c.settings.companionName.toUpperCase()
                    : (latestTurn.isUser
                        ? 'YOU'
                        : c.settings.companionName.toUpperCase()),
                style: VelaTheme.mono(
                  color: latestTurn != null && !latestTurn.isUser
                      ? p.inkPrimary
                      : p.inkMuted,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.85,
                ),
              ),
              const Spacer(),
            ],
          ),
          const SizedBox(height: 6),

          // Current Turn Unboxed Editorial Body
          if (latestTurn == null) ...[
            Text(
              c.isMicReady ? '可以说话了' : _rulerStatusLabel(c),
              style: TextStyle(
                fontFamily: VelaFonts.sans,
                fontFamilyFallback: VelaFonts.cjkFallback,
                fontSize: 19,
                fontWeight: FontWeight.w500,
                height: 1.45,
                color: p.inkSecondary,
              ),
            ),
            if (!c.isDemoMode && c.isMicReady && c.activeTodayVocab.isNotEmpty) ...[
              const SizedBox(height: 12),
              _ConnectedIcebreakerCard(word: c.activeTodayVocab.first),
            ],
          ] else if (!latestTurn.isUser && _hideAssistantCaptions)
            TactilePress(
              key: const ValueKey<String>('caption_blind_reveal'),
              onTap: () => setState(() => _hideAssistantCaptions = false),
              semanticLabel: '已隐藏搭子字幕，点击查看原句',
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: p.surface2,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.borderSubtle),
                ),
                child: Row(
                  children: [
                    Icon(
                      PhosphorIconsRegular.ear,
                      size: 16,
                      color: p.markerInk,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '点按显示这句字幕',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: p.inkSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (!latestTurn.isUser)
            LiquidStreamingText(
              text: latestTurn.text,
              turnId: latestTurn.id,
              isStreaming: latestTurn.isStreaming,
              accentColor: p.markerInk,
              highlightBackgroundColor: p.markerBg,
              highlightedWords: highlightWords,
              onHighlightTap: _openWordByText,
              maxLines: 7,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: VelaFonts.sans,
                fontFamilyFallback: VelaFonts.cjkFallback,
                fontSize: 19.5,
                fontWeight: FontWeight.w500,
                letterSpacing: -0.35,
                height: 1.46,
                color: p.inkPrimary,
              ),
            )
          else
            _HighlightedTranscriptText(
              text: latestTurn.text.isEmpty ? '…' : latestTurn.text,
              highlights: highlightWords,
              maxLines: 6,
              onWordTap: _openWordByText,
              style: TextStyle(
                fontFamily: VelaFonts.sans,
                fontFamilyFallback: VelaFonts.cjkFallback,
                fontSize: 19.5,
                fontWeight: FontWeight.w500,
                letterSpacing: -0.35,
                height: 1.46,
                color: p.inkPrimary,
              ),
            ),

          if (latestTurn != null && latestTurn.highlightedVocab.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: latestTurn.highlightedVocab.map((word) {
                return TactilePress(
                  onTap: () => _openWordByText(word),
                  semanticLabel: '查看命中词 $word',
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: p.markerBg,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: p.markerBorder),
                    ),
                    child: Text(
                      'HIT · $word',
                      style: VelaTheme.mono(
                        color: p.markerInk,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],

          // Inline tools stay with the current turn.
          const SizedBox(height: 14),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (latestTurn != null && !latestTurn.isUser)
                _InlineToolChip(
                  key: const ValueKey<String>('caption_blind_toggle'),
                  icon: _hideAssistantCaptions
                      ? PhosphorIconsRegular.eyeSlash
                      : PhosphorIconsRegular.eye,
                  label: _hideAssistantCaptions ? '显示字幕' : '盲听',
                  active: _hideAssistantCaptions,
                  semanticLabel: _hideAssistantCaptions ? '显示字幕' : '盲听隐藏字幕',
                  onTap: () => setState(
                    () => _hideAssistantCaptions = !_hideAssistantCaptions,
                  ),
                ),
              if (canReplay)
                _InlineToolChip(
                  key: const ValueKey<String>('caption_replay_voice'),
                  icon: PhosphorIconsRegular.speakerSimpleHigh,
                  label: '重听',
                  semanticLabel: 'Replay voice',
                  onTap: () => c.replayMessageVoice(latestTurn.text),
                ),
              _InlineToolChip(
                icon: PhosphorIconsRegular.translate,
                label: 'How to say?',
                emphasized: true,
                semanticLabel: 'How to say?',
                onTap: _openHowToSay,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActionDock(
    BuildContext context,
    VelaController c,
    VelaPalette p,
    bool isActive,
  ) {
    if (c.isFinalizingSession) {
      return Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: p.markerInk),
              ),
              const SizedBox(width: 12),
              const Flexible(child: Text('正在整理回顾…')),
            ],
          ),
        ),
      );
    }

    if (!isActive) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            decoration: BoxDecoration(
              color: p.surface1,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: p.borderSubtle),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: p.isDark ? 0.36 : 0.08,
                  ),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TactilePress(
                  key: const ValueKey<String>('talk_keyboard_toggle'),
                  onTap: () => _toggleIdleTextInputMode(c),
                  semanticLabel: '切换到打字',
                  toggled: c.isTextInputMode,
                  excludeChildSemantics: true,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 8,
                    ),
                    child: Text(
                      c.isDemoMode ? '打字开始文字演示…' : '点此打字开始…',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: VelaFonts.sans,
                        fontFamilyFallback: VelaFonts.cjkFallback,
                        fontSize: 14.5,
                        color: p.inkMuted,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: TactilePress(
                        onTap: _openHowToSay,
                        semanticLabel: 'How to say?',
                        excludeChildSemantics: true,
                        borderRadius: BorderRadius.circular(VelaRadius.pill),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 44),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: p.surface2,
                            borderRadius: BorderRadius.circular(
                              VelaRadius.pill,
                            ),
                            border: Border.all(color: p.borderSubtle),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                PhosphorIconsRegular.translate,
                                size: 15,
                                color: p.inkSecondary,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'How to say?',
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: VelaFonts.sans,
                                    fontFamilyFallback: VelaFonts.cjkFallback,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: p.inkSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: TactilePress(
                        key: const ValueKey<String>('talk_primary_cta'),
                        onTap: _handleSailTap,
                        semanticLabel: c.isDemoMode ? '设置语音' : '开始说话',
                        excludeChildSemantics: true,
                        borderRadius: BorderRadius.circular(VelaRadius.pill),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 44),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: p.ctaBackground,
                            borderRadius: BorderRadius.circular(
                              VelaRadius.pill,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                PhosphorIconsRegular.microphone,
                                size: 15,
                                color: p.ctaForeground,
                              ),
                              const SizedBox(width: 7),
                              Flexible(
                                child: Text(
                                  c.isDemoMode ? '设置语音' : '开始说话',
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: VelaFonts.sans,
                                    fontFamilyFallback: VelaFonts.cjkFallback,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.1,
                                    color: p.ctaForeground,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Only offer capture controls when this session can send audio.
    return Row(
      children: [
        if (!c.isDemoMode && !c.isTextInputMode) ...[
          _DockCircleButton(
            icon: c.isMicMuted
                ? PhosphorIconsRegular.microphoneSlash
                : PhosphorIconsRegular.microphone,
            tooltip: c.isMicMuted ? '取消静音' : '静音麦克风',
            active: c.isMicMuted,
            activeFill: p.vermilion,
            onPressed: c.toggleMute,
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: TactilePress(
            onTap: c.isFinalizingSession ? null : _handleEndSession,
            semanticLabel: 'End & Reflect',
            excludeChildSemantics: true,
            borderRadius: BorderRadius.circular(VelaRadius.pill),
            child: Container(
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              decoration: BoxDecoration(
                color: p.vermilionSoft,
                borderRadius: BorderRadius.circular(VelaRadius.pill),
                border: Border.all(
                  color: p.vermilion.withValues(alpha: 0.38),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (c.isFinalizingSession)
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(p.vermilion),
                      ),
                    )
                  else
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: p.vermilion,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  const SizedBox(width: 9),
                  Flexible(
                    child: Text(
                      '结束并复盘',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: VelaFonts.sans,
                        fontFamilyFallback: VelaFonts.cjkFallback,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: p.vermilion,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (!c.isDemoMode) ...[
          const SizedBox(width: 10),
          _DockCircleButton(
            icon: c.isTextInputMode ? PhosphorIconsRegular.microphone : PhosphorIconsRegular.keyboard,
            tooltip: c.isTextInputMode ? '切换到语音' : '切换到打字',
            active: c.isTextInputMode,
            activeFill: p.ctaBackground,
            activeForeground: p.ctaForeground,
            onPressed: () => c.setTextInputMode(!c.isTextInputMode),
          ),
        ],
      ],
    );
  }
}

/// A modal route can cover the stage while the tab remains selected.
/// Reuse its existing pause/resume path without rebuilding the whole screen.
class _StageVisibility extends StatelessWidget {
  const _StageVisibility({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TickerMode(
    enabled: ModalRoute.isCurrentOf(context) ?? true,
    child: child,
  );
}

class _DockCircleButton extends StatelessWidget {
  const _DockCircleButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
    this.activeFill,
    this.activeForeground,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool active;
  final Color? activeFill;
  final Color? activeForeground;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final fill = active ? (activeFill ?? p.surface2) : p.surface1;
    final fg = active
        ? (activeForeground ?? Colors.white)
        : p.inkSecondary;
    final border = active
        ? (activeFill ?? p.borderHighlight)
        : p.borderSubtle;

    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: TactilePress(
        onTap: onPressed,
        semanticLabel: tooltip,
        toggled: active,
        excludeChildSemantics: true,
        borderRadius: BorderRadius.circular(VelaRadius.pill),
        child: Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            color: fill,
            shape: BoxShape.circle,
            border: Border.all(color: border, width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: p.isDark ? 0.30 : 0.05),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 19, color: fg),
        ),
      ),
    );
  }
}

class _InlineToolChip extends StatelessWidget {
  const _InlineToolChip({
    super.key,
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
    this.active = false,
    this.emphasized = false,
  });

  final IconData icon;
  final String label;
  final String semanticLabel;
  final VoidCallback onTap;
  final bool active;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final bg = active
        ? p.ctaBackground
        : (emphasized ? p.surface1 : p.surface2);
    final fg = active
        ? p.ctaForeground
        : (emphasized ? p.inkPrimary : p.inkSecondary);
    final border = active
        ? p.ctaBackground
        : (emphasized ? p.borderHighlight : p.borderSubtle);

    return TactilePress(
      onTap: onTap,
      toggled: active,
      semanticLabel: semanticLabel,
      excludeChildSemantics: true,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        constraints: const BoxConstraints(minHeight: 34),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 5),
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontFamily: VelaFonts.sans,
                fontFamilyFallback: VelaFonts.cjkFallback,
                fontSize: 12,
                fontWeight: emphasized || active
                    ? FontWeight.w600
                    : FontWeight.w500,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrintedWordCard extends StatelessWidget {
  const _PrintedWordCard({
    required this.item,
    required this.onClose,
    required this.onOpenDetail,
  });

  final VocabItem item;
  final VoidCallback onClose;
  final VoidCallback onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 13),
      decoration: BoxDecoration(
        color: p.surface1,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.borderHighlight, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.isDark ? 0.45 : 0.09),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      item.word,
                      style: TextStyle(
                        fontFamily: VelaFonts.sans,
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                        color: p.inkPrimary,
                      ),
                    ),
                    if (item.phonetic.isNotEmpty)
                      Text(
                        item.phonetic,
                        style: VelaTheme.mono(
                          color: p.inkMuted,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              VelaIconButton(
                icon: PhosphorIconsRegular.x,
                tooltip: '关闭词卡',
                size: 30,
                onPressed: onClose,
              ),
            ],
          ),
          if (item.meaningZh.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              item.meaningZh,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: p.inkPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          if (item.exampleEn.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              '“${item.exampleEn}”',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 12.5,
                color: p.inkSecondary,
                height: 1.48,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.only(top: 10),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: p.borderSubtle)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: p.markerBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '今日词单 · ${item.status.labelZh}',
                    style: TextStyle(
                      fontFamily: VelaFonts.sans,
                      fontFamilyFallback: VelaFonts.cjkFallback,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: p.markerInk,
                    ),
                  ),
                ),
                const Spacer(),
                TactilePress(
                  onTap: onOpenDetail,
                  semanticLabel: '查看词条完整原句与记录',
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: p.ctaBackground,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '词条详情',
                      style: TextStyle(
                        fontFamily: VelaFonts.sans,
                        fontFamilyFallback: VelaFonts.cjkFallback,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: p.ctaForeground,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OverflowSheetRow extends StatelessWidget {
  const _OverflowSheetRow({
    required this.icon,
    required this.title,
    required this.trailing,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return TactilePress(
      onTap: onTap,
      semanticLabel: title,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: p.surface2,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.borderSubtle),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: p.inkPrimary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: p.inkPrimary,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: p.surface1,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: p.borderSubtle),
              ),
              child: Text(
                trailing,
                style: VelaTheme.mono(
                  color: p.inkPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TranscriptPanel extends StatelessWidget {
  const _TranscriptPanel({super.key, required this.controller, required this.onWordTap});

  final VelaController controller;
  final ValueChanged<String> onWordTap;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final count = controller.transcriptLength;
    if (count == 0) return const Center(child: Text('暂无记录'));
    // The latest turn stays at the bottom without copying an hour of captions
    // or automatically pulling someone away from earlier turns they are reading.
    return ListView.separated(
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: 16),
      itemCount: count,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final turn = controller.turnFromEnd(index);
        return Align(
          key: ValueKey(turn.id),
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
              color: turn.isUser ? p.markerBg : p.surface2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: turn.isUser ? p.markerBorder : p.borderSubtle,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  turn.isUser ? 'YOU' : controller.settings.companionName.toUpperCase(),
                  style: VelaTheme.mono(
                    color: turn.isUser ? p.markerInk : p.inkMuted,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                _HighlightedTranscriptText(
                  text: turn.text,
                  highlights: turn.highlightedVocab,
                  onWordTap: onWordTap,
                  style: Theme.of(context).textTheme.bodyMedium!
                      .copyWith(color: p.inkPrimary),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HighlightedTranscriptText extends StatefulWidget {
  const _HighlightedTranscriptText({
    required this.text,
    required this.highlights,
    required this.style,
    this.maxLines,
    this.onWordTap,
  });

  final String text;
  final List<String> highlights;
  final TextStyle style;
  final int? maxLines;
  final ValueChanged<String>? onWordTap;

  @override
  State<_HighlightedTranscriptText> createState() =>
      _HighlightedTranscriptTextState();
}

class _HighlightedTranscriptTextState
    extends State<_HighlightedTranscriptText> {
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];

  void _clearRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _clearRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _clearRecognizers();
    if (widget.highlights.isEmpty) {
      return Text(
        widget.text,
        style: widget.style,
        maxLines: widget.maxLines,
        overflow: widget.maxLines != null ? TextOverflow.ellipsis : null,
      );
    }

    final p = context.vela;
    final escaped = widget.highlights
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
        widget.text,
        style: widget.style,
        maxLines: widget.maxLines,
        overflow: widget.maxLines != null ? TextOverflow.ellipsis : null,
      );
    }

    final regex = RegExp('\\b($escaped)\\b', caseSensitive: false);
    final spans = <TextSpan>[];
    var start = 0;

    for (final match in regex.allMatches(widget.text)) {
      if (match.start > start) {
        spans.add(TextSpan(text: widget.text.substring(start, match.start)));
      }
      final matched = widget.text.substring(match.start, match.end);
      TapGestureRecognizer? recognizer;
      if (widget.onWordTap != null) {
        recognizer = TapGestureRecognizer()
          ..onTap = () => widget.onWordTap!(matched);
        _recognizers.add(recognizer);
      }
      spans.add(
        TextSpan(
          text: matched,
          recognizer: recognizer,
          style: widget.style.copyWith(
            color: p.markerInk,
            fontWeight: FontWeight.w600,
            background: Paint()
              ..color = p.markerBg
              ..style = PaintingStyle.fill,
          ),
        ),
      );
      start = match.end;
    }

    if (start < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(start)));
    }

    return Text.rich(
      TextSpan(style: widget.style, children: spans),
      maxLines: widget.maxLines,
      overflow: widget.maxLines != null
          ? TextOverflow.ellipsis
          : TextOverflow.clip,
    );
  }
}

class _ComposerBar extends StatelessWidget {
  const _ComposerBar({
    required this.controller,
    required this.onSend,
    required this.isSessionActive,
    this.focusNode,
    this.onExitTextMode,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final VoidCallback onSend;
  final bool isSessionActive;
  final VoidCallback? onExitTextMode;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      decoration: BoxDecoration(
        color: p.surface1,
        borderRadius: BorderRadius.circular(VelaRadius.pill),
        border: Border.all(color: p.borderHighlight, width: 1),
      ),
      child: Row(
        children: [
          if (onExitTextMode != null) ...[
            TactilePress(
              key: const ValueKey<String>('talk_exit_text_mode'),
              onTap: onExitTextMode,
              semanticLabel: '返回语音模式',
              borderRadius: BorderRadius.circular(VelaRadius.pill),
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: p.surface2,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  PhosphorIconsRegular.microphone,
                  size: 17,
                  color: p.inkPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: TextField(
              key: const ValueKey<String>('talk_composer_field'),
              controller: controller,
              focusNode: focusNode,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: p.inkPrimary,
              ),
              decoration: InputDecoration(
                hintText: isSessionActive ? '回复…' : '用中文或英文开个头…',
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          TactilePress(
            key: const ValueKey<String>('talk_send_button'),
            onTap: onSend,
            semanticLabel: 'Send message',
            borderRadius: BorderRadius.circular(VelaRadius.pill),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: p.ctaBackground,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                PhosphorIconsRegular.arrowUp,
                size: 17,
                color: p.ctaForeground,
              ),
            ),
          ),
        ],
      ),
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
          color: p.vermilionSoft,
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

enum _MicPrePromptDecision { allowMic, useText, cancel }

class _DemoStarterTray extends StatelessWidget {
  const _DemoStarterTray({
    required this.onSelect,
    required this.hasProcrastinateVocab,
  });

  final ValueChanged<String> onSelect;
  final bool hasProcrastinateVocab;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final starters = <(String, String)>[
      ('我最近一直把写报告拖到最后', '触发 put off'),
      (
        'I kept procrastinating on my trip plan.',
        hasProcrastinateVocab ? '命中词单' : '自然接话',
      ),
    ];
    return Container(
      key: const ValueKey<String>('demo_guided_starter_tray'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: p.surface1,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            hasProcrastinateVocab
                ? '文字演示 · 点一句体验「词单命中 + 复盘」闭环'
                : '文字演示 · 点一句体验「接话 + 复盘」闭环',
            style: VelaTheme.mono(
              color: p.markerInk,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < starters.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            TactilePress(
              key: ValueKey<String>('demo_guided_starter_$i'),
              onTap: () => onSelect(starters[i].$1),
              semanticLabel: '发送演示句：${starters[i].$1}',
              borderRadius: BorderRadius.circular(12),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: p.surface2,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.borderSubtle),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        starters[i].$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: p.inkPrimary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: p.markerBg,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: p.markerBorder),
                      ),
                      child: Text(
                        starters[i].$2,
                        style: VelaTheme.mono(
                          color: p.markerInk,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ConnectedIcebreakerCard extends StatelessWidget {
  const _ConnectedIcebreakerCard({required this.word});

  final VocabItem word;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final shortMeaning = word.meaningZh.trim().isEmpty
        ? ''
        : '（${word.meaningZh.split('；').first}）';
    return Container(
      key: const ValueKey<String>('talk_connected_icebreaker'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: p.surface1,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 7,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '开场灵感 · 今日词单',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: p.markerBg,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: p.markerBorder),
                ),
                child: Text(
                  word.word,
                  style: VelaTheme.mono(
                    color: p.markerInk,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            '试试顺口用上 ${word.word}$shortMeaning 聊聊今天的一件小事，开口后此提示自动收起。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: p.inkSecondary,
              fontSize: 13,
              height: 1.48,
            ),
          ),
        ],
      ),
    );
  }
}
