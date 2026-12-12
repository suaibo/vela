import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/vela_models.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import 'tactile_button.dart';

/// Outcome of the 3-step first-run onboarding flow.
enum VelaOnboardingOutcome {
  configuredVoice,
  tryDemo,
  skipped,
}

const String _kAiStudioKeyUrl = 'https://aistudio.google.com/apikey';

const Map<String, String> _kVoiceToneDescriptions = <String, String>{
  'Aoede': '温和清澈',
  'Zephyr': '轻快',
  'Puck': '明快活泼',
  'Kore': '沉静理性',
  'Fenrir': '低沉磁性',
  'Charon': '深邃平稳',
};

/// Launches Vela's 3-step first-run onboarding sheet:
/// 1. Speaking rhythm & correction preference
/// 2. Companion voice & name
/// 3. Low-friction Gemini API Key setup or 1-turn guided demo entry
Future<VelaOnboardingOutcome> showVelaOnboardingSheet(
  BuildContext context,
  VelaController controller,
) async {
  final result = await showModalBottomSheet<VelaOnboardingOutcome>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    requestFocus: false,
    sheetAnimationStyle: AnimationStyle(
      duration: VelaMotion.resolve(context, VelaMotion.normal),
      reverseDuration: VelaMotion.resolve(context, VelaMotion.fast),
    ),
    builder: (_) => RepaintBoundary(
      child: _VelaOnboardingSheet(controller: controller),
    ),
  );
  return result ?? VelaOnboardingOutcome.skipped;
}

