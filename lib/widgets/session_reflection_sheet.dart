import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/vela_models.dart';
import '../services/memory_backend.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import 'native_polish_drawer.dart';
import 'specular_glass.dart';
import 'tactile_button.dart';
import 'vela_lottie_orb.dart';

/// Post-chat reflection ritual card summarizing spoken time, crystallized
/// memories, active vocabulary hits, Native Polish upgrades, and an AE streak
/// celebration spark whenever today's floor streak was newly unlocked.
Future<void> showSessionReflectionSheet(
  BuildContext context, {
  required VelaController controller,
  required SessionReflectionBundle bundle,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _SessionReflectionSheet(
      controller: controller,
      bundle: bundle,
    ),
  );
}

class _SessionReflectionSheet extends StatefulWidget {
  const _SessionReflectionSheet({
    required this.controller,
    required this.bundle,
  });

  final VelaController controller;
  final SessionReflectionBundle bundle;

  @override
  State<_SessionReflectionSheet> createState() =>
      _SessionReflectionSheetState();
}

class _SessionReflectionSheetState extends State<_SessionReflectionSheet> {
  late List<BorrowedPhrase> _borrowed;
  final Set<String> _busyOfferIds = <String>{};
  final List<String> _acceptedTerms = <String>[];
  String? _borrowError;

  @override
  void initState() {
    super.initState();
    _borrowed = List<BorrowedPhrase>.of(widget.bundle.borrowedPhrases);
  }

