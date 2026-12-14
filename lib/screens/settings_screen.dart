import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../data/vela_licenses.dart';
import '../models/vela_models.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import '../widgets/active_context_sheet.dart';
import '../widgets/specular_glass.dart';
import '../widgets/tactile_button.dart';
import '../widgets/vela_app_icon.dart';
import 'licenses_screen.dart';

/// Page 4 — Craft Studio (V2 Opal Grouped Rows + Pi Voice Sheet).
/// Clean vessel identity & physical material switch (白瓷 / 炭石),
/// with calm drill-down bottom sheets for voice, correction, API engine,
/// personal memory service, and system prompt inspection.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.controller,
  });

  final VelaController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const Map<String, String> _voiceTones = <String, String>{
    'Aoede': '温和清澈',
    'Zephyr': '轻快',
    'Puck': '明快活泼',
    'Kore': '沉静理性',
    'Fenrir': '低沉磁性',
    'Charon': '深邃平稳',
  };

  void _openVoiceWarmthSheet(VelaController c) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _VoiceWarmthSheet(
        controller: c,
        voiceTones: _voiceTones,
      ),
    );
  }

  void _openCorrectionSheet(VelaController c) {
    final p = context.vela;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return ListenableBuilder(
          listenable: c,
          builder: (context, _) {
            final current = c.settings.correctionStyle;
            return _StudioSheetFrame(
              title: '纠错方式',
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: CorrectionStyle.values.map((style) {
                  final selected = style == current;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TactilePress(
                      onTap: () {
                        c.updateSettings(
                          c.settings.copyWith(correctionStyle: style),
                        );
                        Navigator.of(ctx).pop();
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.all(14),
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
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(color: p.inkPrimary),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    style.descriptionZh,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(color: p.inkSecondary),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              selected ? '当前' : '选用',
                              style: VelaTheme.mono(
                                color: selected ? p.markerInk : p.inkMuted,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            );
          },
        );
      },
    );
  }

  void _openFloorGoalSheet(VelaController c) {
    final p = context.vela;
    const options = <int>[2, 3, 5];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return ListenableBuilder(
          listenable: c,
          builder: (context, _) {
            final current = c.settings.floorMinutes;
            return _StudioSheetFrame(
              title: '每日目标',
              subtitle: '聊满选定时长或说满 3 轮就算达标。',
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: options.map((mins) {
                  final selected = mins == current;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TactilePress(
                      onTap: () {
                        c.updateSettings(
                          c.settings.copyWith(floorMinutes: mins),
                        );
                        Navigator.of(ctx).pop();
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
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
                              child: Text(
                                '$mins 分钟或 3 轮',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(color: p.inkPrimary),
                              ),
                            ),
                            Text(
                              selected ? '当前' : '选用',
                              style: VelaTheme.mono(
                                color: selected ? p.markerInk : p.inkMuted,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            );
          },
        );
      },
    );
  }

  void _openEngineConfigSheet(VelaController c) {
    showEngineConfigSheet(context, c);
  }

  void _openAdvancedDataSheet(VelaController c) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return ListenableBuilder(
          listenable: c,
          builder: (context, _) {
            return _StudioSheetFrame(
              title: '高级与数据',
              subtitle: '查看系统提示词、本机存储、跨设备同步或恢复示例数据。',
              child: _OpalGroupCard(
                children: [
                  _OpalRow(
                    key: const ValueKey<String>('studio_row_prompt'),
                    title: '对话提示词',
                    trailingValue: '查看',
                    monoValue: true,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      showActiveContextSheet(this.context, controller: c);
                    },
                  ),
                  _OpalRow(
                    title: '本机存储',
                    trailingValue: c.storageBackendLabel.contains('SQLite')
                        ? 'SQLite'
                        : c.storageBackendLabel,
                    monoValue: true,
                  ),
                  if (c.supportsServiceSettings)
                    _OpalRow(
                      key: const ValueKey<String>('studio_row_service'),
                      title: '个人记忆服务',
                      subtitle: c.personalServiceUrl.isEmpty
                          ? '可选：跨设备同步记忆与词单，单机无需配置'
                          : c.personalServiceUrl,
                      trailingValue:
                          c.personalServiceUrl.isNotEmpty ? '已连接' : '可选',
                      accentValue: c.personalServiceUrl.isNotEmpty,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        showDialog<void>(
                          context: this.context,
                          builder: (_) => _PersonalServiceDialog(controller: c),
                        );
                      },
                    ),
                  _OpalRow(
                    key: const ValueKey<String>('studio_row_reset'),
                    title: '恢复示例数据',
                    subtitle: '会替换本机记录',
                    danger: true,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _confirmResetSeed(c);
                    },
                    isLast: true,
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _openAboutVelaSheet() {
    registerVelaThirdPartyLicenses();
    final p = context.vela;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return _StudioSheetFrame(
          title: '关于 Vela',
          subtitle: '面向日常英语口语练习的开源个人搭子。',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surface2,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.borderSubtle),
                ),
                child: Row(
                  children: [
                    const VelaAppIcon(size: 44),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Vela',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'v$kVelaAppVersion · $kVelaLicenseName',
                            style: VelaTheme.mono(
                              color: p.inkSecondary,
                              fontSize: 11.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            kVelaCopyright,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: p.inkMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _OpalGroupCard(
                children: [
                  _OpalRow(
                    key: const ValueKey<String>('about_row_licenses'),
                    title: '开源许可证',
                    subtitle: 'MIT 协议、Three.js、字体与第三方授权声明',
                    trailingValue: '查看',
                    monoValue: true,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const VelaLicensesScreen(),
                        ),
                      );
                    },
                  ),
                  _OpalRow(
                    key: const ValueKey<String>('about_row_flutter_licenses'),
                    title: 'Flutter 依赖许可证',
                    subtitle: '按组件浏览全部已注册开源依赖',
                    trailingValue: '列表',
                    monoValue: true,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      showLicensePage(
                        context: context,
                        applicationName: 'Vela',
                        applicationVersion: 'v$kVelaAppVersion',
                        applicationIcon: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: VelaAppIcon(size: 48),
                        ),
                        applicationLegalese:
                            '$kVelaLicenseName · $kVelaCopyright',
                      );
                    },
                  ),
                  _OpalRow(
                    key: const ValueKey<String>('about_row_repo'),
                    title: '开源仓库',
                    subtitle: kVelaRepoUrl,
                    trailingValue: '复制',
                    monoValue: true,
                    onTap: () async {
                      await Clipboard.setData(
                        const ClipboardData(text: kVelaRepoUrl),
                      );
                      if (ctx.mounted) {
                        Navigator.of(ctx).pop();
                      }
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('已复制仓库地址'),
                            duration: Duration(milliseconds: 1400),
                          ),
                        );
                      }
                    },
                    isLast: true,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmResetSeed(VelaController c) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('恢复示例数据？'),
        content: const Text('本机记忆、词单、通话和练习记录会被示例替换，无法撤销。API 设置会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('恢复示例'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await c.resetAllDataToSeed();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已恢复示例数据')),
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

        final warmthPct = (s.warmthLevel * 100).round();
        final engineSubtitle = c.isDemoMode ? '文字演示模式' : '实时语音已就绪';
        final voiceStatusLabel = c.isDemoMode ? '未开启' : '已开启';

        return SafeArea(
          bottom: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              isDesktop ? 32 : 20,
              isDesktop ? 26 : 12,
              isDesktop ? 32 : 20,
              isDesktop ? 44 : 112,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Clean Editorial Header (zero eyebrow / dot clutter)
                Text(
                  '设置',
                  style: TextStyle(
                    fontFamily: VelaFonts.sans,
                    fontFamilyFallback: VelaFonts.cjkFallback,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.7,
                    color: p.inkPrimary,
                  ),
                ),
                const SizedBox(height: 16),

                if (c.settingsError != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: p.vermilionSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: p.vermilion.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      c.settingsError!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: p.inkPrimary,
                      ),
                    ),
                  ),
                ],

                // 2. Vessel Identity & Instant Physical Material Switch (白瓷 / 炭石)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: p.surface1,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: p.borderSubtle.withValues(
                        alpha: p.isDark ? 0.65 : 0.88,
                      ),
                    ),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const VelaAppIcon(size: 52),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        s.companionName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleLarge
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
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
                                      child: Text(
                                        s.voiceName,
                                        style: VelaTheme.mono(
                                          color: p.inkSecondary,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  engineSubtitle,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // 2-Slot Physical Material Switch
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: p.surface2,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: p.borderSubtle),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _MaterialSwitchSlot(
                                key: const ValueKey<String>('theme_btn_light'),
                                label: '白瓷',
                                swatchColor: const Color(0xFFF3F3EE),
                                swatchBorder: const Color(0xFFC9C8BE),
                                selected: !s.darkMode,
                                onTap: () {
                                  if (s.darkMode) c.toggleDarkMode();
                                },
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: _MaterialSwitchSlot(
                                key: const ValueKey<String>('theme_btn_dark'),
                                label: '炭石',
                                swatchColor: const Color(0xFF141615),
                                swatchBorder: const Color(0xFF3E423D),
                                selected: s.darkMode,
                                onTap: () {
                                  if (!s.darkMode) c.toggleDarkMode();
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                // 3. Group 1: Companion & Voice (Opal hairline list)
                const _OpalGroupLabel('对话偏好'),
                _OpalGroupCard(
                  children: [
                    _OpalRow(
                      key: const ValueKey<String>('studio_row_voice'),
                      title: '音色与亲和度',
                      trailingValue: '${s.voiceName} · $warmthPct%',
                      onTap: () => _openVoiceWarmthSheet(c),
                    ),
                    _OpalRow(
                      key: const ValueKey<String>('studio_row_correction'),
                      title: '纠错方式',
                      trailingValue: s.correctionStyle.labelZh,
                      onTap: () => _openCorrectionSheet(c),
                    ),
                    _OpalRow(
                      key: const ValueKey<String>('studio_row_floor'),
                      title: '每日目标',
                      trailingValue: '${s.floorMinutes} 分钟或 3 轮',
                      onTap: () => _openFloorGoalSheet(c),
                      isLast: true,
                    ),
                  ],
                ),
                const SizedBox(height: 22),

                // 4. Group 2: Voice Connection
                const _OpalGroupLabel('语音连接'),
                _OpalGroupCard(
                  children: [
                    _OpalRow(
                      key: const ValueKey<String>('studio_row_engine'),
                      title: '语音服务与密钥',
                      trailingValue: voiceStatusLabel,
                      accentValue: !c.isDemoMode,
                      onTap: () => _openEngineConfigSheet(c),
                      isLast: true,
                    ),
                  ],
                ),
                const SizedBox(height: 22),

                // 5. Group 3: More (Advanced & Data, About Vela)
                const _OpalGroupLabel('更多'),
                _OpalGroupCard(
                  children: [
                    _OpalRow(
                      key: const ValueKey<String>('studio_row_advanced'),
                      title: '高级与数据',
                      subtitle: '提示词查看、本机存储、跨设备同步与示例数据',
                      onTap: () => _openAdvancedDataSheet(c),
                    ),
                    _OpalRow(
                      key: const ValueKey<String>('studio_row_about'),
                      title: '关于 Vela',
                      subtitle: '版本、MIT 协议与第三方开源许可证',
                      trailingValue: 'v$kVelaAppVersion',
                      monoValue: true,
                      onTap: _openAboutVelaSheet,
                      isLast: true,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MaterialSwitchSlot extends StatelessWidget {
  const _MaterialSwitchSlot({
    super.key,
    required this.label,
    required this.swatchColor,
    required this.swatchBorder,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color swatchColor;
  final Color swatchBorder;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return TactilePress(
      onTap: onTap,
      selected: selected,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: selected ? p.surface1 : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: selected ? Border.all(color: p.borderSubtle) : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: swatchColor,
                shape: BoxShape.circle,
                border: Border.all(color: swatchBorder, width: 1),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontFamily: VelaFonts.sans,
                fontFamilyFallback: VelaFonts.cjkFallback,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? p.inkPrimary : p.inkSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OpalGroupLabel extends StatelessWidget {
  const _OpalGroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: VelaFonts.sans,
          fontFamilyFallback: VelaFonts.cjkFallback,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: p.inkMuted,
        ),
      ),
    );
  }
}

class _OpalGroupCard extends StatelessWidget {
  const _OpalGroupCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Container(
      decoration: BoxDecoration(
        color: p.surface1,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: p.borderSubtle.withValues(alpha: p.isDark ? 0.65 : 0.88),
        ),
      ),
      child: Column(children: children),
    );
  }
}

class _OpalRow extends StatelessWidget {
  const _OpalRow({
    super.key,
    required this.title,
    this.subtitle,
    this.trailingValue,
    this.accentValue = false,
    this.monoValue = false,
    this.danger = false,
    this.onTap,
    this.isLast = false,
  });

  final String title;
  final String? subtitle;
  final String? trailingValue;
  final bool accentValue;
  final bool monoValue;
  final bool danger;
  final VoidCallback? onTap;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final rowContent = Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : Border(bottom: BorderSide(color: p.borderSubtle)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontFamily: VelaFonts.sans,
                    fontFamilyFallback: VelaFonts.cjkFallback,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: danger ? p.vermilion : p.inkPrimary,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: p.inkMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailingValue != null) ...[
            const SizedBox(width: 10),
            Text(
              trailingValue!,
              style: monoValue
                  ? VelaTheme.mono(
                      color: accentValue ? p.markerInk : p.inkSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    )
                  : TextStyle(
                      fontFamily: VelaFonts.sans,
                      fontFamilyFallback: VelaFonts.cjkFallback,
                      fontSize: 13,
                      fontWeight:
                          accentValue ? FontWeight.w600 : FontWeight.w400,
                      color: accentValue ? p.markerInk : p.inkSecondary,
                    ),
            ),
          ],
          if (onTap != null) ...[
            const SizedBox(width: 6),
            Icon(
              PhosphorIconsRegular.caretRight,
              size: 15,
              color: danger ? p.vermilion : p.inkMuted,
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return rowContent;
    return TactilePress(onTap: onTap, child: rowContent);
  }
}

class _StudioSheetFrame extends StatelessWidget {
  const _StudioSheetFrame({
    required this.title,
    required this.child,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxH = MediaQuery.sizeOf(context).height * 0.86;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 24, 12, 12 + bottomInset),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: maxH),
          child: SpecularGlass(
            borderRadius: VelaRadius.card,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle!,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: 16),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VoiceWarmthSheet extends StatefulWidget {
  const _VoiceWarmthSheet({
    required this.controller,
    required this.voiceTones,
  });

  final VelaController controller;
  final Map<String, String> voiceTones;

  @override
  State<_VoiceWarmthSheet> createState() => _VoiceWarmthSheetState();
}

class _VoiceWarmthSheetState extends State<_VoiceWarmthSheet> {
  late final TextEditingController _nameCtrl;
  static const List<int> _warmthSteps = <int>[40, 60, 78, 90, 100];

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: widget.controller.settings.companionName,
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final s = widget.controller.settings;
        final currentWarmth = (s.warmthLevel * 100).round();

        return _StudioSheetFrame(
          title: '音色与亲和度',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Pi-inspired 5-step warmth ruler
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('简洁', style: Theme.of(context).textTheme.bodySmall),
                  Text('温和', style: Theme.of(context).textTheme.bodySmall),
                  Text('随和', style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: _warmthSteps.map((step) {
                  final active = (currentWarmth - step).abs() <= 6;
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: step == _warmthSteps.last ? 0 : 6,
                      ),
                      child: TactilePress(
                        onTap: () => widget.controller.updateSettings(
                          s.copyWith(warmthLevel: step / 100.0),
                        ),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: active ? p.ctaBackground : p.surface2,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: active ? p.ctaBackground : p.borderSubtle,
                            ),
                          ),
                          child: Text(
                            '$step%',
                            style: VelaTheme.mono(
                              color: active ? p.ctaForeground : p.inkSecondary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 18),

              // 2-column Voice Grid
              LayoutBuilder(
                builder: (context, constraints) {
                  const gap = 8.0;
                  final tileW = (constraints.maxWidth - gap) / 2;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: AppSettings.availableVoices.map((voice) {
                      final selected = s.voiceName == voice;
                      final tone = widget.voiceTones[voice] ?? '自然声线';
                      return SizedBox(
                        width: tileW,
                        child: TactilePress(
                          onTap: () => widget.controller.updateSettings(
                            s.copyWith(voiceName: voice),
                          ),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            key: ValueKey<String>('voice_chip_$voice'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: selected ? p.markerBg : p.surface2,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: selected
                                    ? p.markerBorder
                                    : p.borderSubtle,
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        voice,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(color: p.inkPrimary),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        tone,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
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
              const SizedBox(height: 18),

              // Companion Name Field
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: '搭子称呼',
                  hintText: 'Vela',
                ),
                onSubmitted: (v) {
                  final trimmed = v.trim();
                  if (trimmed.isNotEmpty) {
                    widget.controller.updateSettings(
                      s.copyWith(companionName: trimmed),
                    );
                  }
                },
              ),
              const SizedBox(height: 12),
              VelaButton(
                label: '完成',
                expand: true,
                onPressed: () {
                  final trimmed = _nameCtrl.text.trim();
                  if (trimmed.isNotEmpty && trimmed != s.companionName) {
                    widget.controller.updateSettings(
                      s.copyWith(companionName: trimmed),
                    );
                  }
                  Navigator.of(context).pop();
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

Future<void> showEngineConfigSheet(
  BuildContext context,
  VelaController controller, {
  bool forVoice = false,
  bool firstRun = false,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  requestFocus: false,
  sheetAnimationStyle: AnimationStyle(
    duration: VelaMotion.resolve(context, VelaMotion.normal),
    reverseDuration: VelaMotion.resolve(context, VelaMotion.fast),
  ),
  builder: (_) => RepaintBoundary(
    child: _EngineConfigSheet(controller: controller, forVoice: forVoice, firstRun: firstRun),
  ),
);

class _EngineConfigSheet extends StatefulWidget {
  const _EngineConfigSheet({required this.controller, required this.forVoice, required this.firstRun});

  final VelaController controller;
  final bool forVoice;
  final bool firstRun;

  @override
  State<_EngineConfigSheet> createState() => _EngineConfigSheetState();
}

class _EngineConfigSheetState extends State<_EngineConfigSheet> {
  late final TextEditingController _apiKeyCtrl;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _liveModelCtrl;
  late final TextEditingController _restModelCtrl;
  bool _obscureApiKey = true;
  late bool _demo;
  late bool _advanced;
  bool _keyMissing = false;
  bool _testing = false;
  ConnectionTestResult? _testResult;

  @override
  void initState() {
    super.initState();
    final s = widget.controller.settings;
    _apiKeyCtrl = TextEditingController(text: s.apiKey);
    _demo = !widget.forVoice && s.isDemoModeEffective;
    _advanced = s.customHost.trim() != AppSettings.defaultHost ||
        s.liveModel != AppSettings.defaultLiveModel || !s.useTls;
    _hostCtrl = TextEditingController(text: s.customHost);
    _liveModelCtrl = TextEditingController(text: s.liveModel);
    _restModelCtrl = TextEditingController(text: s.restModel);
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    _hostCtrl.dispose();
    _liveModelCtrl.dispose();
    _restModelCtrl.dispose();
    super.dispose();
  }

  AppSettings _draft() {
    final s = widget.controller.settings;
    return s.copyWith(
      preferDemoMode: _demo,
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
    );
  }

  Future<void> _save({bool closeAfter = true}) async {
    if (!_demo && _apiKeyCtrl.text.trim().isEmpty) {
      setState(() => _keyMissing = true);
      return;
    }
    final saved = await widget.controller.updateSettings(_draft());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved
              ? '设置已保存'
              : widget.controller.settingsError ?? '保存失败，请稍后重试。',
        ),
        duration: Duration(milliseconds: saved ? 1200 : 2800),
      ),
    );
    if (saved && closeAfter) Navigator.of(context).pop();
  }

  Future<void> _testConnection() async {
    final draft = _draft();
    if (draft.apiKey.isEmpty) {
      setState(() => _keyMissing = true);
      return;
    }
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final res = await widget.controller.testApiConnection(
      overrideSettings: draft,
    );
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testResult = res;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final s = widget.controller.settings;
        return _StudioSheetFrame(
          title: widget.firstRun ? '初次使用 Vela' : (widget.forVoice ? '设置语音' : '模型与 API'),
          subtitle: widget.firstRun
              ? '想练的词放进词单。比如你选了 put off，聊到拖延时，Vela 可能会问 “What made you put it off?”'
              : widget.forVoice ? null : '语音通话请选择 Gemini Live。',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!widget.forVoice) Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: p.surface2,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.borderSubtle),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TactilePress(
                        onTap: () => setState(() {
                          _demo = true;
                          _keyMissing = false;
                        }),
                        borderRadius: BorderRadius.circular(9),
                        child: Container(
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _demo
                                ? p.surface1
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(9),
                            border: _demo
                                ? Border.all(color: p.borderSubtle)
                                : null,
                          ),
                          child: Text(
                            '文字演示',
                            style: TextStyle(
                              fontFamily: VelaFonts.sans,
                              fontSize: 12.5,
                              fontWeight: _demo
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: _demo
                                  ? p.inkPrimary
                                  : p.inkSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: TactilePress(
                        onTap: () => setState(() => _demo = false),
                        borderRadius: BorderRadius.circular(9),
                        child: Container(
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: !_demo
                                ? p.surface1
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(9),
                            border: !_demo
                                ? Border.all(color: p.borderSubtle)
                                : null,
                          ),
                          child: Text(
                            'Gemini Live',
                            style: TextStyle(
                              fontFamily: VelaFonts.sans,
                              fontSize: 12.5,
                              fontWeight: !_demo
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: !_demo
                                  ? p.inkPrimary
                                  : p.inkSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              if (widget.firstRun) ...[
                Text('粘贴密钥并保存，首次通话时允许使用麦克风。跳过可先试用文字演示。',
                    style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 16),
              ],
              TextField(
                key: const ValueKey('live_api_key'),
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
                    onPressed: () =>
                        setState(() => _obscureApiKey = !_obscureApiKey),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '密钥仅加密存于本机，直连 Gemini，不经第三方中转。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: p.inkMuted,
                  fontSize: 11.5,
                ),
              ),
              if (widget.forVoice)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _advanced = !_advanced),
                    icon: Icon(_advanced ? Icons.expand_less : Icons.expand_more),
                    label: const Text('主机与模型'),
                  ),
                ),
              if (!widget.forVoice || _advanced) ...[
                const SizedBox(height: 10),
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
              if (!widget.forVoice) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _restModelCtrl,
                  decoration: const InputDecoration(
                    labelText: '复盘与记忆模型',
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (!widget.forVoice || !s.useTls) ...[
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: s.useTls,
                  onChanged: (v) =>
                      widget.controller.updateSettings(s.copyWith(useTls: v)),
                  title: Text(
                    'TLS 加密（HTTPS / WSS）',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: p.inkPrimary,
                    ),
                  ),
                ),
              ],
              if (!widget.forVoice) ...[
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: s.enableSessionResumption,
                  onChanged: (v) => widget.controller.updateSettings(
                    s.copyWith(enableSessionResumption: v),
                  ),
                  title: Text(
                    '尝试恢复断开的通话',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: p.inkPrimary,
                    ),
                  ),
                ),
              ],
              if (_testResult != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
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
                    '${_testResult!.message} (${_testResult!.latencyMs}ms)',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: p.inkPrimary,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  if (widget.firstRun) ...[
                    Expanded(
                      child: VelaButton(
                        label: '跳过',
                        variant: VelaButtonVariant.secondary,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  if (!widget.forVoice) ...[
                    Expanded(
                      child: VelaButton(
                        label: '测试文字接口',
                        variant: VelaButtonVariant.secondary,
                        loading: _testing,
                        onPressed: _testing ? null : _testConnection,
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: VelaButton(
                      label: '保存配置',
                      variant: VelaButtonVariant.primary,
                      onPressed: _save,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PersonalServiceDialog extends StatefulWidget {
  const _PersonalServiceDialog({required this.controller});
  final VelaController controller;

  @override
  State<_PersonalServiceDialog> createState() => _PersonalServiceDialogState();
}

class _PersonalServiceDialogState extends State<_PersonalServiceDialog> {
  late final url = TextEditingController(
    text: widget.controller.personalServiceUrl,
  );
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
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.controller.configurePersonalService(
        url: clear ? null : url.text,
        token: clear ? '' : token.text,
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = clear
              ? '清除失败，请在通话结束后重试。'
              : '连接失败。请检查地址、令牌和服务状态，通话结束后重试。';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('个人记忆服务'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: url,
            enabled: !busy,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: '服务地址'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: token,
            enabled: !busy,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: '个人服务访问令牌'),
          ),
          if (error != null) ...[
            const SizedBox(height: 10),
            Text(error!, style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => save(clear: true),
        child: const Text('清除此设备连接'),
      ),
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: busy ? null : () => save(),
        child: Text(busy ? '处理中…' : '验证并保存'),
      ),
    ],
  );
}
