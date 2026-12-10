import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../data/vocab_import.dart';
import '../models/vela_models.dart';
import '../services/memory_backend.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import '../widgets/native_polish_drawer.dart';
import '../widgets/specular_glass.dart';
import '../widgets/tactile_button.dart';
import '../widgets/vela_lottie_orb.dart';
import '../widgets/vocab_detail_sheet.dart';
import '../widgets/vocab_review_sheet.dart';

/// Page 3 — Vocab & Rhythm (语料与保底).
/// Houses the Guilt-Free Floor Goal 7-day cadence chart, Today's Active Vocab
/// deck (single + batch import), and Saved Native Polish cards.
class VocabScreen extends StatefulWidget {
  const VocabScreen({
    super.key,
    required this.controller,
  });

  final VelaController controller;

  @override
  State<VocabScreen> createState() => _VocabScreenState();
}

class _VocabScreenState extends State<VocabScreen> {
  bool _onlySavedPolish = true;
  final Set<String> _busyBorrowedIds = <String>{};

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_handleControllerChanged);
    _ensurePendingBorrowed();
  }

  @override
  void didUpdateWidget(covariant VocabScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleControllerChanged);
      widget.controller.addListener(_handleControllerChanged);
      _ensurePendingBorrowed();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerChanged);
    super.dispose();
  }

  void _handleControllerChanged() {
    _ensurePendingBorrowed();
  }

  void _ensurePendingBorrowed() {
    final c = widget.controller;
    if (c.usesPersonalService && !c.hasLoadedBorrowed && !c.isLoadingBorrowed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final ctrl = widget.controller;
        if (ctrl.usesPersonalService &&
            !ctrl.hasLoadedBorrowed &&
            !ctrl.isLoadingBorrowed) {
          ctrl.refreshPendingBorrowed(silent: true);
        }
      });
    }
  }

  Future<void> _acceptBorrowed(BorrowedPhrase offer) async {
    if (_busyBorrowedIds.contains(offer.id)) return;
    setState(() => _busyBorrowedIds.add(offer.id));
    try {
      final term = await widget.controller.acceptBorrowedPhrase(offer.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已将「$term」收入个人词单')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            MemoryHttpException.describeError(error, fallback: '收入词单失败，请稍后重试。'),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _busyBorrowedIds.remove(offer.id));
      }
    }
  }

  Future<void> _dismissBorrowed(BorrowedPhrase offer) async {
    if (_busyBorrowedIds.contains(offer.id)) return;
    setState(() => _busyBorrowedIds.add(offer.id));
    try {
      await widget.controller.dismissBorrowedPhrase(offer.id);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            MemoryHttpException.describeError(error, fallback: '忽略表达失败，请稍后重试。'),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _busyBorrowedIds.remove(offer.id));
      }
    }
  }

  Future<void> _openAddVocabSheet() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _AddVocabSheet(controller: widget.controller),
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

        final polishToShow = _onlySavedPolish
            ? c.polishCards.where((card) => card.saved).toList()
            : c.polishCards;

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
                // 1. Guilt-Free Floor Goal Hero Module
                _FloorGoalCard(controller: c, isDesktop: isDesktop),
                if (c.usesPersonalService && c.pendingBorrowed.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Text(
                        '待收表达',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: p.accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(VelaRadius.pill),
                          border: Border.all(
                            color: p.accent.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          '${c.pendingBorrowed.length}',
                          style: VelaTheme.mono(
                            color: p.accent,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '通话中由搭子提供，确认后才会加入个人词单',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final twoColumns = constraints.maxWidth >= 680;
                      const gap = 12.0;
                      final cardWidth = twoColumns
                          ? (constraints.maxWidth - gap) / 2
                          : constraints.maxWidth;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: c.pendingBorrowed.map((offer) {
                          final busy = _busyBorrowedIds.contains(offer.id);
                          final showTerm =
                              offer.term.trim().toLowerCase() !=
                              offer.fragment.trim().toLowerCase();
                          return SizedBox(
                            width: cardWidth,
                            child: VelaSurfaceCard(
                              padding: const EdgeInsets.all(14),
                              borderRadius: VelaRadius.module,
                              borderColor: p.accent.withValues(alpha: 0.35),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          offer.fragment,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium,
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          showTerm
                                              ? '搭子提供 · 归入 ${offer.term}'
                                              : '搭子提供',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(color: p.inkMuted),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  VelaButton(
                                    label: busy ? '…' : '收入词单',
                                    variant: VelaButtonVariant.primary,
                                    compact: true,
                                    onPressed: busy
                                        ? null
                                        : () => _acceptBorrowed(offer),
                                  ),
                                  const SizedBox(width: 6),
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
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ],
                const SizedBox(height: 26),

                // 2. Active Vocab Section Header
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '活跃词库',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: p.surface2,
                            borderRadius: BorderRadius.circular(
                              VelaRadius.pill,
                            ),
                            border: Border.all(color: p.borderSubtle),
                          ),
                          child: Text(
                            '${c.activeTodayVocab.length}/${c.vocab.length}',
                            style: VelaTheme.mono(
                              color: p.cyan,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (c.usesPersonalService) ...[
                          VelaIconButton(
                            icon: PhosphorIconsRegular.arrowsClockwise,
                            tooltip: '刷新个人词单',
                            size: 34,
                            onPressed: () {
                              c.refreshSharedVocab();
                              c.refreshPendingBorrowed();
                            },
                          ),
                          const SizedBox(width: 8),
                          VelaButton(
                            label: '开始复习',
                            icon: PhosphorIconsRegular.cards,
                            variant: VelaButtonVariant.secondary,
                            compact: true,
                            onPressed: () =>
                                showVocabReviewSheet(context, controller: c),
                          ),
                          const SizedBox(width: 8),
                        ],
                        VelaButton(
                          label: 'Add Words',
                          icon: PhosphorIconsRegular.plus,
                          variant: VelaButtonVariant.primary,
                          compact: true,
                          onPressed: _openAddVocabSheet,
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '下列词汇会自动注入 ${c.settings.companionName} 的对话中',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),

                // Vocab Cards Grid
                if (c.vocab.isEmpty)
                  VelaSurfaceCard(
                    padding: const EdgeInsets.symmetric(
                      vertical: 28,
                      horizontal: 20,
                    ),
                    child: Center(
                      child: Column(
                        children: [
                          const VelaSafeLottie(
                            assetPath: VelaAnimations.emptyOrbit,
                            width: 112,
                            height: 112,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '点击 Add Words 添加词汇',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final twoColumns = constraints.maxWidth >= 680;
                      const gap = 14.0;
                      final cardWidth = twoColumns
                          ? (constraints.maxWidth - gap) / 2
                          : constraints.maxWidth;

                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: c.vocab.map((item) {
                          return SizedBox(
                            width: cardWidth,
                            child: _VocabCard(
                              item: item,
                              onOpenDetail: c.usesPersonalService && item.isSharedTarget
                                  ? () => showVocabDetailSheet(
                                        context,
                                        controller: c,
                                        item: item,
                                      )
                                  : null,
                              onToggleActive: () =>
                                  c.toggleVocabActiveToday(item.id),
                              onCycleStatus: () => c.cycleVocabStatus(item.id),
                              onDelete: () => c.deleteVocab(item.id),
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),

                const SizedBox(height: 28),

                // 3. Saved Native Polish Section
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '地道表达',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _SegmentedToggle(
                      leftLabel: 'Saved',
                      rightLabel: 'All (${c.polishCards.length})',
                      leftSelected: _onlySavedPolish,
                      onSelect: (left) =>
                          setState(() => _onlySavedPolish = left),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                if (polishToShow.isEmpty)
                  VelaSurfaceCard(
                    padding: const EdgeInsets.symmetric(
                      vertical: 24,
                      horizontal: 20,
                    ),
                    child: Center(
                      child: Column(
                        children: [
                          const VelaSafeLottie(
                            assetPath: VelaAnimations.emptyOrbit,
                            width: 104,
                            height: 104,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _onlySavedPolish ? '暂无收藏' : '对话结束后自动生成',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Column(
                    children: polishToShow.map((card) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: NativePolishCardTile(
                          card: card,
                          onToggleSave: () => c.toggleSavePolishCard(card.id),
                          onDelete: () => c.deletePolishCard(card.id),
                        ),
                      );
                    }).toList(),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FloorGoalCard extends StatelessWidget {
  const _FloorGoalCard({
    required this.controller,
    required this.isDesktop,
  });

  final VelaController controller;
  final bool isDesktop;

  String _formatSpoken(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '${m}m ${s.toString().padLeft(2, '0')}s';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final today = controller.todayProgress;
    final floorMet = today.floorMet;
    final streak = controller.currentStreakDays;
    final progress = controller.todayFloorProgress;
    final last7 = controller.dailyProgress.length > 7
        ? controller.dailyProgress.sublist(controller.dailyProgress.length - 7)
        : controller.dailyProgress;

    return VelaSurfaceCard(
      padding: EdgeInsets.all(isDesktop ? 24 : 18),
      borderColor: floorMet
          ? p.jade.withValues(alpha: 0.45)
          : p.borderHighlight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '$streak',
                          style: VelaTheme.mono(
                            color: p.inkPrimary,
                            fontSize: 38,
                            fontWeight: FontWeight.w600,
                            height: 1.0,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'DAY STREAK',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: VelaTheme.mono(
                              color: p.inkSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.7,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '每日保底 ${controller.settings.floorMinutes} 分钟 / 3 轮',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: isDesktop ? 86 : 70,
                height: isDesktop ? 86 : 70,
                decoration: BoxDecoration(
                  color: floorMet
                      ? p.jade.withValues(alpha: 0.14)
                      : p.surface2,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: floorMet
                        ? p.jade.withValues(alpha: 0.45)
                        : p.borderSubtle,
                  ),
                ),
                alignment: Alignment.center,
                child: floorMet
                    ? VelaSafeLottie(
                        assetPath: VelaAnimations.streakSpark,
                        width: isDesktop ? 76 : 62,
                        height: isDesktop ? 76 : 62,
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            PhosphorIconsRegular.flame,
                            size: 22,
                            color: p.accent,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${(progress * 100).round()}%',
                            style: VelaTheme.mono(
                              color: p.inkPrimary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Today's floor progress bar
          Row(
            children: [
              Expanded(
                child: Text(
                  floorMet ? 'TODAY · MET' : 'TODAY · FLOOR',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VelaTheme.mono(
                    color: floorMet ? p.jade : p.inkMuted,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '${today.turnsCount}/3 turns · ${_formatSpoken(today.spokenSeconds)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: VelaTheme.mono(
                    color: p.inkSecondary,
                    fontSize: 10.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Semantics(
            label: '今日保底进度',
            value: '${(progress * 100).round()}%',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(VelaRadius.pill),
              child: Container(
                height: 7,
                color: p.surface2,
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: progress.clamp(0.04, 1.0),
                  child: AnimatedContainer(
                    duration: VelaMotion.resolve(context, VelaMotion.normal),
                    decoration: BoxDecoration(
                      color: floorMet ? p.jade : p.accent,
                      borderRadius: BorderRadius.circular(VelaRadius.pill),
                    ),
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: 20),

          // 7-Day Minimal Rhythm Bars
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: last7.map((day) {
              final dt = DateTime.tryParse(day.dateKey);
              final weekday = dt != null
                  ? DateFormat('E').format(dt).substring(0, 2).toUpperCase()
                  : '--';
              final isToday = day.dateKey == today.dateKey;
              final barColor = day.fullFlowMet
                  ? p.accent
                  : (day.floorMet ? p.jade : p.surfaceElevated);
              final barHeight = day.fullFlowMet
                  ? 52.0
                  : (day.floorMet
                        ? (24.0 + (day.spokenSeconds / 720.0) * 24.0)
                              .clamp(24.0, 44.0)
                        : 10.0);

              final statusZh = day.fullFlowMet
                  ? '深度达标'
                  : (day.floorMet ? '保底达成' : '休息');

              return Expanded(
                child: Semantics(
                  label: '${isToday ? '今天' : weekday}，$statusZh，已说 ${day.spokenSeconds} 秒',
                  excludeSemantics: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 56,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: AnimatedContainer(
                            duration: VelaMotion.resolve(
                              context,
                              VelaMotion.normal,
                            ),
                            width: isDesktop ? 28 : 18,
                            height: barHeight,
                            decoration: BoxDecoration(
                              color: barColor,
                              borderRadius: BorderRadius.circular(
                                VelaRadius.pill,
                              ),
                              border: isToday
                                  ? Border.all(
                                      color: p.cyan,
                                      width: 1.4,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        isToday ? 'NOW' : weekday,
                        style: VelaTheme.mono(
                          color: isToday ? p.cyan : p.inkMuted,
                          fontSize: 9.5,
                          fontWeight: isToday ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              _LegendDot(color: p.jade, label: '保底达成'),
              _LegendDot(color: p.accent, label: '深度 ≥12m'),
              _LegendDot(color: p.surfaceElevated, label: '休息'),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: p.inkSecondary,
          ),
        ),
      ],
    );
  }
}

class _VocabCard extends StatelessWidget {
  const _VocabCard({
    required this.item,
    required this.onToggleActive,
    required this.onCycleStatus,
    required this.onDelete,
    this.onOpenDetail,
  });

  final VocabItem item;
  final VoidCallback onToggleActive;
  final VoidCallback onCycleStatus;
  final VoidCallback onDelete;
  final VoidCallback? onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final (statusColor, statusText) = switch (item.status) {
      VocabStatus.queued => (p.inkMuted, 'QUEUED'),
      VocabStatus.spokenInChat => (p.cyan, 'SPOKEN ×${item.spokenCount}'),
      VocabStatus.naturalized => (p.jade, 'NATURALIZED ×${item.spokenCount}'),
    };
    final hasExample = item.exampleEn.trim().isNotEmpty;

    return VelaSurfaceCard(
      padding: const EdgeInsets.all(18),
      borderRadius: VelaRadius.card,
      borderColor: item.activeToday
          ? p.accent.withValues(alpha: 0.42)
          : p.borderSubtle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: onOpenDetail != null
                    ? TactilePress(
                        onTap: onOpenDetail,
                        semanticLabel: '查看 ${item.word} 原句与练习记录',
                        borderRadius: BorderRadius.circular(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.word,
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            if (item.phonetic.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                item.phonetic,
                                style: VelaTheme.mono(
                                  color: p.inkMuted,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ],
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.word,
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          if (item.phonetic.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              item.phonetic,
                              style: VelaTheme.mono(
                                color: p.inkMuted,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ],
                      ),
              ),
              MergeSemantics(
                child: Semantics(
                  label: '${item.word} 加入今日对话',
                  child: Switch.adaptive(
                    value: item.activeToday,
                    onChanged: (_) => onToggleActive(),
                  ),
                ),
              ),
            ],
          ),
          if (item.meaningZh.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              item.meaningZh,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          if (hasExample) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: p.surface2,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.borderSubtle),
              ),
              child: Text(
                item.exampleEn,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: p.inkSecondary,
                  height: 1.45,
                ),
              ),
            ),
          ],
          if (item.isSharedTarget &&
              (item.spokenCount > 0 ||
                  item.repeatedSessions > 0 ||
                  item.assistantSessions > 0)) ...[
            const SizedBox(height: 8),
            Text(
              '自己用出 ${item.spokenCount} · 跟说 ${item.repeatedSessions} · 搭子 ${item.assistantSessions}',
              style: VelaTheme.mono(color: p.inkMuted, fontSize: 10),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TactilePress(
                    onTap: onCycleStatus,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(VelaRadius.pill),
                        border: Border.all(
                          color: statusColor.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VelaTheme.mono(
                          color: statusColor,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (onOpenDetail != null)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: TactilePress(
                    key: ValueKey<String>('vocab_detail_${item.word}'),
                    onTap: onOpenDetail,
                    semanticLabel: '查看 ${item.word} 原句与记录',
                    excludeChildSemantics: true,
                    borderRadius: BorderRadius.circular(VelaRadius.pill),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                      child: Text(
                        '原句与记录',
                        style: VelaTheme.mono(
                          color: p.cyan,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                )
              else if (item.activeToday)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    'IN CHAT',
                    style: VelaTheme.mono(
                      color: p.accent,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              TactilePress(
                onTap: onDelete,
                semanticLabel: 'Delete vocab',
                excludeChildSemantics: true,
                borderRadius: BorderRadius.circular(VelaRadius.pill),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: Icon(
                      PhosphorIconsRegular.trash,
                      size: 16,
                      color: p.inkMuted,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SegmentedToggle extends StatelessWidget {
  const _SegmentedToggle({
    required this.leftLabel,
    required this.rightLabel,
    required this.leftSelected,
    required this.onSelect,
  });

  final String leftLabel;
  final String rightLabel;
  final bool leftSelected;
  final ValueChanged<bool> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: p.surface2,
        borderRadius: BorderRadius.circular(VelaRadius.pill),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SegItem(
            label: leftLabel,
            selected: leftSelected,
            onTap: () => onSelect(true),
          ),
          _SegItem(
            label: rightLabel,
            selected: !leftSelected,
            onTap: () => onSelect(false),
          ),
        ],
      ),
    );
  }
}

class _SegItem extends StatelessWidget {
  const _SegItem({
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
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? p.accent : Colors.transparent,
          borderRadius: BorderRadius.circular(VelaRadius.pill),
        ),
        child: Text(
          label,
          style: VelaTheme.mono(
            color: selected ? Colors.white : p.inkSecondary,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _AddVocabSheet extends StatefulWidget {
  const _AddVocabSheet({required this.controller});

  final VelaController controller;

  @override
  State<_AddVocabSheet> createState() => _AddVocabSheetState();
}

enum _AddVocabMode { catalog, single, batch }

class _AddVocabSheetState extends State<_AddVocabSheet> {
  late _AddVocabMode _mode;
  final TextEditingController _catalogCtrl = TextEditingController();
  final TextEditingController _wordCtrl = TextEditingController();
  final TextEditingController _phoneticCtrl = TextEditingController();
  final TextEditingController _meaningCtrl = TextEditingController();
  final TextEditingController _exampleCtrl = TextEditingController();
  final TextEditingController _batchCtrl = TextEditingController();
  bool _activeToday = true;

  List<CatalogWord> _catalogItems = const [];
  int _catalogTotal = 0;
  String _catalogSource = '';
  int? _catalogNextOffset;
  bool _searchingCatalog = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _mode = widget.controller.usesPersonalService
        ? _AddVocabMode.catalog
        : _AddVocabMode.single;
    if (_mode == _AddVocabMode.catalog) {
      _searchCatalog(reset: true);
    }
  }

  @override
  void dispose() {
    _catalogCtrl.dispose();
    _wordCtrl.dispose();
    _phoneticCtrl.dispose();
    _meaningCtrl.dispose();
    _exampleCtrl.dispose();
    _batchCtrl.dispose();
    super.dispose();
  }

  Future<void> _searchCatalog({required bool reset}) async {
    if (!widget.controller.usesPersonalService || _searchingCatalog) return;
    final offset = reset ? 0 : _catalogNextOffset;
    if (!reset && offset == null) return;
    setState(() {
      _searchingCatalog = true;
      _error = null;
    });
    try {
      final page = await widget.controller.searchVocabCatalog(
        _catalogCtrl.text.trim(),
        limit: 20,
        offset: offset ?? 0,
      );
      if (!mounted) return;
      setState(() {
        _catalogSource = page.source;
        _catalogTotal = page.total;
        _catalogNextOffset = page.nextOffset;
        _catalogItems = reset
            ? page.items
            : [..._catalogItems, ...page.items];
        _searchingCatalog = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _searchingCatalog = false;
        _error = MemoryHttpException.describeError(error);
      });
    }
  }

  Future<void> _quickAddFromCatalog(CatalogWord entry) async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.controller.addVocab(
        word: entry.word,
        phonetic: entry.phonetic,
        meaningZh: entry.meaningZh,
        activeToday: _activeToday,
      );
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已加入词单：${entry.word}'),
          duration: const Duration(milliseconds: 1200),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = MemoryHttpException.describeError(error);
      });
    }
  }

  void _customizeFromCatalog(CatalogWord entry) {
    setState(() {
      _wordCtrl.text = entry.word;
      _phoneticCtrl.text = entry.phonetic;
      _meaningCtrl.text = entry.meaningZh;
      _exampleCtrl.clear();
      _mode = _AddVocabMode.single;
    });
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      if (_mode == _AddVocabMode.single) {
        final word = _wordCtrl.text.trim();
        final meaning = _meaningCtrl.text.trim();
        if (word.isEmpty) {
          setState(() => _submitting = false);
          return;
        }
        await widget.controller.addVocab(
          word: word,
          phonetic: _phoneticCtrl.text.trim(),
          meaningZh: meaning,
          exampleEn: _exampleCtrl.text.trim(),
          activeToday: _activeToday,
        );
        if (mounted) Navigator.of(context).pop();
        return;
      }

      final lines = _batchCtrl.text
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.isEmpty) {
        setState(() => _submitting = false);
        return;
      }

      for (final line in lines) {
        final entry = parseVocabularyLine(line);
        if (entry.word.isEmpty) continue;
        await widget.controller.addVocab(
          word: entry.word,
          meaningZh: entry.meaning,
          activeToday: _activeToday,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = MemoryHttpException.describeError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxH = MediaQuery.sizeOf(context).height * 0.86;
    final hasCatalog = widget.controller.usesPersonalService;
    final existingWords = widget.controller.vocab
        .map((v) => v.word.toLowerCase())
        .toSet();

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 24, 12, 12 + bottomInset),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 580, maxHeight: maxH),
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
                      Expanded(
                        child: Text(
                          '添加词汇',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      if (hasCatalog)
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: p.surface2,
                            borderRadius: BorderRadius.circular(VelaRadius.pill),
                            border: Border.all(color: p.borderSubtle),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _SegItem(
                                label: '考研词库',
                                selected: _mode == _AddVocabMode.catalog,
                                onTap: () => setState(
                                  () => _mode = _AddVocabMode.catalog,
                                ),
                              ),
                              _SegItem(
                                label: '单个',
                                selected: _mode == _AddVocabMode.single,
                                onTap: () => setState(
                                  () => _mode = _AddVocabMode.single,
                                ),
                              ),
                              _SegItem(
                                label: '批量',
                                selected: _mode == _AddVocabMode.batch,
                                onTap: () => setState(
                                  () => _mode = _AddVocabMode.batch,
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        _SegmentedToggle(
                          leftLabel: 'Single',
                          rightLabel: 'Batch',
                          leftSelected: _mode == _AddVocabMode.single,
                          onSelect: (single) => setState(
                            () => _mode = single
                                ? _AddVocabMode.single
                                : _AddVocabMode.batch,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (_error != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: p.vermilion.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(VelaRadius.module),
                        border: Border.all(
                          color: p.vermilion.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        _error!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: p.inkPrimary,
                        ),
                      ),
                    ),
                  ],
                  if (_mode == _AddVocabMode.catalog) ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey<String>('catalog_search_field'),
                            controller: _catalogCtrl,
                            textInputAction: TextInputAction.search,
                            onSubmitted: (_) => _searchCatalog(reset: true),
                            decoration: const InputDecoration(
                              hintText: '搜英文或中文释义（如 sustain / 坚持）',
                              prefixIcon: Icon(
                                PhosphorIconsRegular.magnifyingGlass,
                                size: 17,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        VelaButton(
                          label: '搜索',
                          compact: true,
                          loading: _searchingCatalog,
                          onPressed: () => _searchCatalog(reset: true),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_catalogSource.isNotEmpty)
                      Text(
                        '$_catalogSource · 命中 $_catalogTotal 词',
                        style: VelaTheme.mono(color: p.inkMuted, fontSize: 10),
                      ),
                    const SizedBox(height: 10),
                    if (_searchingCatalog && _catalogItems.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 20),
                        child: Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    else if (_catalogItems.isEmpty)
                      VelaSurfaceCard(
                        padding: const EdgeInsets.all(16),
                        color: p.surface2,
                        child: Text(
                          '词库未找到匹配项，可切换到「单个」添加自定义短语（如 put off）。',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      )
                    else ...[
                      ..._catalogItems.map((entry) {
                        final alreadyAdded = existingWords.contains(
                          entry.word.toLowerCase(),
                        );
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: VelaSurfaceCard(
                            padding: const EdgeInsets.all(12),
                            borderRadius: VelaRadius.module,
                            color: p.surface2,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Wrap(
                                        spacing: 8,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            entry.word,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium,
                                          ),
                                          if (entry.phonetic.isNotEmpty)
                                            Text(
                                              entry.phonetic,
                                              style: VelaTheme.mono(
                                                color: p.inkMuted,
                                                fontSize: 11,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (alreadyAdded)
                                      Text(
                                        '已在词单',
                                        style: VelaTheme.mono(
                                          color: p.jade,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  entry.meaningZh,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(color: p.inkSecondary),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    VelaButton(
                                      label: alreadyAdded ? '更新选中' : '加入词单',
                                      icon: PhosphorIconsRegular.plus,
                                      variant: VelaButtonVariant.primary,
                                      compact: true,
                                      onPressed: _submitting
                                          ? null
                                          : () => _quickAddFromCatalog(entry),
                                    ),
                                    VelaButton(
                                      label: '自定义义项',
                                      icon: PhosphorIconsRegular.pencilSimple,
                                      variant: VelaButtonVariant.ghost,
                                      compact: true,
                                      onPressed: () =>
                                          _customizeFromCatalog(entry),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                      if (_catalogNextOffset != null)
                        Center(
                          child: VelaButton(
                            label: '加载更多词条',
                            variant: VelaButtonVariant.secondary,
                            compact: true,
                            loading: _searchingCatalog,
                            onPressed: () => _searchCatalog(reset: false),
                          ),
                        ),
                    ],
                  ] else if (_mode == _AddVocabMode.single) ...[
                    TextField(
                      key: const ValueKey<String>('single_vocab_word'),
                      controller: _wordCtrl,
                      decoration: const InputDecoration(
                        labelText: '单词 / 短语',
                        hintText: 'put off',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _phoneticCtrl,
                      decoration: const InputDecoration(
                        labelText: '音标（可选）',
                        hintText: '/ˈeləkwənt/',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const ValueKey<String>('single_vocab_meaning'),
                      controller: _meaningCtrl,
                      decoration: const InputDecoration(
                        labelText: '中文释义（考研词留空可自动补全）',
                        hintText: '推迟',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _exampleCtrl,
                      decoration: const InputDecoration(
                        labelText: '例句（可选）',
                        hintText: 'She gave an eloquent summary of the project.',
                      ),
                    ),
                  ] else ...[
                    Text(
                      '每行一词，可用 - 分隔释义',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _batchCtrl,
                      minLines: 4,
                      maxLines: 7,
                      decoration: const InputDecoration(
                        hintText:
                            'eloquent - 表达清晰有感染力\nburnout - 倦怠耗竭\nunwind - 放松舒缓',
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: _activeToday,
                    onChanged: (v) => setState(() => _activeToday = v),
                    title: Text(
                      '加入今日对话',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (_mode != _AddVocabMode.catalog) ...[
                    const SizedBox(height: 12),
                    VelaButton(
                      label: _mode == _AddVocabMode.batch
                          ? 'Import Words'
                          : 'Save Word',
                      icon: PhosphorIconsRegular.check,
                      expand: true,
                      loading: _submitting,
                      onPressed: _submitting ? null : _submit,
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
