import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/vela_models.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import 'specular_glass.dart';
import 'tactile_button.dart';

/// Opens the instant Chinese-to-Native-English rescue sheet ("How do you say?").
Future<void> showHowDoYouSaySheet(
  BuildContext context, {
  required VelaController controller,
  ValueChanged<String>? onUsePhrase,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _HowDoYouSaySheet(
      controller: controller,
      onUsePhrase: onUsePhrase,
    ),
  );
}

class _HowDoYouSaySheet extends StatefulWidget {
  const _HowDoYouSaySheet({
    required this.controller,
    this.onUsePhrase,
  });

  final VelaController controller;
  final ValueChanged<String>? onUsePhrase;

  @override
  State<_HowDoYouSaySheet> createState() => _HowDoYouSaySheetState();
}

class _HowDoYouSaySheetState extends State<_HowDoYouSaySheet> {
  final TextEditingController _inputController = TextEditingController();
  bool _loading = false;
  HowDoYouSayResult? _result;

  static const List<String> _quickPrompts = <String>[
    '一时想不起那个词',
    '我一直在拖延',
    '有靠窗的座位吗？',
  ];

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _lookup([String? overridePhrase]) async {
    final query = (overridePhrase ?? _inputController.text).trim();
    if (query.isEmpty) return;
    if (overridePhrase != null) {
      _inputController.text = overridePhrase;
    }
    setState(() => _loading = true);
    final res = await widget.controller.askHowDoYouSay(query);
    if (!mounted) return;
    setState(() {
      _result = res;
      _loading = false;
    });
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已复制到剪贴板'),
        duration: Duration(milliseconds: 1400),
      ),
    );
  }

  void _use(String phrase) {
    Navigator.of(context).pop();
    widget.onUsePhrase?.call(phrase);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 24, 12, 12 + bottomInset),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580),
          child: SpecularGlass(
            borderRadius: VelaRadius.card,
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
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
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: p.accentSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          PhosphorIconsRegular.translate,
                          size: 18,
                          color: p.accent,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '这句怎么说',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      VelaIconButton(
                        icon: PhosphorIconsRegular.x,
                        size: 34,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _inputController,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => _lookup(),
                          decoration: const InputDecoration(
                            hintText: '输入中文短语…',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      VelaButton(
                        label: '翻译',
                        icon: PhosphorIconsRegular.sparkle,
                        loading: _loading,
                        onPressed: () => _lookup(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _quickPrompts.map((prompt) {
                      return TactilePress(
                        onTap: () => _lookup(prompt),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: p.surface2,
                            borderRadius: BorderRadius.circular(
                              VelaRadius.pill,
                            ),
                            border: Border.all(color: p.borderSubtle),
                          ),
                          child: Text(
                            prompt,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: p.inkPrimary,
                                  fontWeight: FontWeight.w500,
                                ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  if (_result != null && _result!.casualOption.isEmpty) ...[
                    const SizedBox(height: 16),
                    Text(_result!.nuanceTip),
                  ] else if (_result != null) ...[
                    const SizedBox(height: 18),
                    _PhraseOptionCard(
                      tag: 'Casual',
                      tagColor: p.cyan,
                      phrase: _result!.casualOption,
                      onCopy: () => _copy(_result!.casualOption),
                      onUse: widget.onUsePhrase == null
                          ? null
                          : () => _use(_result!.casualOption),
                    ),
                    const SizedBox(height: 10),
                    _PhraseOptionCard(
                      tag: 'Polished',
                      tagColor: p.accent,
                      phrase: _result!.polishedOption,
                      onCopy: () => _copy(_result!.polishedOption),
                      onUse: widget.onUsePhrase == null
                          ? null
                          : () => _use(_result!.polishedOption),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: p.surface2,
                        borderRadius: BorderRadius.circular(VelaRadius.module),
                        border: Border.all(color: p.borderSubtle),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            PhosphorIconsRegular.quotes,
                            size: 15,
                            color: p.inkMuted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _result!.nuanceTip,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: p.inkSecondary),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PhraseOptionCard extends StatelessWidget {
  const _PhraseOptionCard({
    required this.tag,
    required this.tagColor,
    required this.phrase,
    required this.onCopy,
    this.onUse,
  });

  final String tag;
  final Color tagColor;
  final String phrase;
  final VoidCallback onCopy;
  final VoidCallback? onUse;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return VelaSurfaceCard(
      padding: const EdgeInsets.all(14),
      borderRadius: VelaRadius.module,
      color: p.surface2,
      borderColor: p.borderHighlight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tag,
            style: VelaTheme.mono(
              color: tagColor,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            phrase,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              VelaButton(
                label: 'Copy',
                icon: PhosphorIconsRegular.copy,
                variant: VelaButtonVariant.ghost,
                compact: true,
                onPressed: onCopy,
              ),
              if (onUse != null) ...[
                const SizedBox(width: 8),
                VelaButton(
                  label: 'Use in chat',
                  icon: PhosphorIconsRegular.paperPlaneTilt,
                  variant: VelaButtonVariant.primary,
                  compact: true,
                  onPressed: onUse,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
