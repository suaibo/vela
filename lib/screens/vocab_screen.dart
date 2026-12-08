import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/vela_models.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import '../widgets/native_polish_drawer.dart';
import '../widgets/specular_glass.dart';
import '../widgets/tactile_button.dart';
import '../widgets/vela_lottie_orb.dart';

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
                const SizedBox(height: 26),

                // 2. Active Vocab Section Header
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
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
                        borderRadius: BorderRadius.circular(VelaRadius.pill),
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
                    const Spacer(),
                    VelaButton(
                      label: 'Add Words',
                      icon: PhosphorIconsRegular.plus,
                      variant: VelaButtonVariant.primary,
                      compact: true,
                      onPressed: _openAddVocabSheet,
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
          ClipRRect(
            borderRadius: BorderRadius.circular(VelaRadius.pill),
            child: Container(
              height: 7,
              color: p.surface2,
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: progress.clamp(0.04, 1.0),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 280),
                  decoration: BoxDecoration(
                    color: floorMet ? p.jade : p.accent,
                    borderRadius: BorderRadius.circular(VelaRadius.pill),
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

              return Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 56,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 240),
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
  });

  final VocabItem item;
  final VoidCallback onToggleActive;
  final VoidCallback onCycleStatus;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final (statusColor, statusText) = switch (item.status) {
      VocabStatus.queued => (p.inkMuted, 'QUEUED'),
      VocabStatus.spokenInChat => (p.cyan, 'SPOKEN ×${item.spokenCount}'),
      VocabStatus.naturalized => (p.jade, 'NATURALIZED ×${item.spokenCount}'),
    };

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
              ),
              Switch.adaptive(
                value: item.activeToday,
                onChanged: (_) => onToggleActive(),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            item.meaningZh,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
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
              if (item.activeToday)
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
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    PhosphorIconsRegular.trash,
                    size: 16,
                    color: p.inkMuted,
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

class _AddVocabSheetState extends State<_AddVocabSheet> {
  bool _batchMode = false;
  final TextEditingController _wordCtrl = TextEditingController();
  final TextEditingController _phoneticCtrl = TextEditingController();
  final TextEditingController _meaningCtrl = TextEditingController();
  final TextEditingController _exampleCtrl = TextEditingController();
  final TextEditingController _batchCtrl = TextEditingController();
  bool _activeToday = true;

  @override
  void dispose() {
    _wordCtrl.dispose();
    _phoneticCtrl.dispose();
    _meaningCtrl.dispose();
    _exampleCtrl.dispose();
    _batchCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_batchMode) {
      final word = _wordCtrl.text.trim();
      final meaning = _meaningCtrl.text.trim();
      if (word.isEmpty) return;
      await widget.controller.addVocab(
        word: word,
        phonetic: _phoneticCtrl.text.trim(),
        meaningZh: meaning.isEmpty ? '高频口语词汇' : meaning,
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
    if (lines.isEmpty) return;

    for (final line in lines) {
      final parts = line.split(RegExp(r'\s*[-—:：|]\s*'));
      final word = parts.first.trim();
      if (word.isEmpty) continue;
      final meaning = parts.length > 1 ? parts.sublist(1).join(' · ') : '口语激活词';
      await widget.controller.addVocab(
        word: word,
        meaningZh: meaning,
        activeToday: _activeToday,
      );
    }
    if (mounted) Navigator.of(context).pop();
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
          constraints: const BoxConstraints(maxWidth: 560),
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
                      _SegmentedToggle(
                        leftLabel: 'Single',
                        rightLabel: 'Batch',
                        leftSelected: !_batchMode,
                        onSelect: (single) =>
                            setState(() => _batchMode = !single),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (!_batchMode) ...[
                    TextField(
                      controller: _wordCtrl,
                      decoration: const InputDecoration(
                        labelText: '单词 / 短语',
                        hintText: 'eloquent',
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
                      controller: _meaningCtrl,
                      decoration: const InputDecoration(
                        labelText: '中文释义',
                        hintText: '表达清晰有感染力的',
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
                  const SizedBox(height: 12),
                  VelaButton(
                    label: _batchMode ? 'Import Words' : 'Save Word',
                    icon: PhosphorIconsRegular.check,
                    expand: true,
                    onPressed: _submit,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