/// Prompts once after a user first enables real Gemini Live voice while
/// curated seed items still exist locally, offering a clean slate without
/// deleting user-authored entries.
Future<bool> showSeedClearPromptIfNeeded(
  BuildContext context,
  VelaController controller,
) async {
  if (!controller.hasSeedData) return false;
  final p = context.vela;
  final shouldClear = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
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
                    const SizedBox(height: 16),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: p.markerBg,
                          shape: BoxShape.circle,
                          border: Border.all(color: p.markerBorder),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          PhosphorIconsRegular.check,
                          size: 18,
                          color: p.markerInk,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Gemini Live 语音已就绪',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '是否顺手清空预置的示例记忆、示例词条与示例进度，让 Vela 从你自己的第一通对话开始记起？',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.surface2,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.borderSubtle),
                      ),
                      child: Text(
                        '只清理预置示例内容；你自己新建的记忆、词条、真实通话记录和搭子偏好会全部保留。',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: p.inkSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    VelaButton(
                      key: const ValueKey<String>('seed_clear_confirm_btn'),
                      label: '清空示例，从空白开始（推荐）',
                      expand: true,
                      onPressed: () => Navigator.of(ctx).pop(true),
                    ),
                    const SizedBox(height: 8),
                    VelaButton(
                      key: const ValueKey<String>('seed_clear_keep_btn'),
                      label: '暂时保留示例',
                      variant: VelaButtonVariant.secondary,
                      expand: true,
                      onPressed: () => Navigator.of(ctx).pop(false),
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

  if (shouldClear == true) {
    await controller.clearSeedDataOnly();
    return true;
  }
  return false;
}

class _VelaOnboardingSheet extends StatefulWidget {
  const _VelaOnboardingSheet({required this.controller});

  final VelaController controller;

  @override
  State<_VelaOnboardingSheet> createState() => _VelaOnboardingSheetState();
}

class _VelaOnboardingSheetState extends State<_VelaOnboardingSheet> {
  int _step = 0; // 0: rhythm & correction, 1: voice & name, 2: key or demo
  late int _floorMinutes;
  late CorrectionStyle _correctionStyle;
  late String _voiceName;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _apiKeyCtrl;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _liveModelCtrl;
  bool _obscureApiKey = true;
  bool _advanced = false;
  bool _keyMissing = false;
  bool _testing = false;
  bool _saving = false;
  bool _urlCopied = false;
  String? _clipboardFeedback;
  ConnectionTestResult? _testResult;

  @override
  void initState() {
    super.initState();
    final s = widget.controller.settings;
    _floorMinutes = s.floorMinutes;
    _correctionStyle = s.correctionStyle;
    _voiceName = s.voiceName;
    _nameCtrl = TextEditingController(text: s.companionName);
    _apiKeyCtrl = TextEditingController(text: s.apiKey);
    _hostCtrl = TextEditingController(text: s.customHost);
    _liveModelCtrl = TextEditingController(text: s.liveModel);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _apiKeyCtrl.dispose();
    _hostCtrl.dispose();
    _liveModelCtrl.dispose();
    super.dispose();
  }

  Future<void> _pasteKeyFromClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (!mounted) return;
      if (text.isEmpty) {
        setState(() => _clipboardFeedback = '剪贴板为空，请先复制密钥');
        return;
      }
      setState(() {
        _apiKeyCtrl.text = text;
        _keyMissing = false;
        _clipboardFeedback = text.startsWith('AIza')
            ? '已粘贴剪贴板密钥'
            : '已粘贴剪贴板内容（请确认是否为 Gemini Key）';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _clipboardFeedback = '当前环境无法读取剪贴板，请手动粘贴');
    }
  }

  AppSettings _buildDraft({required bool enableLive}) {
    final s = widget.controller.settings;
    final companion = _nameCtrl.text.trim();
    return s.copyWith(
      floorMinutes: _floorMinutes,
      correctionStyle: _correctionStyle,
      voiceName: _voiceName,
      companionName: companion.isEmpty ? s.companionName : companion,
      preferDemoMode: !enableLive,
      apiKey: enableLive ? _apiKeyCtrl.text.trim() : s.apiKey,
      customHost: _hostCtrl.text.trim().isEmpty
          ? AppSettings.defaultHost
          : _hostCtrl.text.trim(),
      liveModel: _liveModelCtrl.text.trim().isEmpty
          ? AppSettings.defaultLiveModel
          : _liveModelCtrl.text.trim(),
    );
  }

  Future<void> _copyAiStudioUrl() async {
    try {
      await Clipboard.setData(const ClipboardData(text: _kAiStudioKeyUrl));
      if (!mounted) return;
      setState(() => _urlCopied = true);
    } catch (_) {
      // Ignore clipboard failures in headless environments.
    }
  }

  Future<void> _testConnection() async {
    final key = _apiKeyCtrl.text.trim();
    if (key.isEmpty) {
      setState(() => _keyMissing = true);
      return;
    }
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final res = await widget.controller.testApiConnection(
      overrideSettings: _buildDraft(enableLive: true),
    );
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testResult = res;
    });
  }

  Future<void> _saveVoiceSetup() async {
    if (_saving) return;
    final key = _apiKeyCtrl.text.trim();
    if (key.isEmpty) {
      setState(() => _keyMissing = true);
      return;
    }
    setState(() => _saving = true);
    final ok = await widget.controller.updateSettings(
      _buildDraft(enableLive: true),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      Navigator.of(context).pop(VelaOnboardingOutcome.configuredVoice);
    }
  }

  Future<void> _finishWithDemo() async {
    if (_saving) return;
    setState(() => _saving = true);
    await widget.controller.updateSettings(_buildDraft(enableLive: false));
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.of(context).pop(VelaOnboardingOutcome.tryDemo);
  }

  void _goToStep(int next) {
    setState(() => _step = next);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 16, 12, bottomInset + 12),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 520, maxHeight: maxHeight),
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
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
                        borderRadius: BorderRadius.circular(VelaRadius.pill),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _buildTopProgress(context, p),
                  const SizedBox(height: 14),
                  Flexible(
                    child: SingleChildScrollView(
                      child: switch (_step) {
                        0 => _buildStepOne(context, p),
                        1 => _buildStepTwo(context, p),
                        _ => _buildStepThree(context, p),
                      },
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildFooterActions(context, p),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopProgress(BuildContext context, VelaPalette p) {
    return Row(
      children: [
        if (_step > 0) ...[
          VelaIconButton(
            key: const ValueKey<String>('onboarding_back_btn'),
            icon: PhosphorIconsRegular.caretLeft,
            tooltip: '上一步',
            size: 34,
            onPressed: () => _goToStep(_step - 1),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(VelaRadius.pill),
            child: LinearProgressIndicator(
              value: (_step + 1) / 3,
              minHeight: 4,
              backgroundColor: p.surface2,
              valueColor: AlwaysStoppedAnimation<Color>(p.markerInk),
            ),
          ),
        ),
        const SizedBox(width: 10),
        TactilePress(
          key: const ValueKey<String>('onboarding_skip_btn'),
          onTap: () => Navigator.of(context).pop(VelaOnboardingOutcome.skipped),
          semanticLabel: '跳过引导',
          borderRadius: BorderRadius.circular(VelaRadius.pill),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  '跳过',
                  style: TextStyle(
                    fontFamily: VelaFonts.sans,
                    fontFamilyFallback: VelaFonts.cjkFallback,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: p.inkMuted,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStepOne(BuildContext context, VelaPalette p) {
    const goals = <(int, String)>[
      (2, '轻松热身'),
      (3, '推荐节奏'),
      (5, '完整畅聊'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'STEP 1 / 3',
          style: VelaTheme.mono(
            color: p.markerInk,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.7,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '初次使用 Vela',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 6),
        Text(
          'Vela 会记住你说过的事，并把你想练的词自然带进对话。先选一个轻松的开口节奏。',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 18),
        Text(
          '每日开口目标',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            color: p.inkSecondary,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: goals.map((entry) {
            final (mins, caption) = entry;
            final selected = _floorMinutes == mins;
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: mins == 5 ? 0 : 8),
                child: TactilePress(
                  key: ValueKey<String>('onboarding_goal_$mins'),
                  onTap: () => setState(() => _floorMinutes = mins),
                  selected: selected,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: selected ? p.markerBg : p.surface2,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: selected ? p.markerBorder : p.borderSubtle,
                      ),
                    ),
                    child: Column(
                      children: [
                        Text(
                          '$mins 分钟',
                          style: VelaTheme.mono(
                            color: selected ? p.markerInk : p.inkPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          caption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 18),
        Text(
          '卡壳或说错时怎么纠错',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            color: p.inkSecondary,
          ),
        ),
        const SizedBox(height: 10),
        ...CorrectionStyle.values.map((style) {
          final selected = style == _correctionStyle;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TactilePress(
              key: ValueKey<String>('onboarding_corr_${style.name}'),
              onTap: () => setState(() => _correctionStyle = style),
              selected: selected,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: selected ? p.markerBg : p.surface2,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: selected ? p.markerBorder : p.borderSubtle,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            style.labelZh,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(color: p.inkPrimary),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            style.descriptionZh,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: p.inkSecondary),
                          ),
                        ],
                      ),
                    ),
                    if (selected) ...[
                      const SizedBox(width: 8),
                      Text(
                        '已选',
                        style: VelaTheme.mono(
                          color: p.markerInk,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildStepTwo(BuildContext context, VelaPalette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'STEP 2 / 3',
          style: VelaTheme.mono(
            color: p.markerInk,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.7,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '选一位顺耳的英语搭子',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 6),
        Text(
          '之后随时可以在「设置」里换音色或调整亲和度。',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 8.0;
            final tileW = (constraints.maxWidth - gap) / 2;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: AppSettings.availableVoices.map((voice) {
                final selected = _voiceName == voice;
                final tone = _kVoiceToneDescriptions[voice] ?? '自然声线';
                return SizedBox(
                  width: tileW,
                  child: TactilePress(
                    key: ValueKey<String>('onboarding_voice_$voice'),
                    onTap: () => setState(() => _voiceName = voice),
                    selected: selected,
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: selected ? p.markerBg : p.surface2,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: selected ? p.markerBorder : p.borderSubtle,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  voice,
                                  style: Theme.of(context).textTheme.titleSmall
                                      ?.copyWith(color: p.inkPrimary),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  tone,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          if (selected)
                            Text(
                              '当前',
                              style: VelaTheme.mono(
                                color: p.markerInk,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey<String>('onboarding_companion_name'),
          controller: _nameCtrl,
          decoration: const InputDecoration(
            labelText: '搭子称呼',
            hintText: 'Vela',
          ),
        ),
      ],
    );
  }

  Widget _buildStepThree(BuildContext context, VelaPalette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'STEP 3 / 3',
          style: VelaTheme.mono(
            color: p.markerInk,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.7,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '连上 Gemini Live 语音',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 6),
        Text(
          '填自己的 Gemini API Key 直连实时语音；还没准备密钥也可以先试聊一轮文字演示。',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: p.surface2,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.borderSubtle),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '还没有密钥？去 Google AI Studio 获取',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: p.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _kAiStudioKeyUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VelaTheme.mono(color: p.inkMuted, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TactilePress(
                key: const ValueKey<String>('onboarding_copy_key_url'),
                onTap: _copyAiStudioUrl,
                semanticLabel: _urlCopied ? '已复制链接' : '复制链接',
                excludeChildSemantics: true,
                borderRadius: BorderRadius.circular(VelaRadius.pill),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Center(
                    widthFactor: 1,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: p.markerBg,
                        borderRadius: BorderRadius.circular(VelaRadius.pill),
                        border: Border.all(color: p.markerBorder),
                      ),
                      child: Text(
                        _urlCopied ? '已复制链接' : '复制链接',
                        style: TextStyle(
                          fontFamily: VelaFonts.sans,
                          fontFamilyFallback: VelaFonts.cjkFallback,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: p.markerInk,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TactilePress(
              key: const ValueKey<String>('onboarding_paste_clipboard_key'),
              onTap: _pasteKeyFromClipboard,
              semanticLabel: '从剪贴板粘贴密钥',
              excludeChildSemantics: true,
              borderRadius: BorderRadius.circular(VelaRadius.pill),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Center(
                  widthFactor: 1,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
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
                          PhosphorIconsRegular.clipboardText,
                          size: 14,
                          color: p.inkSecondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '从剪贴板粘贴密钥',
                          style: TextStyle(
                            fontFamily: VelaFonts.sans,
                            fontFamilyFallback: VelaFonts.cjkFallback,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: p.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (_clipboardFeedback != null)
              Text(
                _clipboardFeedback!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: p.markerInk,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey<String>('live_api_key'),
          controller: _apiKeyCtrl,
          onChanged: (_) {
            if (_keyMissing) setState(() => _keyMissing = false);
          },
          obscureText: _obscureApiKey,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: 'Gemini API Key',
            errorText: _keyMissing ? '请输入 Gemini API 密钥' : null,
            hintText: 'AIzaSy…',
            suffixIcon: IconButton(
              tooltip: _obscureApiKey ? '显示密钥' : '隐藏密钥',
              icon: Icon(
                _obscureApiKey
                    ? PhosphorIconsRegular.eye
                    : PhosphorIconsRegular.eyeSlash,
                size: 18,
              ),
              onPressed: () => setState(() => _obscureApiKey = !_obscureApiKey),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            TextButton.icon(
              onPressed: () => setState(() => _advanced = !_advanced),
              icon: Icon(_advanced ? Icons.expand_less : Icons.expand_more),
              label: const Text('主机与模型'),
            ),
            const Spacer(),
            TextButton.icon(
              key: const ValueKey<String>('onboarding_test_key_btn'),
              onPressed: _testing ? null : _testConnection,
              icon: _testing
                  ? SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: p.markerInk,
                      ),
                    )
                  : Icon(
                      PhosphorIconsRegular.plugsConnected,
                      size: 16,
                      color: p.markerInk,
                    ),
              label: Text(
                _testing ? '测试中…' : '测试文字接口',
                style: TextStyle(color: p.markerInk),
              ),
            ),
          ],
        ),
        if (_advanced) ...[
          const SizedBox(height: 6),
          TextField(
            controller: _hostCtrl,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'API 主机地址',
              hintText: AppSettings.defaultHost,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _liveModelCtrl,
            decoration: const InputDecoration(labelText: '语音模型'),
          ),
        ],
        if (_testResult != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: _testResult!.ok ? p.markerBg : p.vermilionSoft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _testResult!.ok
                    ? p.markerBorder
                    : p.vermilion.withValues(alpha: 0.4),
              ),
            ),
            child: Text(
              _testResult!.ok
                  ? '${_testResult!.message} (${_testResult!.latencyMs}ms) · 仅验证文字接口，语音通话将在开始后连接'
                  : '${_testResult!.message} (${_testResult!.latencyMs}ms)',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: p.inkPrimary,
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                PhosphorIconsRegular.lockSimple,
                size: 14,
                color: p.inkMuted,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '密钥仅保存在本机安全存储，直连你配置的 API 主机，不上传第三方服务器。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFooterActions(BuildContext context, VelaPalette p) {
    if (_step < 2) {
      return VelaButton(
        key: const ValueKey<String>('onboarding_next_btn'),
        label: '继续',
        expand: true,
        onPressed: () => _goToStep(_step + 1),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VelaButton(
          key: const ValueKey<String>('onboarding_save_voice_btn'),
          label: '保存并开启语音',
          loading: _saving,
          expand: true,
          onPressed: _saving ? null : _saveVoiceSetup,
        ),
        const SizedBox(height: 8),
        VelaButton(
          key: const ValueKey<String>('onboarding_try_demo_btn'),
          label: '暂不配置，先试聊 1 轮演示',
          variant: VelaButtonVariant.secondary,
          expand: true,
          onPressed: _saving ? null : _finishWithDemo,
        ),
      ],
    );
  }
}
