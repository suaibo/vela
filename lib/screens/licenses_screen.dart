import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../data/vela_licenses.dart';
import '../theme/vela_theme.dart';
import '../widgets/tactile_button.dart';
import '../widgets/vela_app_icon.dart';

/// Displays Vela's MIT license, bundled third-party notices (Three.js MIT,
/// JetBrains Mono & Plus Jakarta Sans SIL OFL 1.1, ECDICT, GeoNames), and a
/// direct entry to Flutter's full `LicenseRegistry` page.
class VelaLicensesScreen extends StatefulWidget {
  const VelaLicensesScreen({super.key});

  @override
  State<VelaLicensesScreen> createState() => _VelaLicensesScreenState();
}

class _VelaLicensesScreenState extends State<VelaLicensesScreen> {
  late final Future<({String mitLicense, String thirdPartyNotices})>
  _noticesFuture;
  bool _showProjectLicense = false;

  @override
  void initState() {
    super.initState();
    registerVelaThirdPartyLicenses();
    _noticesFuture = loadBundledNotices();
  }

  void _openFlutterLicensePage() {
    showLicensePage(
      context: context,
      applicationName: 'Vela',
      applicationVersion: 'v$kVelaAppVersion',
      applicationIcon: const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: VelaAppIcon(size: 48),
      ),
      applicationLegalese: '$kVelaLicenseName · $kVelaCopyright',
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(
        backgroundColor: p.canvas,
        surfaceTintColor: Colors.transparent,
        title: const Text('开源许可证'),
      ),
      body: FutureBuilder<({String mitLicense, String thirdPartyNotices})>(
        future: _noticesFuture,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data!;
          final bodyText = _showProjectLicense
              ? data.mitLicense
              : data.thirdPartyNotices;

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
            children: [
              // Summary & Flutter LicenseRegistry launcher
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: p.surface1,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: p.borderSubtle.withValues(
                      alpha: p.isDark ? 0.65 : 0.88,
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const VelaAppIcon(size: 38),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Vela v$kVelaAppVersion',
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '$kVelaLicenseName · $kVelaCopyright',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: p.inkSecondary),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '下方完整展示随安装包分发的第三方授权（Three.js MIT、JetBrains Mono 与 Plus Jakarta Sans SIL OFL 1.1 等）；也可查看 Flutter 全部依赖包许可列表。',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: p.inkSecondary,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TactilePress(
                      key: const ValueKey<String>(
                        'licenses_open_flutter_registry',
                      ),
                      onTap: _openFlutterLicensePage,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: p.surface2,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.borderSubtle),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              PhosphorIconsRegular.listBullets,
                              size: 16,
                              color: p.accent,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                '查看全部 Flutter / Dart 依赖许可证',
                                style: Theme.of(context).textTheme.labelLarge
                                    ?.copyWith(color: p.inkPrimary),
                              ),
                            ),
                            Icon(
                              PhosphorIconsRegular.caretRight,
                              size: 14,
                              color: p.inkMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Document switcher (Third-Party Notices vs Project MIT)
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
                      child: _LicenseTabButton(
                        key: const ValueKey<String>('license_tab_third_party'),
                        label: '第三方授权声明',
                        selected: !_showProjectLicense,
                        onTap: () =>
                            setState(() => _showProjectLicense = false),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: _LicenseTabButton(
                        key: const ValueKey<String>('license_tab_mit'),
                        label: 'Vela MIT 协议',
                        selected: _showProjectLicense,
                        onTap: () => setState(() => _showProjectLicense = true),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Full notice text container
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: p.surface1,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: p.borderSubtle.withValues(
                      alpha: p.isDark ? 0.65 : 0.88,
                    ),
                  ),
                ),
                child: SelectableText(
                  bodyText,
                  key: const ValueKey<String>('license_document_text'),
                  style: VelaTheme.mono(
                    color: p.inkSecondary,
                    fontSize: 11.5,
                    height: 1.55,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LicenseTabButton extends StatelessWidget {
  const _LicenseTabButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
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
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? p.surface1 : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: selected ? Border.all(color: p.borderSubtle) : null,
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: selected ? p.inkPrimary : p.inkSecondary,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
