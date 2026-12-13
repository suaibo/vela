import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/vela_models.dart';
import '../services/memory_backend.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import '../widgets/add_vocab_sheet.dart';
import '../widgets/tactile_button.dart';
import '../widgets/vela_voyage_marks.dart';
import '../widgets/vocab_detail_sheet.dart';
import '../widgets/vocab_review_sheet.dart';

/// Page 3 — Vocab & Rhythm (V2 Tide & Lexicon).
/// Serene top tide cadence strip, single grouped hairline word sheet,
/// unboxed before/after polish diff, and borrowed phrases from Vela.
class VocabScreen extends StatefulWidget {
  const VocabScreen({super.key, required this.controller});

  final VelaController controller;

  @override
  State<VocabScreen> createState() => _VocabScreenState();
}

enum _VocabSubTab { lexicon, polish, borrowed }

class _VocabScreenState extends State<VocabScreen> {
  _VocabSubTab _subTab = _VocabSubTab.lexicon;
  bool _onlySavedPolish = false;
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

  String _formatSpoken(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    if (m == 0) return '${s}s';
    return '${m}m ${s.toString().padLeft(2, '0')}s';
  }

  String _chineseDayChar(String dateKey, bool isToday) {
    if (isToday) return '今';
    final parsed = DateTime.tryParse(dateKey);
    if (parsed == null) return '·';
    const map = <String>['一', '二', '三', '四', '五', '六', '日'];
    return map[(parsed.weekday - 1).clamp(0, 6)];
  }