  String _formatDuration(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Future<void> _acceptBorrowed(BorrowedPhrase offer) async {
    if (_busyOfferIds.contains(offer.id)) return;
    setState(() {
      _busyOfferIds.add(offer.id);
      _borrowError = null;
    });
    try {
      final term = await widget.controller.acceptBorrowedPhrase(offer.id);
      if (!mounted) return;
      setState(() {
        _borrowed = _borrowed.where((item) => item.id != offer.id).toList();
        if (!_acceptedTerms.contains(term)) {
          _acceptedTerms.add(term);
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _borrowError = MemoryHttpException.describeError(
          error,
          fallback: '收入词单失败，请稍后重试。',
        );
      });
    } finally {
      if (mounted) {
        setState(() => _busyOfferIds.remove(offer.id));
      }
    }
  }

  Future<void> _dismissBorrowed(BorrowedPhrase offer) async {
    if (_busyOfferIds.contains(offer.id)) return;
    setState(() {
      _busyOfferIds.add(offer.id);
      _borrowError = null;
    });
    try {
      await widget.controller.dismissBorrowedPhrase(offer.id);
      if (!mounted) return;
      setState(() {
        _borrowed = _borrowed.where((item) => item.id != offer.id).toList();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _borrowError = MemoryHttpException.describeError(
          error,
          fallback: '忽略表达失败，请稍后重试。',
        );
      });
    } finally {
      if (mounted) {
        setState(() => _busyOfferIds.remove(offer.id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final maxH = MediaQuery.sizeOf(context).height * 0.86;
    final controller = widget.controller;
    final bundle = widget.bundle;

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
                final episode = bundle.episode.pendingMemoryDigest.isEmpty
                    ? bundle.episode
                    : controller.episodes.firstWhere(
                        (e) => e.id == bundle.episode.id, orElse: () => bundle.episode);
                return SingleChildScrollView(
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
                            borderRadius: BorderRadius.circular(
                              VelaRadius.pill,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (bundle.floorNewlyMet) ...[
                        VelaSurfaceCard(
                          padding: const EdgeInsets.all(16),
                          borderRadius: VelaRadius.module,
                          color: p.jade.withValues(alpha: 0.12),
                          borderColor: p.jade.withValues(alpha: 0.45),
                          child: Row(
                            children: [
                              const VelaSafeLottie(
                                assetPath: VelaAnimations.streakSpark,
                                width: 62,
                                height: 62,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'FLOOR GOAL UNLOCKED',
                                      style: VelaTheme.mono(
                                        color: p.jade,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 0.8,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '今日保底达成 · 连续 ${controller.currentStreakDays} 天',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'SESSION REFLECTION',
                                  style: VelaTheme.mono(
                                    color: p.cyan,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.85,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  bundle.episode.title,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall,
                                ),
                              ],
                            ),
                          ),
                          VelaIconButton(
                            icon: PhosphorIconsRegular.x,
                            tooltip: '关闭',
                            size: 34,
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: _MetricTile(
                              label: 'DURATION',
                              value: _formatDuration(
                                bundle.episode.durationSeconds,
                              ),
                              accent: p.accent,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _MetricTile(
                              label: 'TURNS',
                              value: '${bundle.episode.turnCount}',
                              accent: p.cyan,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _MetricTile(
                              label: 'MEMORIES',
                              value: episode.memoryCountLabel,
                              accent: p.jade,
                            ),
                          ),
                        ],
                      ),
                      if (episode.memoryReceiptDetail != null)
                        Text(episode.memoryReceiptDetail!),
                      if (bundle.localSaveIssue != null) Text(bundle.localSaveIssue!),
                      if (bundle.vocabHits.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          'VOCABULARY SPOKEN NATURALLY',
                          style: VelaTheme.mono(
                            color: p.inkMuted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: bundle.vocabHits.map((word) {
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: p.jade.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(
                                  VelaRadius.pill,
                                ),
                                border: Border.all(
                                  color: p.jade.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    PhosphorIconsRegular.checkCircle,
                                    size: 14,
                                    color: p.jade,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    word,
                                    style: VelaTheme.mono(
                                      color: p.inkPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                      if (_borrowed.isNotEmpty || _acceptedTerms.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          'BORROWED PHRASES · 搭子提供',
                          style: VelaTheme.mono(
                            color: p.accent,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (_borrowError != null) ...[
                          Text(
                            _borrowError!,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: p.vermilion),
                          ),
                          const SizedBox(height: 8),
                        ],
                        ..._borrowed.map((offer) {
                          final busy = _busyOfferIds.contains(offer.id);
                          final showTerm =
                              offer.term.trim().toLowerCase() !=
                              offer.fragment.trim().toLowerCase();
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: VelaSurfaceCard(
                              padding: const EdgeInsets.all(14),
                              borderRadius: VelaRadius.module,
                              color: p.surface2,
                              borderColor: p.accent.withValues(alpha: 0.35),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    offer.fragment,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    showTerm
                                        ? '搭子提供 · 归入词条 ${offer.term}'
                                        : '搭子提供 · 仅确认后收入个人词单',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(color: p.inkMuted),
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      VelaButton(
                                        label: busy ? '处理中…' : '收入词单',
                                        icon: PhosphorIconsRegular.plus,
                                        variant: VelaButtonVariant.primary,
                                        compact: true,
                                        onPressed: busy
                                            ? null
                                            : () => _acceptBorrowed(offer),
                                      ),
                                      const SizedBox(width: 8),
                                      VelaButton(
                                        label: '忽略',
                                        variant: VelaButtonVariant.ghost,
                                        compact: true,
                                        onPressed: busy
                                            ? null
                                            : () => _dismissBorrowed(offer),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                        if (_acceptedTerms.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              '已收入词单：${_acceptedTerms.join('、')}',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: p.jade),
                            ),
                          ),
                      ],
                      if (bundle.extractedMemories.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            const VelaSafeLottie(
                              assetPath: VelaAnimations.memoryPulse,
                              width: 24,
                              height: 24,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'CRYSTALLIZED MEMORIES',
                              style: VelaTheme.mono(
                                color: p.cyan,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ...bundle.extractedMemories.map((mem) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: VelaSurfaceCard(
                              padding: const EdgeInsets.all(14),
                              borderRadius: VelaRadius.module,
                              color: p.surface2,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    mem.title,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    mem.content,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(color: p.inkSecondary),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ],
                      if (bundle.generatedPolishCards.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(
                          'NATIVE POLISH UPGRADES',
                          style: VelaTheme.mono(
                            color: p.vermilion,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...bundle.generatedPolishCards.map((card) {
                          final liveCard = controller.polishCards.firstWhere(
                            (c) => c.id == card.id,
                            orElse: () => card,
                          );
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: NativePolishCardTile(
                              card: liveCard,
                              onToggleSave: () =>
                                  controller.toggleSavePolishCard(liveCard.id),
                            ),
                          );
                        }),
                      ],
                      const SizedBox(height: 8),
                      VelaButton(
                        label: 'Done · Keep Flowing',
                        icon: PhosphorIconsRegular.check,
                        expand: true,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return VelaSurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      borderRadius: VelaRadius.module,
      color: p.surface2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: VelaTheme.mono(
              color: p.inkMuted,
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.75,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: VelaTheme.mono(
              color: accent,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
