import 'dart:async';

import 'package:flutter/gestures.dart';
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
import '../widgets/vela_sailboat_stage.dart';
import '../widgets/vocab_detail_sheet.dart';

/// Hero page — Vela Talk Studio (V2 Editorial & Sculptural Craft).
/// Anchors the sculptural sailboat + real-time optical translucent mirror-river,
/// editorial scenario & active-word index, unboxed live transcript with sea-glass
/// highlighter strokes, precision 1px audio ruler, and tactile hardware controls.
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
  VocabItem? _inspectedWord;
  int _lastTurnCount = 0;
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
    _pulseSub?.cancel();
    _composerController.dispose();
    _transcriptScroll.dispose();
    super.dispose();
  }

  String _formatTimer(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _rulerStatusLabel(VelaController c) {
    return switch (c.orbState) {
      OrbState.idle => '',
      OrbState.connecting => '正在连接语音通道…',
      OrbState.listening => c.isMicMuted ? '麦克风已静音' : '正在收听…',
      OrbState.thinking => '共鸣与检索记忆…',
      OrbState.speaking => '${c.settings.companionName} 正在回应',
      OrbState.reconnecting => '无感续连中 (#${c.reconnectCount})',
    };
  }

  String _chineseDateSubline(DateTime now) {
    const weekdays = <String>['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    const months = <String>[
      '一月', '二月', '三月', '四月', '五月', '六月',
      '七月', '八月', '九月', '十月', '十一月', '十二月',
    ];
    return '${weekdays[(now.weekday - 1).clamp(0, 6)]} · ${months[(now.month - 1).clamp(0, 11)]}';
  }

  String _shortScenarioLabel(DemoScenario scenario) {
    return switch (scenario) {
      DemoScenario.postExamDebrief => '考后复盘',
      DemoScenario.dailyVent => '日常吐槽',
      DemoScenario.useTodaysWords => '用掉今日词',
      DemoScenario.casualSmallTalk => '随便聊聊',
      DemoScenario.roleplayAbroad => '海外搭话',
    };
  }

  ({String en, String zh}) _openingCopy(DemoScenario scenario, String name) {
    return switch (scenario) {
      DemoScenario.postExamDebrief => (
        en: 'Ready to unwind after the database exam?',
        zh: '不用准备稿子，像散步一样轻松聊三分钟就好。',
      ),
      DemoScenario.dailyVent => (
        en: 'Anything on your mind you want to get off your chest?',
        zh: '哪怕只是吐槽今天太困，也能顺便练两句地道英语。',
      ),
      DemoScenario.useTodaysWords => (
        en: 'Let’s weave today’s active words into a real chat.',
        zh: '不背孤立词卡，聊天的过程中自然递给你。',
      ),
      DemoScenario.casualSmallTalk => (
        en: 'Hey, I’m $name. What feels good to talk about tonight?',
        zh: '没有题纲，想到什么就聊什么。',
      ),
      DemoScenario.roleplayAbroad => (
        en: 'Welcome in! What can I get started for you today?',
        zh: '走进伦敦街角咖啡馆，随口点单、顺便和店员聊两句。',
      ),
    };
  }

  String _memoryCueLine(VelaController c) {
    if (c.activeDemoScenario == DemoScenario.useTodaysWords) {
      final count = c.activeTodayVocab.length;
      return count > 0 ? '今日 $count 个活跃词' : '在词库页挑几个今日目标词';
    }
    if (c.pinnedMemories.isNotEmpty) {
      return c.pinnedMemories.first.title;
    }
    return c.activeDemoScenario.subtitleZh;
  }

  Future<void> _handleSailTap() async {
    final c = widget.controller;
    if (c.isFinalizingSession) return;
    if (!c.isSessionActive) {
      await c.startSession();
    } else if (c.orbState == OrbState.speaking) {
      await c.interruptSpeaking();
    } else {
      c.toggleMute();
    }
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
    setState(() => _inspectedWord = null);
    final bundle = await widget.controller.endSession();
    if (!mounted || bundle == null) return;
    await showSessionReflectionSheet(
      context,
      controller: widget.controller,
      bundle: bundle,
    );
  }

  void _openHowToSay() {
    setState(() => _inspectedWord = null);
    showHowDoYouSaySheet(
      context,
      controller: widget.controller,
      onUsePhrase: (phrase) {
        _composerController.text = phrase;
        _handleSend(phrase);
      },
    );
  }

  void _toggleWordCard(VocabItem item) {
    setState(() {
      if (_inspectedWord?.word.toLowerCase() == item.word.toLowerCase()) {
        _inspectedWord = null;
      } else {
        _inspectedWord = item;
      }
    });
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
      _toggleWordCard(found);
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
                        '会话与工作台',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        c.isDemoMode
                            ? '当前为 Studio Demo 演示模式 · 本地流式体验'
                            : '当前为 Gemini Live 实时语音通道',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      _OverflowSheetRow(
                        icon: PhosphorIconsRegular.sparkle,
                        title: '地道表达润色卡',
                        subtitle: '查看本场或近期对话中沉淀的母语表达升级',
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
                        title: 'System Instruction 透明检视',
                        subtitle: '查看当前注入给搭子的长期记忆与活跃词库上下文',
                        trailing: '检查',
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
                            ? '切换至白瓷浅色（Porcelain）'
                            : '切换至炭石深色（Nocturne）',
                        subtitle: '帆船器物、光学水面与纸面墨色同步切换',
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

        final latestTurn = c.currentTranscript.isNotEmpty
            ? c.currentTranscript.last
            : null;
        final prevTurn = c.currentTranscript.length >= 2
            ? c.currentTranscript[c.currentTranscript.length - 2]
            : null;

        final saving = c.isFinalizingSession;
        final showScenarioStrip = !saving && (!isActive || c.isTextInputMode);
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

        return SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final horizontalPad = isDesktop ? 32.0 : 20.0;
              final topPad = isDesktop ? 18.0 : 8.0;
              // When active on mobile, bottom nav hides so dock sits comfortably near bottom
              final bottomPad = isDesktop ? 28.0 : (isActive ? 20.0 : 86.0);
              final minContentHeight =
                  (constraints.maxHeight - topPad - bottomPad).clamp(
                    0.0,
                    double.infinity,
                  );

              return SingleChildScrollView(
                padding: EdgeInsets.only(top: topPad, bottom: bottomPad),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: minContentHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 1. Minimal Architectural Top Bar + Optional Error Banner
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: horizontalPad,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildTopBar(context, c, p, isActive),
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
                      ),

                      // 2. Full-Bleed Constant-Height 3D Sailboat Stage + Editorial Content
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          VelaSailboatStage(
                            key: const ValueKey<String>('vela_sailboat_stage'),
                            orbState: c.orbState,
                            amplitude: c.voiceLevel,
                            isActiveSession: isActive,
                            isDesktop: isDesktop,
                            wordInfusedToken: _wordInfusedToken,
                            statusLabel: isActive ? _rulerStatusLabel(c) : null,
                            onTap: saving ? null : _handleSailTap,
                            semanticLabel: saving
                                ? '通话已结束'
                                : isActive
                                ? 'Vela 帆船主视觉，${_rulerStatusLabel(c)}'
                                : 'Vela 帆船主视觉，轻触开始说话',
                          ),

                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: horizontalPad,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Inline muted-mic reminder banner (tap to restore mic)
                                if (isActive && c.isMicMuted) ...[
                                  const SizedBox(height: 6),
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
                                          color: p.vermilionSoft,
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
                                              PhosphorIconsRegular
                                                  .microphoneSlash,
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

                                // Crisp Editorial Underline Scenario Tabs
                                AnimatedSize(
                                  duration: VelaMotion.resolve(
                                    context,
                                    VelaMotion.normal,
                                  ),
                                  curve: Curves.easeOutCubic,
                                  child: showScenarioStrip
                                      ? _buildScenarioUnderlineTabs(
                                          context,
                                          c,
                                          p,
                                        )
                                      : const SizedBox.shrink(),
                                ),

                                // IDLE Editorial Opening & Today's Words Index
                                if (!isActive && !saving)
                                  _buildIdleEditorialBlock(context, c, p),

                                // ACTIVE Unboxed Editorial Live Transcript
                                if (isActive)
                                  _buildActiveEditorialTranscript(
                                    context,
                                    c,
                                    p,
                                    prevTurn: prevTurn,
                                    latestTurn: latestTurn,
                                    highlightWords: highlightWords,
                                  ),

                                // Printed Tactile Word Card (inline popover when a word is tapped)
                                AnimatedSize(
                                  duration: VelaMotion.resolve(
                                    context,
                                    VelaMotion.normal,
                                  ),
                                  curve: Curves.easeOutCubic,
                                  child: _inspectedWord != null
                                      ? Padding(
                                          padding: const EdgeInsets.only(
                                            top: 12,
                                          ),
                                          child: _PrintedWordCard(
                                            item: _inspectedWord!,
                                            onClose: () => setState(
                                              () => _inspectedWord = null,
                                            ),
                                            onOpenDetail: () {
                                              final word = _inspectedWord!;
                                              setState(
                                                () => _inspectedWord = null,
                                              );
                                              showVocabDetailSheet(
                                                context,
                                                controller: c,
                                                item: word,
                                              );
                                            },
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),

                                // Optional Collapsible Full Multi-Turn Transcript Drawer
                                AnimatedSize(
                                  duration: VelaMotion.resolve(
                                    context,
                                    VelaMotion.normal,
                                  ),
                                  curve: Curves.easeOutCubic,
                                  child: _showTranscript
                                      ? Padding(
                                          padding: const EdgeInsets.only(
                                            top: 12,
                                          ),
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
                        ],
                      ),

                      // 3. Unified Bottom Tactile Action Dock
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPad,
                          16,
                          horizontalPad,
                          0,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (showComposer) ...[
                              _QuickStarterRow(
                                prompts: c.activeDemoScenario.suggestedPrompts,
                                onPick: (prompt) => _handleSend(prompt),
                              ),
                              const SizedBox(height: 8),
                              _ComposerBar(
                                controller: _composerController,
                                onSend: () => _handleSend(),
                                isSessionActive: isActive,
                                onExitTextMode: !isActive
                                    ? () => c.setTextInputMode(false)
                                    : null,
                              ),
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
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    VelaController c,
    VelaPalette p,
    bool isActive,
  ) {
    final now = DateTime.now();
    final dayNum = now.day.toString().padLeft(2, '0');
    final floorMet = c.todayProgress.floorMet;
    final streakLabel = floorMet || c.currentStreakDays > 0
        ? '${c.currentStreakDays} 天'
        : '${c.todayProgress.turnsCount}/3';

    return Row(
      children: [
        Expanded(
          child: isActive
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _shortScenarioLabel(c.activeDemoScenario),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontSize: 14.5,
                        color: p.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _formatTimer(c.sessionElapsed),
                      style: VelaTheme.mono(
                        color: p.inkMuted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      dayNum,
                      style: TextStyle(
                        fontFamily: VelaFonts.sans,
                        fontSize: 27,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -1.1,
                        height: 1.0,
                        color: p.inkPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            c.settings.companionName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: VelaFonts.sans,
                              fontFamilyFallback: VelaFonts.cjkFallback,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              height: 1.18,
                              color: p.inkPrimary,
                            ),
                          ),
                          Text(
                            _chineseDateSubline(now),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: VelaFonts.sans,
                              fontFamilyFallback: VelaFonts.cjkFallback,
                              fontSize: 11,
                              height: 1.18,
                              color: p.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(width: 8),
        if (!isActive) ...[
          Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              color: p.surface2,
              borderRadius: BorderRadius.circular(VelaRadius.pill),
              border: Border.all(color: p.borderSubtle),
            ),
            alignment: Alignment.center,
            child: Text(
              streakLabel,
              style: VelaTheme.mono(
                color: p.inkPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 2),
        ],
        if (isActive)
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
          activeColor: p.markerInk,
          onPressed: () => setState(() => _showTranscript = !_showTranscript),
        ),
        VelaIconButton(
          key: const ValueKey<String>('talk_more_menu'),
          icon: PhosphorIconsRegular.dotsThree,
          tooltip: '更多选项',
          size: 36,
          badgeCount: c.polishCards.length,
          onPressed: () => _openOverflowMenu(context, c),
        ),
      ],
    );
  }

  Widget _buildScenarioUnderlineTabs(
    BuildContext context,
    VelaController c,
    VelaPalette p,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: p.borderSubtle, width: 1),
        ),
      ),
      child: SingleChildScrollView(
        key: const ValueKey<String>('talk_scenario_strip'),
        scrollDirection: Axis.horizontal,
        child: Row(
          children: List<Widget>.generate(DemoScenario.values.length, (index) {
            final scenario = DemoScenario.values[index];
            final selected = c.activeDemoScenario == scenario;
            final label = _shortScenarioLabel(scenario);
            return Padding(
              padding: EdgeInsets.only(
                right: index < DemoScenario.values.length - 1 ? 18 : 0,
              ),
              child: TactilePress(
                onTap: () => c.selectDemoScenario(scenario),
                selected: selected,
                semanticLabel: '场景：$label',
                excludeChildSemantics: true,
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.only(top: 6, bottom: 10),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: selected ? p.inkPrimary : Colors.transparent,
                        width: 2,
                      ),
                    ),
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: TextStyle(
                      fontFamily: VelaFonts.sans,
                      fontFamilyFallback: VelaFonts.cjkFallback,
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? p.inkPrimary : p.inkMuted,
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildIdleEditorialBlock(
    BuildContext context,
    VelaController c,
    VelaPalette p,
  ) {
    final copy = _openingCopy(c.activeDemoScenario, c.settings.companionName);
    final activeWords = c.activeTodayVocab;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _memoryCueLine(c),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: p.inkMuted,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          copy.en,
          style: TextStyle(
            fontFamily: VelaFonts.sans,
            fontFamilyFallback: VelaFonts.cjkFallback,
            fontSize: 22.5,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.55,
            height: 1.25,
            color: p.inkPrimary,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          copy.zh,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontSize: 13,
            color: p.inkSecondary,
            height: 1.5,
          ),
        ),
        if (activeWords.isNotEmpty) ...[
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(top: 12),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: p.borderSubtle, width: 1),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '今日融入词',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: p.inkMuted,
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: List<Widget>.generate(activeWords.length, (i) {
                      final item = activeWords[i];
                      final selected =
                          _inspectedWord?.word.toLowerCase() ==
                          item.word.toLowerCase();
                      return Padding(
                        padding: EdgeInsets.only(
                          right: i < activeWords.length - 1 ? 6 : 0,
                        ),
                        child: TactilePress(
                          key: ValueKey<String>('idle_vocab_tag_${item.word}'),
                          onTap: () => _toggleWordCard(item),
                          selected: selected,
                          semanticLabel: '查看今日词 ${item.word}',
                          excludeChildSemantics: true,
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: selected ? p.markerBg : p.surface2,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color:
                                    selected ? p.markerBorder : p.borderSubtle,
                              ),
                            ),
                            child: Text(
                              item.word,
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontFamily: VelaFonts.sans,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: selected ? p.markerInk : p.inkPrimary,
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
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
          if (latestTurn == null)
            Text(
              '准备好了，直接开口聊英语吧…',
              style: TextStyle(
                fontFamily: VelaFonts.sans,
                fontFamilyFallback: VelaFonts.cjkFallback,
                fontSize: 19,
                fontWeight: FontWeight.w500,
                height: 1.45,
                color: p.inkSecondary,
              ),
            )
          else if (!latestTurn.isUser && _hideAssistantCaptions)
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
          else if (!latestTurn.isUser)
            LiquidStreamingText(
              text: latestTurn.text,
              turnId: latestTurn.id,
              isStreaming: latestTurn.isStreaming,
              accentColor: p.markerInk,
              highlightBackgroundColor: p.markerBg,
              highlightedWords: highlightWords,
              onHighlightTap: _openWordByText,
              maxLines: _showTranscript ? null : 7,
              overflow: _showTranscript
                  ? TextOverflow.clip
                  : TextOverflow.ellipsis,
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
              maxLines: _showTranscript ? null : 6,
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

          // Inline Tool Strip (Blind Listening, Replay Voice, Turn Count, How to Say?)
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
              if (c.currentTranscript.isNotEmpty)
                _InlineToolChip(
                  icon: _showTranscript
                      ? PhosphorIconsRegular.caretUp
                      : PhosphorIconsRegular.caretDown,
                  label: _showTranscript
                      ? '收起记录'
                      : '${c.currentTranscript.length} 条记录',
                  active: _showTranscript,
                  semanticLabel: _showTranscript ? '收起对话记录' : '展开对话记录',
                  onTap: () =>
                      setState(() => _showTranscript = !_showTranscript),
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
    final isWide = MediaQuery.sizeOf(context).width >= 520;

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
              const Flexible(child: Text('通话已结束，正在整理回顾…')),
            ],
          ),
        ),
      );
    }

    if (!isActive) {
      return Row(
        children: [
          if (isWide)
            TactilePress(
              onTap: _openHowToSay,
              semanticLabel: 'How to say?',
              excludeChildSemantics: true,
              borderRadius: BorderRadius.circular(VelaRadius.pill),
              child: Container(
                height: 50,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: p.surface1,
                  borderRadius: BorderRadius.circular(VelaRadius.pill),
                  border: Border.all(color: p.borderSubtle),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      PhosphorIconsRegular.translate,
                      size: 17,
                      color: p.inkSecondary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'How to say?',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontFamily: VelaFonts.sans,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: p.inkPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            _DockCircleButton(
              icon: PhosphorIconsRegular.translate,
              tooltip: 'How to say?',
              onPressed: _openHowToSay,
            ),
          const SizedBox(width: 10),
          Expanded(
            child: TactilePress(
              key: const ValueKey<String>('talk_primary_cta'),
              onTap: () => c.startSession(),
              semanticLabel: 'Start Talking',
              excludeChildSemantics: true,
              borderRadius: BorderRadius.circular(VelaRadius.pill),
              child: Container(
                height: 52,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                decoration: BoxDecoration(
                  color: p.ctaBackground,
                  borderRadius: BorderRadius.circular(VelaRadius.pill),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: p.isDark ? 0.42 : 0.16,
                      ),
                      blurRadius: 18,
                      offset: const Offset(0, 7),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: p.vermilion,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        '开始说话',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: VelaFonts.sans,
                          fontFamilyFallback: VelaFonts.cjkFallback,
                          fontSize: 15,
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
          const SizedBox(width: 10),
          _DockCircleButton(
            key: const ValueKey<String>('talk_keyboard_toggle'),
            icon: PhosphorIconsRegular.keyboard,
            tooltip: '切换静默文字模式',
            active: c.isTextInputMode,
            onPressed: () => c.setTextInputMode(!c.isTextInputMode),
          ),
        ],
      );
    }

    // Active Call 3-Control Dock: [Mic] [■ End & Reflect] [Keyboard]
    return Row(
      children: [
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
        const SizedBox(width: 10),
        _DockCircleButton(
          icon: PhosphorIconsRegular.keyboard,
          tooltip: '切换静默文字模式',
          active: c.isTextInputMode,
          activeFill: p.ctaBackground,
          activeForeground: p.ctaForeground,
          onPressed: () => c.setTextInputMode(!c.isTextInputMode),
        ),
      ],
    );
  }
}

class _DockCircleButton extends StatelessWidget {
  const _DockCircleButton({
    super.key,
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
                    '今日活跃词 · ${item.status.labelZh}',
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
    required this.subtitle,
    required this.trailing,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: p.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: p.inkMuted,
                    ),
                  ),
                ],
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
                            turn.isUser ? 'YOU' : companionName.toUpperCase(),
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
            padding: EdgeInsets.only(right: index < prompts.length - 1 ? 7 : 0),
            child: TactilePress(
              key: ValueKey<String>('quick_starter_$index'),
              onTap: () => onPick(prompt),
              borderRadius: BorderRadius.circular(9),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: p.surface1,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: p.borderSubtle),
                ),
                child: Text(
                  prompt,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: p.inkSecondary,
                    fontWeight: FontWeight.w500,
                  ),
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
    this.onExitTextMode,
  });

  final TextEditingController controller;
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
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: p.inkPrimary,
              ),
              decoration: InputDecoration(
                hintText: isSessionActive ? '用英语回复…' : '打字输入英文或中文开始聊…',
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
