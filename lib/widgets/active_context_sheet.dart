import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import 'specular_glass.dart';
import 'tactile_button.dart';

/// Transparent inspection sheet displaying the exact live `systemInstruction`
/// assembled from pinned memories, episodic summaries, active vocab, and tone.
Future<void> showActiveContextSheet(
  BuildContext context, {
  required VelaController controller,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _ActiveContextSheet(controller: controller),
  );
}

class _ActiveContextSheet extends StatelessWidget {
  const _ActiveContextSheet({required this.controller});

  final VelaController controller;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final maxH = MediaQuery.sizeOf(context).height * 0.84;
    final promptText = controller.buildCurrentSystemInstruction();

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 24, 12, 12),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 680, maxHeight: maxH),
          child: SpecularGlass(
            borderRadius: VelaRadius.card,
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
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
                        PhosphorIconsRegular.terminalWindow,
                        size: 18,
                        color: p.cyan,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'System Instruction',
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
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (controller.usesPersonalService)
                      _TelemetryChip(
                        label: 'CLOUD FACTS ${controller.personalFacts.length}',
                        color: p.cyan,
                      )
                    else ...[
                      _TelemetryChip(
                        label: 'PINNED ${controller.pinnedMemories.length}',
                        color: p.accent,
                      ),
                      _TelemetryChip(
                        label: 'MEMORIES ${controller.memories.length}',
                        color: p.cyan,
                      ),
                    ],
                    _TelemetryChip(
                      label: 'ACTIVE VOCAB ${controller.activeTodayVocab.length}',
                      color: p.jade,
                    ),
                    _TelemetryChip(
                      label: 'CHARS ${promptText.length}',
                      color: p.inkSecondary,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Flexible(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: p.isDark ? p.canvas : p.surface2,
                      borderRadius: BorderRadius.circular(VelaRadius.module),
                      border: Border.all(color: p.borderSubtle),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        promptText,
                        style: VelaTheme.mono(
                          color: p.inkPrimary,
                          fontSize: 12,
                          height: 1.6,
                          letterSpacing: 0.0,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    VelaButton(
                      label: 'Copy Prompt',
                      icon: PhosphorIconsRegular.copy,
                      variant: VelaButtonVariant.primary,
                      compact: true,
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: promptText));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('已复制完整 System Instruction'),
                            duration: Duration(milliseconds: 1400),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TelemetryChip extends StatelessWidget {
  const _TelemetryChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: p.surface2,
        borderRadius: BorderRadius.circular(VelaRadius.pill),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: VelaTheme.mono(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
