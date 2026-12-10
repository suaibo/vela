import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/vela_models.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import '../widgets/specular_glass.dart';
import '../widgets/tactile_button.dart';
import '../widgets/vela_lottie_orb.dart';

/// Page 4 — Studio Settings, Gemini Live Proxy Configuration & AE Motion Lab.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.controller,
  });

  final VelaController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _PersonalServiceDialog extends StatefulWidget {
  const _PersonalServiceDialog({required this.controller});
  final VelaController controller;

  @override
  State<_PersonalServiceDialog> createState() => _PersonalServiceDialogState();
}

class _PersonalServiceDialogState extends State<_PersonalServiceDialog> {
  late final url = TextEditingController(text: widget.controller.personalServiceUrl);
  final token = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    url.dispose();
    token.dispose();
    super.dispose();
  }

  Future<void> save({bool clear = false}) async {
    setState(() { busy = true; error = null; });
    try {
      await widget.controller.configurePersonalService(url: clear ? null : url.text, token: clear ? '' : token.text);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = clear ? '清除失败，请在通话结束后重试。'
              : '连接失败。请核对服务地址、访问令牌和主机状态，并在通话结束后重试。';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('个人记忆服务'),
    content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: url, enabled: !busy, keyboardType: TextInputType.url,
          decoration: const InputDecoration(labelText: '服务地址')),
      TextField(controller: token, enabled: !busy, obscureText: true, autocorrect: false,
          enableSuggestions: false, decoration: const InputDecoration(labelText: '个人服务访问令牌')),
      if (error != null) Text(error!),
    ])),
    actions: [
      TextButton(onPressed: busy ? null : () => save(clear: true), child: const Text('清除此设备连接')),
      TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: const Text('取消')),
      FilledButton(onPressed: busy ? null : () => save(), child: Text(busy ? '处理中…' : '验证并保存')),
    ],
  );
}