  Future<void> _acceptBorrowed(BorrowedPhrase offer) async {
    if (_busyBorrowedIds.contains(offer.id)) return;
    setState(() => _busyBorrowedIds.add(offer.id));
    try {
      final term = await widget.controller.acceptBorrowedPhrase(offer.id);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已将「$term」加入词单')));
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

  void _openWordDetail(VelaController c, VocabItem item) {
    if (c.usesPersonalService && item.isSharedTarget) {
      showVocabDetailSheet(context, controller: c, item: item);
      return;
    }
    final p = context.vela;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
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
                            borderRadius: BorderRadius.circular(
                              VelaRadius.pill,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            item.word,
                            style: TextStyle(
                              fontFamily: VelaFonts.sans,
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                              color: p.inkPrimary,
                            ),
                          ),
                          if (item.phonetic.isNotEmpty) ...[
                            const SizedBox(width: 10),
                            Text(
                              item.phonetic,
                              style: VelaTheme.mono(
                                color: p.inkMuted,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        item.meaningZh.isEmpty ? '自定义表达' : item.meaningZh,
                        style: Theme.of(
                          context,
                        ).textTheme.bodyLarge?.copyWith(color: p.inkSecondary),
                      ),
                      if (item.exampleEn.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: p.surface2,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: p.borderSubtle),
                          ),
                          child: Text(
                            '“${item.exampleEn}”',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: p.inkPrimary,
                                  fontStyle: FontStyle.italic,
                                  height: 1.5,
                                ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: VelaButton(
                              label: item.activeToday ? '今天不练' : '今天练习',
                              variant: VelaButtonVariant.primary,
                              compact: true,
                              onPressed: () {
                                Navigator.of(ctx).pop();
                                c.toggleVocabActiveToday(item.id);
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          VelaButton(
                            label: item.status.labelZh,
                            variant: VelaButtonVariant.secondary,
                            compact: true,
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              c.cycleVocabStatus(item.id);
                            },
                          ),
                          const SizedBox(width: 6),
                          VelaIconButton(
                            icon: PhosphorIconsRegular.trash,
                            tooltip: '删除词汇',
                            size: 38,
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              c.deleteVocab(item.id);
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _openTideDetailSheet(VelaController c) {
    final p = context.vela;
    final today = c.todayProgress;
    final streak = c.currentStreakDays;
    final last7 = _lastSevenDays(c);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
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
                            borderRadius: BorderRadius.circular(
                              VelaRadius.pill,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '连续第 $streak 天',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '每日目标 ${c.settings.floorMinutes} 分钟或 3 轮 · 今日已聊 ${_formatSpoken(today.spokenSeconds)}（${today.turnsCount} 轮）',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        height: 82,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: List<Widget>.generate(last7.length, (i) {
                            final d = last7[i];
                            final isToday = i == last7.length - 1;
                            final barH =
                                (8.0 +
                                        (d.spokenSeconds / 900.0).clamp(
                                              0.0,
                                              1.0,
                                            ) *
                                            48.0)
                                    .roundToDouble();
                            return Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Container(
                                    width: 14,
                                    height: d.spokenSeconds > 0 ? barH : 6,
                                    decoration: BoxDecoration(
                                      color: d.floorMet
                                          ? p.markerInk
                                          : (d.spokenSeconds > 0
                                                ? p.inkPrimary
                                                : p.borderHighlight),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _chineseDayChar(d.dateKey, isToday),
                                    style: TextStyle(
                                      fontFamily: VelaFonts.sans,
                                      fontFamilyFallback: VelaFonts.cjkFallback,
                                      fontSize: 11,
                                      fontWeight: isToday
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: isToday
                                          ? p.inkPrimary
                                          : p.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  List<DailyProgress> _lastSevenDays(VelaController c) {
    if (c.dailyProgress.length >= 7) {
      return c.dailyProgress.sublist(c.dailyProgress.length - 7);
    }
    return c.dailyProgress;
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

        final today = c.todayProgress;
        final streak = c.currentStreakDays;
        final last7 = _lastSevenDays(c);
        final pendingCount = c.usesPersonalService
            ? c.pendingBorrowed.length
            : 0;
        final showBorrowedTab =
            c.usesPersonalService || c.pendingBorrowed.isNotEmpty;
        final effectiveSubTab =
            (!showBorrowedTab && _subTab == _VocabSubTab.borrowed)
            ? _VocabSubTab.lexicon
            : _subTab;

        final words = c.vocab;
        final header = Padding(
          padding: EdgeInsets.only(top: isDesktop ? 26 : 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Clean Editorial Header
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '词库',
                      style: TextStyle(
                        fontFamily: VelaFonts.sans,
                        fontFamilyFallback: VelaFonts.cjkFallback,
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.7,
                        color: p.inkPrimary,
                      ),
                    ),
                  ),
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
                    const SizedBox(width: 6),
                  ],
                  TactilePress(
                    key: const ValueKey<String>('vocab_review_btn'),
                    onTap: () {
                      if (c.usesPersonalService) {
                        showVocabReviewSheet(context, controller: c);
                      } else if (words.isNotEmpty) {
                        _openWordDetail(c, words.first);
                      }
                    },
                    borderRadius: BorderRadius.circular(VelaRadius.pill),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: p.surface2,
                        borderRadius: BorderRadius.circular(VelaRadius.pill),
                        border: Border.all(color: p.borderSubtle),
                      ),
                      child: Text(
                        '复习',
                        style: TextStyle(
                          fontFamily: VelaFonts.sans,
                          fontFamilyFallback: VelaFonts.cjkFallback,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.inkPrimary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TactilePress(
                    key: const ValueKey<String>('vocab_add_btn'),
                    onTap: () => showAddVocabSheet(context, controller: c),
                    borderRadius: BorderRadius.circular(VelaRadius.pill),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: p.ctaBackground,
                        borderRadius: BorderRadius.circular(VelaRadius.pill),
                      ),
                      child: Text(
                        '+ 加词',
                        style: TextStyle(
                          fontFamily: VelaFonts.sans,
                          fontFamilyFallback: VelaFonts.cjkFallback,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.ctaForeground,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // 2. Serene Unboxed Tide Cadence Strip (Atoms-inspired)
              TactilePress(
                key: const ValueKey<String>('vocab_tide_strip'),
                onTap: () => _openTideDetailSheet(c),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: p.borderSubtle.withValues(alpha: p.isDark ? 0.65 : 0.9),
                      ),
                      bottom: BorderSide(
                        color: p.borderSubtle.withValues(alpha: p.isDark ? 0.65 : 0.9),
                      ),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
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
                                  '连续',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '$streak',
                                  style: TextStyle(
                                    fontFamily: VelaFonts.sans,
                                    fontSize: 30,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -1.0,
                                    height: 1.0,
                                    color: p.inkPrimary,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '天',
                                  style: TextStyle(
                                    fontFamily: VelaFonts.sans,
                                    fontFamilyFallback: VelaFonts.cjkFallback,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: p.inkSecondary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              streak == 0 && today.spokenSeconds == 0
                                  ? '开聊第一场后开始记录'
                                  : '今日 ${_formatSpoken(today.spokenSeconds)}',
                              style: streak == 0 && today.spokenSeconds == 0
                                  ? Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: p.inkMuted,
                                      fontSize: 12,
                                    )
                                  : VelaTheme.mono(
                                      color: today.floorMet
                                          ? p.markerInk
                                          : p.inkMuted,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                            ),
                          ],
                        ),
                      ),
                      if (last7.isNotEmpty)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: List<Widget>.generate(last7.length, (i) {
                            final d = last7[i];
                            final isToday = i == last7.length - 1;
                            final barH = d.spokenSeconds > 0
                                ? math.max(
                                    8.0,
                                    (d.spokenSeconds / 600.0).clamp(0.0, 1.0) *
                                        30.0,
                                  )
                                : 5.0;
                            return Padding(
                              padding: EdgeInsets.only(left: i == 0 ? 0 : 8),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 5,
                                    height: barH,
                                    decoration: BoxDecoration(
                                      color: d.floorMet
                                          ? p.markerInk
                                          : (d.spokenSeconds > 0
                                                ? p.inkSecondary
                                                : p.borderHighlight),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    _chineseDayChar(d.dateKey, isToday),
                                    style: TextStyle(
                                      fontFamily: VelaFonts.sans,
                                      fontFamilyFallback: VelaFonts.cjkFallback,
                                      fontSize: 10,
                                      fontWeight: isToday
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: isToday
                                          ? p.inkPrimary
                                          : p.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // 3. Editorial Underline Sub-Tabs (horizontally scrollable for 1.5x+ font scale)
              Container(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: p.borderSubtle, width: 1),
                  ),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _VocabSubTabBtn(
                        key: const ValueKey<String>('vocab_subtab_lexicon'),
                        label: '今日词单',
                        count:
                            '${words.where((word) => word.activeToday).length}/${words.length}',
                        selected: effectiveSubTab == _VocabSubTab.lexicon,
                        onTap: () =>
                            setState(() => _subTab = _VocabSubTab.lexicon),
                      ),
                      const SizedBox(width: 20),
                      _VocabSubTabBtn(
                        key: const ValueKey<String>('vocab_subtab_polish'),
                        label: '地道表达',
                        count: '${c.polishCards.length}',
                        selected: effectiveSubTab == _VocabSubTab.polish,
                        onTap: () =>
                            setState(() => _subTab = _VocabSubTab.polish),
                      ),
                      if (showBorrowedTab) ...[
                        const SizedBox(width: 20),
                        _VocabSubTabBtn(
                          key: const ValueKey<String>('vocab_subtab_borrowed'),
                          label: '待收表达',
                          showDot: pendingCount > 0,
                          selected: effectiveSubTab == _VocabSubTab.borrowed,
                          onTap: () =>
                              setState(() => _subTab = _VocabSubTab.borrowed),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
        return SafeArea(
          bottom: false,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: isDesktop ? 32 : 20),
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: header),
                if (effectiveSubTab == _VocabSubTab.lexicon) ...[
                  if (c.loadingVocab || c.vocabUnavailable)
                    SliverToBoxAdapter(
                      child: Center(
                        child: c.loadingVocab
                            ? const Text('正在加载词单…')
                            : Column(
                                children: [
                                  Text(
                                    words.isEmpty
                                        ? '连不上个人服务，请检查连接。'
                                        : '更新失败，显示上次的词单。',
                                  ),
                                  TextButton(
                                    onPressed: c.refreshSharedVocab,
                                    child: const Text('重试'),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  if (words.isNotEmpty ||
                      (!c.loadingVocab && !c.vocabUnavailable))
                    ..._buildLexiconSlivers(context, c, p, words),
                ] else
                  SliverToBoxAdapter(
                    child: effectiveSubTab == _VocabSubTab.polish
                        ? _buildPolishList(context, c, p)
                        : _buildBorrowedList(context, c, p),
                  ),
                SliverToBoxAdapter(
                  child: SizedBox(height: isDesktop ? 44 : 112),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildLexiconSlivers(
    BuildContext context,
    VelaController c,
    VelaPalette p,
    List<VocabItem> words,
  ) {
    if (words.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 36),
            child: Column(
              children: [
                const VelaHarborEmptyMark(size: 76),
                const SizedBox(height: 12),
                Text(
                  '点「+ 加词」选一个想练的词',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ),
      ];
    }

    final usedWords = words
        .where((w) => w.spokenCount > 0 || w.assistantSessions > 0)
        .toList(growable: false);
    final unusedWords = words
        .where((w) => w.spokenCount == 0 && w.assistantSessions == 0)
        .toList(growable: false);

    Widget buildTogglePill(VocabItem item) {
      return TactilePress(
        key: ValueKey<String>('lex_toggle_${item.word}'),
        onTap: () => c.toggleVocabActiveToday(item.id),
        selected: item.activeToday,
        borderRadius: BorderRadius.circular(VelaRadius.pill),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: item.activeToday ? p.markerBg : p.surface2,
            borderRadius: BorderRadius.circular(VelaRadius.pill),
            border: Border.all(
              color: item.activeToday ? p.markerBorder : p.borderSubtle,
            ),
          ),
          child: Text(
            item.activeToday ? '今天练' : '已暂停',
            style: TextStyle(
              fontFamily: VelaFonts.sans,
              fontFamilyFallback: VelaFonts.cjkFallback,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: item.activeToday ? p.markerInk : p.inkMuted,
            ),
          ),
        ),
      );
    }

    Widget buildSeedTag(VocabItem item) {
      return Container(
        key: ValueKey<String>('seed_badge_${item.id}'),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
        decoration: BoxDecoration(
          color: p.surface2,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: p.borderSubtle),
        ),
        child: Text(
          '示例',
          style: TextStyle(
            fontFamily: VelaFonts.sans,
            fontFamilyFallback: VelaFonts.cjkFallback,
            fontSize: 10,
            fontWeight: FontWeight.w500,
            color: p.inkMuted,
          ),
        ),
      );
    }

    return [
      if (usedWords.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              '已在对话中用过',
              style: TextStyle(
                fontFamily: VelaFonts.sans,
                fontFamilyFallback: VelaFonts.cjkFallback,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: p.inkSecondary,
              ),
            ),
          ),
        ),
        SliverList.builder(
          itemCount: usedWords.length,
          itemBuilder: (context, i) {
            final item = usedWords[i];
            final evidenceText = !item.isSharedTarget
                ? '本机提及 ${item.spokenCount} 次'
                : item.spokenCount > 0
                ? '我用过 ${item.spokenCount} 场'
                : '搭子用过 ${item.assistantSessions} 场';
            return Container(
              margin: EdgeInsets.only(
                bottom: i == usedWords.length - 1 ? 0 : 10,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: p.surface1,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: p.markerBorder.withValues(alpha: p.isDark ? 0.72 : 0.85),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TactilePress(
                          key: ValueKey<String>('vocab_detail_${item.word}'),
                          onTap: () => _openWordDetail(c, item),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 7,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    item.word,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: VelaFonts.sans,
                                      fontSize: 16.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.25,
                                      color: p.inkPrimary,
                                    ),
                                  ),
                                  if (item.id.startsWith('seed_'))
                                    buildSeedTag(item),
                                ],
                              ),
                              if (item.meaningZh.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  item.meaningZh,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(color: p.inkSecondary),
                                ),
                              ],
                              if (item.exampleEn.trim().isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  '例句 · ${item.exampleEn.trim()}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: p.inkPrimary.withValues(
                                          alpha: p.isDark ? 0.88 : 0.9,
                                        ),
                                        fontStyle: FontStyle.italic,
                                        fontSize: 13,
                                        height: 1.45,
                                      ),
                                ),
                              ],
                              const SizedBox(height: 7),
                              Text(
                                evidenceText,
                                style: TextStyle(
                                  fontFamily: VelaFonts.sans,
                                  fontFamilyFallback: VelaFonts.cjkFallback,
                                  color: p.markerInk,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      buildTogglePill(item),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
        if (unusedWords.isNotEmpty)
          const SliverToBoxAdapter(child: SizedBox(height: 18)),
      ],
      if (unusedWords.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              '还没在对话中用过',
              style: TextStyle(
                fontFamily: VelaFonts.sans,
                fontFamilyFallback: VelaFonts.cjkFallback,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: p.inkSecondary,
              ),
            ),
          ),
        ),
        DecoratedSliver(
          decoration: BoxDecoration(
            color: p.isDark ? p.surface1.withValues(alpha: 0.84) : p.surface1,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: p.borderSubtle.withValues(alpha: p.isDark ? 0.6 : 0.88),
            ),
          ),
          sliver: SliverList.builder(
            itemCount: unusedWords.length,
            itemBuilder: (context, i) {
              final item = unusedWords[i];
              final isLast = i == unusedWords.length - 1;
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  border: isLast
                      ? null
                      : Border(
                          bottom: BorderSide(
                            color: p.borderSubtle.withValues(
                              alpha: p.isDark ? 0.58 : 0.85,
                            ),
                          ),
                        ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: TactilePress(
                        key: ValueKey<String>('vocab_detail_${item.word}'),
                        onTap: () => _openWordDetail(c, item),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 7,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  item.word,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: VelaFonts.sans,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -0.2,
                                    color: p.inkPrimary,
                                  ),
                                ),
                                if (item.id.startsWith('seed_'))
                                  buildSeedTag(item),
                              ],
                            ),
                            if (item.meaningZh.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                item.meaningZh,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: p.inkSecondary),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    buildTogglePill(item),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    ];
  }

  Widget _buildPolishList(
    BuildContext context,
    VelaController c,
    VelaPalette p,
  ) {
    final cards = _onlySavedPolish
        ? c.polishCards.where((e) => e.saved).toList()
        : c.polishCards;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              _onlySavedPolish ? '已收藏' : '表达对比',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const Spacer(),
            TactilePress(
              onTap: () => setState(() => _onlySavedPolish = !_onlySavedPolish),
              borderRadius: BorderRadius.circular(VelaRadius.pill),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: _onlySavedPolish ? p.markerBg : p.surface2,
                  borderRadius: BorderRadius.circular(VelaRadius.pill),
                  border: Border.all(
                    color: _onlySavedPolish ? p.markerBorder : p.borderSubtle,
                  ),
                ),
                child: Text(
                  _onlySavedPolish ? '只看收藏' : '全部 (${c.polishCards.length})',
                  style: TextStyle(
                    fontFamily: VelaFonts.sans,
                    fontFamilyFallback: VelaFonts.cjkFallback,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: _onlySavedPolish ? p.markerInk : p.inkSecondary,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (cards.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Column(
              children: [
                const VelaHarborEmptyMark(size: 72),
                const SizedBox(height: 10),
                Text(
                  _onlySavedPolish ? '还没有收藏' : '还没有表达建议',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          )
        else
          Column(
            children: cards.map((card) {
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 15),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: p.borderSubtle)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      card.youSaid,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: p.inkMuted,
                        decoration: TextDecoration.lineThrough,
                        decorationColor: p.inkMuted.withValues(alpha: 0.6),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      card.nativeWay,
                      style: TextStyle(
                        fontFamily: VelaFonts.sans,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        height: 1.42,
                        letterSpacing: -0.2,
                        color: p.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      card.whyBetter,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: p.inkSecondary,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        TactilePress(
                          onTap: () {
                            Clipboard.setData(
                              ClipboardData(text: card.nativeWay),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('已复制'),
                                duration: Duration(milliseconds: 1100),
                              ),
                            );
                          },
                          borderRadius: BorderRadius.circular(VelaRadius.pill),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: p.surface2,
                              borderRadius: BorderRadius.circular(
                                VelaRadius.pill,
                              ),
                              border: Border.all(color: p.borderSubtle),
                            ),
                            child: Text(
                              '复制表达',
                              style: TextStyle(
                                fontFamily: VelaFonts.sans,
                                fontFamilyFallback: VelaFonts.cjkFallback,
                                fontSize: 11.5,
                                color: p.inkSecondary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TactilePress(
                          onTap: () => c.toggleSavePolishCard(card.id),
                          selected: card.saved,
                          borderRadius: BorderRadius.circular(VelaRadius.pill),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: card.saved ? p.markerBg : p.surface2,
                              borderRadius: BorderRadius.circular(
                                VelaRadius.pill,
                              ),
                              border: Border.all(
                                color: card.saved
                                    ? p.markerBorder
                                    : p.borderSubtle,
                              ),
                            ),
                            child: Text(
                              card.saved ? '已收藏' : '收藏',
                              style: TextStyle(
                                fontFamily: VelaFonts.sans,
                                fontFamilyFallback: VelaFonts.cjkFallback,
                                fontSize: 11.5,
                                fontWeight: card.saved
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: card.saved
                                    ? p.markerInk
                                    : p.inkSecondary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
      ],
    );
  }

  Widget _buildBorrowedList(
    BuildContext context,
    VelaController c,
    VelaPalette p,
  ) {
    final offers = c.usesPersonalService
        ? c.pendingBorrowed
        : const <BorrowedPhrase>[];
    if (offers.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 34),
        child: Column(
          children: [
            const VelaHarborEmptyMark(size: 72),
            const SizedBox(height: 12),
            Text('没有待收表达', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              '卡住时可以问搭子「这句英语怎么说？」',
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(height: 1.5),
            ),
          ],
        ),
      );
    }

    return Column(
      children: offers.map((offer) {
        final busy = _busyBorrowedIds.contains(offer.id);
        final showTerm =
            offer.term.trim().toLowerCase() !=
            offer.fragment.trim().toLowerCase();
        return Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: p.borderSubtle)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      offer.fragment,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      showTerm ? '搭子提供 · ${offer.term}' : '搭子提供',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              VelaButton(
                label: busy ? '…' : '加入',
                variant: VelaButtonVariant.primary,
                compact: true,
                onPressed: busy ? null : () => _acceptBorrowed(offer),
              ),
              const SizedBox(width: 6),
              VelaButton(
                label: '忽略',
                variant: VelaButtonVariant.ghost,
                compact: true,
                onPressed: busy ? null : () => _dismissBorrowed(offer),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _VocabSubTabBtn extends StatelessWidget {
  const _VocabSubTabBtn({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
    this.showDot = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? count;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return TactilePress(
      onTap: onTap,
      selected: selected,
      child: Container(
        padding: const EdgeInsets.only(top: 4, bottom: 10),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? p.inkPrimary : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontFamily: VelaFonts.sans,
                fontFamilyFallback: VelaFonts.cjkFallback,
                fontSize: 13.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? p.inkPrimary : p.inkMuted,
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 5),
              Text(
                count!,
                style: VelaTheme.mono(
                  color: selected ? p.inkSecondary : p.inkMuted,
                  fontSize: 11,
                ),
              ),
            ],
            if (showDot) ...[
              const SizedBox(width: 5),
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: p.dangerFill,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
