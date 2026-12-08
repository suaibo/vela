import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/vela_models.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import 'specular_glass.dart';
import 'tactile_button.dart';
import 'vela_lottie_orb.dart';

/// Opens the non-interruptive Native Polish upgrade sheet showing all collected
/// "You said -> Native way" cards with one-tap bookmark saving.
Future<void> showNativePolishDrawer(
  BuildContext context, {
  required VelaController controller,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _NativePolishDrawer(controller: controller),
  );
}

class _NativePolishDrawer extends StatelessWidget {
  const _NativePolishDrawer({required this.controller});

  final VelaController controller;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final maxH = MediaQuery.sizeOf(context).height * 0.82;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 24, 12, 12),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 620, maxHeight: maxH),
          child: SpecularGlass(
            borderRadius: VelaRadius.card,
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                final cards = controller.polishCards;
                return Column(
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
                            color: p.vermilion.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            PhosphorIconsRegular.sparkle,
                            size: 18,
                            color: p.vermilion,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            '地道表达',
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
                    if (cards.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Column(
                            children: [
                              const VelaSafeLottie(
                                assetPath: VelaAnimations.emptyOrbit,
                                width: 112,
                                height: 112,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                '对话结束后自动生成',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: cards.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            return NativePolishCardTile(
                              card: cards[index],
                              onToggleSave: () => controller
                                  .toggleSavePolishCard(cards[index].id),
                              onDelete: () =>
                                  controller.deletePolishCard(cards[index].id),
                            );
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Reusable high-contrast editorial comparison tile for [NativePolishCard].
class NativePolishCardTile extends StatelessWidget {
  const NativePolishCardTile({
    super.key,
    required this.card,
    required this.onToggleSave,
    this.onDelete,
  });

  final NativePolishCard card;
  final VoidCallback onToggleSave;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return VelaSurfaceCard(
      padding: const EdgeInsets.all(16),
      borderRadius: VelaRadius.module,
      color: p.surface2,
      borderColor: card.saved
          ? p.accent.withValues(alpha: 0.4)
          : p.borderSubtle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'YOU SAID',
                style: VelaTheme.mono(
                  color: p.inkMuted,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8,
                ),
              ),
              const Spacer(),
              TactilePress(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: card.nativeWay));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('已复制地道表达'),
                      duration: Duration(milliseconds: 1200),
                    ),
                  );
                },
                semanticLabel: 'Copy native way',
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    PhosphorIconsRegular.copy,
                    size: 16,
                    color: p.inkMuted,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              TactilePress(
                onTap: onToggleSave,
                semanticLabel: card.saved ? 'Unsave card' : 'Save card',
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: card.saved ? p.accentSoft : p.surface1,
                    borderRadius: BorderRadius.circular(VelaRadius.pill),
                    border: Border.all(
                      color: card.saved
                          ? p.accent.withValues(alpha: 0.5)
                          : p.borderSubtle,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        card.saved
                            ? PhosphorIconsFill.bookmarkSimple
                            : PhosphorIconsRegular.bookmarkSimple,
                        size: 13,
                        color: card.saved ? p.accent : p.inkSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        card.saved ? 'Saved' : 'Save',
                        style: VelaTheme.mono(
                          color: card.saved ? p.accent : p.inkSecondary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (onDelete != null) ...[
                const SizedBox(width: 6),
                TactilePress(
                  onTap: onDelete,
                  semanticLabel: 'Delete polish card',
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      PhosphorIconsRegular.trash,
                      size: 15,
                      color: p.inkMuted,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            card.youSaid,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: p.inkMuted,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                PhosphorIconsRegular.arrowRight,
                size: 13,
                color: p.cyan,
              ),
              const SizedBox(width: 6),
              Text(
                'NATIVE WAY',
                style: VelaTheme.mono(
                  color: p.cyan,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            card.nativeWay,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: p.inkPrimary,
              height: 1.42,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: p.surface1,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.borderSubtle),
            ),
            child: Text(
              card.whyBetter,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: p.inkSecondary,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