class _SettingsScreenState extends State<SettingsScreen>
    with SingleTickerProviderStateMixin {
  late final TextEditingController _apiKeyCtrl;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _liveModelCtrl;
  late final TextEditingController _restModelCtrl;
  late final TextEditingController _nameCtrl;

  bool _obscureApiKey = true;
  bool _testingConnection = false;
  ConnectionTestResult? _testResult;

  // AE Motion Lab state
  late final AnimationController _labController;
  int _selectedMotionIndex = 0;
  double _playbackSpeed = 1.0;
  bool _isLabPlaying = true;
  Duration _activeBaseDuration = const Duration(milliseconds: 2400);

  static const List<String> _liveModelPresets = <String>[
    'gemini-2.5-flash-native-audio-preview-12-2025',
    'gemini-2.0-flash-live-001',
  ];

  @override
  void initState() {
    super.initState();
    final s = widget.controller.settings;
    _apiKeyCtrl = TextEditingController(text: s.apiKey);
    _hostCtrl = TextEditingController(text: s.customHost);
    _liveModelCtrl = TextEditingController(text: s.liveModel);
    _restModelCtrl = TextEditingController(text: s.restModel);
    _nameCtrl = TextEditingController(text: s.companionName);

    _labController = AnimationController(
      vsync: this,
      duration: _activeBaseDuration,
    )..repeat();
  }

  @override
  void dispose() {
    _labController.dispose();
    _apiKeyCtrl.dispose();
    _hostCtrl.dispose();
    _liveModelCtrl.dispose();
    _restModelCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  AppSettings _buildDraftSettings() {
    final s = widget.controller.settings;
    return s.copyWith(
      apiKey: _apiKeyCtrl.text.trim(),
      customHost: _hostCtrl.text.trim().isEmpty
          ? AppSettings.defaultHost
          : _hostCtrl.text.trim(),
      liveModel: _liveModelCtrl.text.trim().isEmpty
          ? AppSettings.defaultLiveModel
          : _liveModelCtrl.text.trim(),
      restModel: _restModelCtrl.text.trim().isEmpty
          ? AppSettings.defaultRestModel
          : _restModelCtrl.text.trim(),
      companionName: _nameCtrl.text.trim().isEmpty
          ? 'Vela'
          : _nameCtrl.text.trim(),
    );
  }

  Future<void> _saveConnectionFields({bool showToast = true}) async {
    final next = _buildDraftSettings();
    final saved = await widget.controller.updateSettings(next);
    if ((showToast || !saved) && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(saved ? '已保存' : widget.controller.settingsError ?? '正在保存其他设置，请稍后重试。'),
          duration: Duration(milliseconds: saved ? 1200 : 3000),
        ),
      );
    }
  }

  Future<void> _runConnectionTest() async {
    final draft = _buildDraftSettings();
    final saved = await widget.controller.updateSettings(draft);
    if (!mounted) return;
    if (!saved) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(widget.controller.settingsError ?? '正在保存其他设置，请稍后重试。'),
      ));
      return;
    }
    setState(() {
      _testingConnection = true;
      _testResult = null;
    });
    final res = await widget.controller.testApiConnection(
      overrideSettings: draft,
    );
    if (!mounted) return;
    setState(() {
      _testingConnection = false;
      _testResult = res;
    });
  }

  void _applyLabTiming() {
    final scaledMs = (_activeBaseDuration.inMilliseconds / _playbackSpeed)
        .round()
        .clamp(250, 20000);
    final currentProgress = _labController.value;
    _labController.duration = Duration(milliseconds: scaledMs);
    if (_isLabPlaying) {
      _labController.forward(from: currentProgress).whenComplete(() {
        if (mounted && _isLabPlaying) {
          _labController.repeat();
        }
      });
    }
  }

  void _selectMotion(int index) {
    if (_selectedMotionIndex == index) return;
    setState(() => _selectedMotionIndex = index);
    _labController.reset();
    if (_isLabPlaying) {
      _labController.repeat();
    }
  }

  void _setLabSpeed(double speed) {
    setState(() => _playbackSpeed = speed);
    _applyLabTiming();
  }

  void _toggleLabPlay() {
    setState(() => _isLabPlaying = !_isLabPlaying);
    if (_isLabPlaying) {
      _labController.repeat();
    } else {
      _labController.stop();
    }
  }

  Future<void> _confirmResetSeed() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重置示例数据？'),
        content: const Text('将记忆、词库与打卡恢复为初始示例，保留 API 配置。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认重置'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.resetAllDataToSeed();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已重置')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final s = c.settings;
        final p = context.vela;
        final width = MediaQuery.sizeOf(context).width;
        final isDesktop = width >= 768;

        return SafeArea(
          bottom: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              isDesktop ? 32 : 18,
              isDesktop ? 26 : 16,
              isDesktop ? 32 : 18,
              isDesktop ? 44 : 124,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Page Editorial Header
                Text(
                  'Studio',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 18),

                // Section 1: Gemini Live & Proxy Config
                if (c.settingsError != null) Text(c.settingsError!),
                _buildConnectionCard(context, c, s, p),
                const SizedBox(height: 18),
                if (c.supportsServiceSettings) ...[
                  TactilePress(
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (_) => _PersonalServiceDialog(controller: c),
                    ),
                    child: VelaSurfaceCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 16,
                      ),
                      borderRadius: VelaRadius.module,
                      borderColor: c.personalServiceUrl.isNotEmpty
                          ? p.jade.withValues(alpha: 0.35)
                          : p.borderSubtle,
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: c.personalServiceUrl.isNotEmpty
                                  ? p.jade.withValues(alpha: 0.14)
                                  : p.surface2,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: c.personalServiceUrl.isNotEmpty
                                    ? p.jade.withValues(alpha: 0.4)
                                    : p.borderSubtle,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              PhosphorIconsRegular.cloudCheck,
                              size: 19,
                              color: c.personalServiceUrl.isNotEmpty
                                  ? p.jade
                                  : p.inkMuted,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      '个人记忆服务',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.personalServiceUrl.isNotEmpty
                                            ? p.jade.withValues(alpha: 0.14)
                                            : p.surface2,
                                        borderRadius: BorderRadius.circular(
                                          VelaRadius.pill,
                                        ),
                                      ),
                                      child: Text(
                                        c.personalServiceUrl.isNotEmpty
                                            ? '已连接'
                                            : '未连接',
                                        style: VelaTheme.mono(
                                          color: c.personalServiceUrl.isNotEmpty
                                              ? p.jade
                                              : p.inkMuted,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  c.personalServiceUrl.isEmpty
                                      ? '连接 Windows 主机同步个人记忆、词单与复习'
                                      : c.personalServiceUrl,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(color: p.inkSecondary),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            PhosphorIconsRegular.caretRight,
                            size: 18,
                            color: p.inkMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                ],

                // Section 2: Companion Persona & Editorial Theme
                _buildPersonaAndThemeCard(context, c, s, p),
                const SizedBox(height: 18),

                // Section 3: AE Motion Lab
                _buildMotionLabCard(context, p, isDesktop),
                const SizedBox(height: 18),

                // Section 4: Storage Telemetry & Reset
                VelaSurfaceCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  borderRadius: VelaRadius.module,
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '本地存储',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            c.storageBackendLabel,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(color: p.inkPrimary),
                          ),
                        ],
                      ),
                      VelaButton(
                        label: 'Reset Demo Data',
                        icon: PhosphorIconsRegular.arrowsClockwise,
                        variant: VelaButtonVariant.ghost,
                        compact: true,
                        onPressed: _confirmResetSeed,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildConnectionCard(
    BuildContext context,
    VelaController c,
    AppSettings s,
    VelaPalette p,
  ) {
    final handle = c.sessionResumptionHandle;
    final maskedHandle = handle == null
        ? 'Not issued yet'
        : (handle.length > 18
              ? '${handle.substring(0, 10)}…${handle.substring(handle.length - 6)}'
              : handle);

    return VelaSurfaceCard(
      padding: const EdgeInsets.all(20),
      borderColor: p.borderHighlight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    PhosphorIconsRegular.broadcast,
                    size: 18,
                    color: p.accent,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Gemini Live',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 3.5,
                ),
                decoration: BoxDecoration(
                  color: c.isDemoMode
                      ? p.cyan.withValues(alpha: 0.14)
                      : p.jade.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(VelaRadius.pill),
                ),
                child: Text(
                  c.isDemoMode ? 'DEMO ACTIVE' : 'LIVE READY',
                  style: VelaTheme.mono(
                    color: c.isDemoMode ? p.cyan : p.jade,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Demo vs Live Mode Switcher
          Row(
            children: [
              Expanded(
                child: _ModeOptionTile(
                  title: 'Studio Demo',
                  subtitle: '离线体验',
                  selected: s.preferDemoMode,
                  onTap: () => c.updateSettings(s.copyWith(preferDemoMode: true)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ModeOptionTile(
                  title: 'Gemini Live API',
                  subtitle: '实时语音',
                  selected: !s.preferDemoMode,
                  onTap: () =>
                      c.updateSettings(s.copyWith(preferDemoMode: false)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // API Key
          TextField(
            controller: _apiKeyCtrl,
            obscureText: _obscureApiKey,
            onSubmitted: (_) => _saveConnectionFields(),
            decoration: InputDecoration(
              labelText: 'Gemini API Key',
              hintText: 'AIzaSy...',
              suffixIcon: IconButton(
                tooltip: _obscureApiKey ? '显示 API Key' : '隐藏 API Key',
                onPressed: () =>
                    setState(() => _obscureApiKey = !_obscureApiKey),
                icon: Icon(
                  _obscureApiKey
                      ? PhosphorIconsRegular.eye
                      : PhosphorIconsRegular.eyeSlash,
                  size: 18,
                  color: p.inkMuted,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Custom Host / Reverse Proxy
          TextField(
            controller: _hostCtrl,
            onSubmitted: (_) => _saveConnectionFields(),
            decoration: const InputDecoration(
              labelText: 'API Host',
              hintText: 'generativelanguage.googleapis.com',
              helperText: '可填反代域名或 host:port',
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: 8),

          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: s.useTls,
            onChanged: (v) => c.updateSettings(s.copyWith(useTls: v)),
            title: Text(
              'TLS 加密',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            subtitle: const Text('连接远程 API 时须开启，本机回环地址可关闭。'),
          ),
          const SizedBox(height: 10),

          // Live Model quick chips + field
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _liveModelPresets.map((preset) {
              final active = _liveModelCtrl.text.trim() == preset;
              return TactilePress(
                onTap: () {
                  _liveModelCtrl.text = preset;
                  _saveConnectionFields(showToast: false);
                  setState(() {});
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: active ? p.accentSoft : p.surface2,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: active
                          ? p.accent.withValues(alpha: 0.6)
                          : p.borderSubtle,
                    ),
                  ),
                  child: Text(
                    preset,
                    softWrap: true,
                    style: VelaTheme.mono(
                      color: active ? p.inkPrimary : p.inkSecondary,
                      fontSize: 10.5,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _liveModelCtrl,
            onSubmitted: (_) => _saveConnectionFields(),
            decoration: const InputDecoration(
              labelText: 'Live 模型',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _restModelCtrl,
            onSubmitted: (_) => _saveConnectionFields(),
            decoration: const InputDecoration(
              labelText: 'REST 模型',
            ),
          ),
          const SizedBox(height: 14),

          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              VelaButton(
                label: 'Save Config',
                icon: PhosphorIconsRegular.check,
                variant: VelaButtonVariant.secondary,
                compact: true,
                onPressed: _saveConnectionFields,
              ),
              VelaButton(
                label: 'Test Connection',
                icon: PhosphorIconsRegular.wifiHigh,
                variant: VelaButtonVariant.primary,
                compact: true,
                loading: _testingConnection,
                onPressed: _runConnectionTest,
              ),
            ],
          ),

          if (_testResult != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: (_testResult!.ok ? p.jade : p.vermilion)
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(VelaRadius.module),
                border: Border.all(
                  color: (_testResult!.ok ? p.jade : p.vermilion)
                      .withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    _testResult!.ok
                        ? PhosphorIconsRegular.checkCircle
                        : PhosphorIconsRegular.warningCircle,
                    size: 17,
                    color: _testResult!.ok ? p.jade : p.vermilion,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _testResult!.message,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: p.inkPrimary,
                                fontWeight: FontWeight.w500,
                              ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${_testResult!.latencyMs}ms · ${_testResult!.endpoint}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: VelaTheme.mono(
                            color: p.inkSecondary,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],

          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Divider(),
          ),

          // Continuous Session Controls
          Text(
            '长会话',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: s.enableContextCompression,
            onChanged: (v) =>
                c.updateSettings(s.copyWith(enableContextCompression: v)),
            title: Text(
              '上下文压缩',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            subtitle: Text(
              '突破 15 分钟上限',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: s.enableSessionResumption,
            onChanged: (v) =>
                c.updateSettings(s.copyWith(enableSessionResumption: v)),
            title: Text(
              '断线自动续连',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            subtitle: Text(
              '后台凭 Handle 接续',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: p.surface2,
              borderRadius: BorderRadius.circular(VelaRadius.module),
              border: Border.all(color: p.borderSubtle),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'RESUMPTION HANDLE',
                        style: VelaTheme.mono(
                          color: p.inkMuted,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        maskedHandle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VelaTheme.mono(
                          color: handle != null ? p.cyan : p.inkSecondary,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                VelaButton(
                  label: 'Clear',
                  variant: VelaButtonVariant.ghost,
                  compact: true,
                  onPressed: handle == null
                      ? null
                      : () => c.clearSessionResumptionHandle(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPersonaAndThemeCard(
    BuildContext context,
    VelaController c,
    AppSettings s,
    VelaPalette p,
  ) {
    return VelaSurfaceCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(PhosphorIconsRegular.sliders, size: 18, color: p.cyan),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '伙伴与主题',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Companion Name
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _nameCtrl,
                  onSubmitted: (_) => _saveConnectionFields(showToast: false),
                  decoration: const InputDecoration(
                    labelText: '伙伴名称',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              VelaButton(
                label: 'Apply',
                variant: VelaButtonVariant.secondary,
                compact: true,
                onPressed: () => _saveConnectionFields(),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Voice Selector Pills
          Text(
            '音色',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: AppSettings.availableVoices.map((voice) {
              final selected = s.voiceName == voice;
              return TactilePress(
                onTap: () => c.updateSettings(s.copyWith(voiceName: voice)),
                child: Container(
                  key: ValueKey<String>('voice_chip_$voice'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? p.accent : p.surface2,
                    borderRadius: BorderRadius.circular(VelaRadius.pill),
                    border: Border.all(
                      color: selected ? p.accent : p.borderSubtle,
                    ),
                  ),
                  child: Text(
                    voice,
                    style: VelaTheme.mono(
                      color: selected ? Colors.white : p.inkPrimary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 18),

          // Warmth Slider
          Row(
            children: [
              Text(
                '亲和度',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const Spacer(),
              Text(
                '${(s.warmthLevel * 100).round()}%',
                style: VelaTheme.mono(
                  color: p.cyan,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          Semantics(
            label: '亲和度',
            child: Slider(
              value: s.warmthLevel,
              min: 0.0,
              max: 1.0,
              divisions: 10,
              label: '${(s.warmthLevel * 100).round()}%',
              semanticFormatterCallback: (v) => '${(v * 100).round()}%',
              onChanged: (v) => c.updateSettings(s.copyWith(warmthLevel: v)),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('冷静克制', style: Theme.of(context).textTheme.bodySmall),
              Text('松弛挚友', style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
          const SizedBox(height: 18),

          // Correction Style Selector
          Text(
            '纠错节奏',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: CorrectionStyle.values.map((style) {
              final selected = s.correctionStyle == style;
              return TactilePress(
                onTap: () =>
                    c.updateSettings(s.copyWith(correctionStyle: style)),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? p.accentSoft : p.surface2,
                    borderRadius: BorderRadius.circular(VelaRadius.pill),
                    border: Border.all(
                      color: selected
                          ? p.accent.withValues(alpha: 0.6)
                          : p.borderSubtle,
                    ),
                  ),
                  child: Text(
                    style.labelZh,
                    style: TextStyle(
                      fontFamily: VelaFonts.sans,
                      fontFamilyFallback: VelaFonts.cjkFallback,
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? p.inkPrimary : p.inkSecondary,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 18),

          // Editorial Theme Switcher
          Text(
            '主题',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _ThemeSwatchCard(
                  title: 'Nocturne Ceramic',
                  subtitle: '深空黑',
                  swatchBg: const Color(0xFF090A0F),
                  swatchSurface: const Color(0xFF12141C),
                  swatchAccent: const Color(0xFF2E6BFF),
                  selected: s.darkMode,
                  onTap: () => c.updateSettings(s.copyWith(darkMode: true)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _ThemeSwatchCard(
                  title: 'Porcelain Editorial',
                  subtitle: '冷白瓷',
                  swatchBg: const Color(0xFFF4F6FA),
                  swatchSurface: const Color(0xFFFFFFFF),
                  swatchAccent: const Color(0xFF1F57F5),
                  selected: !s.darkMode,
                  onTap: () => c.updateSettings(s.copyWith(darkMode: false)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMotionLabCard(
    BuildContext context,
    VelaPalette p,
    bool isDesktop,
  ) {
    final activeItem = VelaAnimations.catalog[_selectedMotionIndex];

    return VelaSurfaceCard(
      padding: const EdgeInsets.all(20),
      borderColor: p.borderHighlight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(PhosphorIconsRegular.planet, size: 18, color: p.cyan),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'AE Motion Lab',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Obsidian Jewel-Box Gallery Viewport (always deep obsidian so AE glow pops in both themes)
          Container(
            key: const ValueKey<String>('motion_lab_viewport'),
            height: isDesktop ? 260 : 218,
            width: double.infinity,
            decoration: BoxDecoration(
              color: const Color(0xFF0B0E17),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: p.isDark
                    ? const Color(0x28FFFFFF)
                    : const Color(0xFF1D2333),
                width: 1.2,
              ),
              boxShadow: p.isDark
                  ? null
                  : [
                      BoxShadow(
                        color: const Color(0xFF090A0F).withValues(alpha: 0.14),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
            ),
            child: Stack(
              children: [
                // Top-left active asset telemetry
                Positioned(
                  top: 12,
                  left: 14,
                  right: 14,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          activeItem.title.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VelaTheme.mono(
                            color: const Color(0xFF5CE1E6),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.7,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          '${activeItem.dimensions} · ${activeItem.fps}FPS · ${activeItem.durationLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: VelaTheme.mono(
                            color: const Color(0xFF989EB3),
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Centered AE Lottie Preview
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: VelaSafeLottie(
                      key: ValueKey<String>(activeItem.assetPath),
                      assetPath: activeItem.assetPath,
                      width: activeItem.id == 'wave_ribbon' ? 240 : 176,
                      height: activeItem.id == 'wave_ribbon' ? 70 : 176,
                      controller: _labController,
                      onLoaded: (composition) {
                        _activeBaseDuration = composition.duration;
                        _applyLabTiming();
                      },
                    ),
                  ),
                ),

                // Bottom caption inside gallery
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 12,
                  child: Text(
                    activeItem.subtitleZh,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: VelaFonts.sans,
                      fontFamilyFallback: VelaFonts.cjkFallback,
                      fontSize: 12,
                      color: Color(0xFF989EB3),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Playback & Speed Controls
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                VelaButton(
                  label: _isLabPlaying ? 'Pause' : 'Play',
                  icon: _isLabPlaying
                      ? PhosphorIconsRegular.pause
                      : PhosphorIconsRegular.play,
                  variant: VelaButtonVariant.secondary,
                  compact: true,
                  onPressed: _toggleLabPlay,
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final speed in const <double>[0.5, 1.0, 1.5]) ...[
                      const SizedBox(width: 6),
                      TactilePress(
                        onTap: () => _setLabSpeed(speed),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: _playbackSpeed == speed
                                ? p.accent
                                : p.surface2,
                            borderRadius: BorderRadius.circular(
                              VelaRadius.pill,
                            ),
                            border: Border.all(
                              color: _playbackSpeed == speed
                                  ? p.accent
                                  : p.borderSubtle,
                            ),
                          ),
                          child: Text(
                            '$speed×',
                            style: VelaTheme.mono(
                              color: _playbackSpeed == speed
                                  ? Colors.white
                                  : p.inkSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // All 7 Animation Selector Pills
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List<Widget>.generate(VelaAnimations.catalog.length, (i) {
              final item = VelaAnimations.catalog[i];
              final selected = i == _selectedMotionIndex;
              return TactilePress(
                onTap: () => _selectMotion(i),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? p.accentSoft : p.surface2,
                    borderRadius: BorderRadius.circular(VelaRadius.pill),
                    border: Border.all(
                      color: selected
                          ? p.accent.withValues(alpha: 0.65)
                          : p.borderSubtle,
                    ),
                  ),
                  child: Text(
                    item.title,
                    style: VelaTheme.mono(
                      color: selected ? p.inkPrimary : p.inkSecondary,
                      fontSize: 11,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _ModeOptionTile extends StatelessWidget {
  const _ModeOptionTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return TactilePress(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? p.accentSoft : p.surface2,
          borderRadius: BorderRadius.circular(VelaRadius.module),
          border: Border.all(
            color: selected ? p.accent : p.borderSubtle,
            width: selected ? 1.3 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: p.inkSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeSwatchCard extends StatelessWidget {
  const _ThemeSwatchCard({
    required this.title,
    required this.subtitle,
    required this.swatchBg,
    required this.swatchSurface,
    required this.swatchAccent,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Color swatchBg;
  final Color swatchSurface;
  final Color swatchAccent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return TactilePress(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? p.accentSoft : p.surface2,
          borderRadius: BorderRadius.circular(VelaRadius.module),
          border: Border.all(
            color: selected ? p.accent : p.borderSubtle,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 22,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: swatchBg,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: p.borderHighlight),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: swatchSurface,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(width: 3),
                      Container(
                        width: 8,
                        decoration: BoxDecoration(
                          color: swatchAccent,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                if (selected)
                  Icon(
                    PhosphorIconsFill.checkCircle,
                    size: 16,
                    color: p.accent,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: p.inkSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
