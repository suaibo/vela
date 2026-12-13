import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/vela_models.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import '../widgets/create_fact_dialog.dart';
import '../widgets/personal_fact_sheet.dart';
import '../widgets/shared_logbook_sheet.dart';
import '../widgets/specular_glass.dart';
import '../widgets/tactile_button.dart';
import '../widgets/vela_voyage_marks.dart';

/// Page 2 — Memory Vault (V2 Voyage Logbook).
/// Unboxed editorial prose anchors, 5-Minute-Journal date-stamp logbook,
/// and Personal Service cloud fact hairline ledger.
class MemoryScreen extends StatefulWidget {
  const MemoryScreen({
    super.key,
    required this.controller,
  });

  final VelaController controller;

  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

enum _MemorySubTab { anchors, logbook, facts }

class _MemoryScreenState extends State<MemoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  bool _searchOpen = false;
  String _searchQuery = '';
  _MemorySubTab _subTab = _MemorySubTab.anchors;

  @override
  void initState() {
    super.initState();
    if (widget.controller.usesPersonalService) {
      _subTab = _MemorySubTab.facts;
    }
    widget.controller.addListener(_ensurePersonalFacts);
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensurePersonalFacts());
  }

  @override
  void didUpdateWidget(covariant MemoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_ensurePersonalFacts);
      widget.controller.addListener(_ensurePersonalFacts);
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensurePersonalFacts());
    }
  }

  void _ensurePersonalFacts() {
    final c = widget.controller;
    if (c.usesPersonalService &&
        !c.hasLoadedFacts &&
        !c.isLoadingFacts &&
        c.factsError == null) {
      c.refreshPersonalFacts();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_ensurePersonalFacts);
    _searchController.dispose();
    super.dispose();
  }

  List<MemoryItem> _filteredMemories(List<MemoryItem> all) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return all;
    return all.where((m) {
      return m.title.toLowerCase().contains(q) ||
          m.content.toLowerCase().contains(q) ||
          m.category.labelZh.toLowerCase().contains(q) ||
          m.category.labelEn.toLowerCase().contains(q);
    }).toList();
  }

  List<ConversationEpisode> _filteredEpisodes(List<ConversationEpisode> all) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return all;
    return all.where((ep) {
      return ep.title.toLowerCase().contains(q) ||
          ep.summary.toLowerCase().contains(q) ||
          ep.moodTag.toLowerCase().contains(q);
    }).toList();
  }

  List<PersonalFact> _filteredFacts(List<PersonalFact> all) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return all;
    return all.where((f) {
      return f.displayLabelZh.toLowerCase().contains(q) ||
          f.key.toLowerCase().contains(q) ||
          f.displayValueZh.toLowerCase().contains(q) ||
          (f.value ?? '').toLowerCase().contains(q) ||
          f.provenanceLabelZh.toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _openMemoryEditor([MemoryItem? existing]) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _MemoryEditorSheet(
        controller: widget.controller,
        existing: existing,
      ),
    );
  }

  Future<void> _openMemoryDetailSheet(MemoryItem item) async {
    final c = widget.controller;
    final p = context.vela;
    final dateStr = DateFormat('MM-dd').format(item.updatedAt.toLocal());

    await showModalBottomSheet<void>(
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
                            borderRadius: BorderRadius.circular(VelaRadius.pill),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        item.title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${item.category.labelZh} · 更新于 $dateStr',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: p.surface2,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: p.borderSubtle),
                        ),
                        child: Text(
                          item.content,
                          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                            height: 1.55,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: VelaButton(
                              label: item.pinned ? '取消置顶' : '设为置顶',
                              icon: item.pinned
                                  ? PhosphorIconsFill.pushPin
                                  : PhosphorIconsRegular.pushPin,
                              variant: VelaButtonVariant.secondary,
                              compact: true,
                              onPressed: () {
                                Navigator.of(ctx).pop();
                                c.togglePinMemory(item.id);
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: VelaButton(
                              label: '编辑',
                              icon: PhosphorIconsRegular.pencilSimple,
                              variant: VelaButtonVariant.secondary,
                              compact: true,
                              onPressed: () {
                                Navigator.of(ctx).pop();
                                _openMemoryEditor(item);
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          VelaIconButton(
                            icon: PhosphorIconsRegular.trash,
                            tooltip: '删除记忆',
                            size: 38,
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              c.deleteMemory(item.id);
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final p = context.vela;
        final width = MediaQuery.sizeOf(context).width;
        final isDesktop = width >= 768;

        final showCloudFacts = c.usesPersonalService;
        final effectiveSubTab =
            (!showCloudFacts && _subTab == _MemorySubTab.facts)
            ? _MemorySubTab.anchors
            : _subTab;
        final addCloud =
            effectiveSubTab == _MemorySubTab.facts && c.usesPersonalService;
        final storageLabel = c.usesPersonalService ? '已配置' : '单机';
        final storageSub = c.usesPersonalService ? '个人服务' : '存储模式';

        final header = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Clean Editorial Header (zero eyebrow / dot clutter)
            Row(
              children: [
                Expanded(
                  child: Text(
                    '记忆',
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
                VelaIconButton(
                  key: const ValueKey<String>('memory_search_toggle'),
                  icon: PhosphorIconsRegular.magnifyingGlass,
                  tooltip: '搜索记忆',
                  size: 36,
                  borderless: true,
                  active: _searchOpen,
                  activeColor: p.inkPrimary,
                  onPressed: () {
                    setState(() {
                      _searchOpen = !_searchOpen;
                      if (!_searchOpen) {
                        _searchController.clear();
                        _searchQuery = '';
                      }
                    });
                  },
                ),
                const SizedBox(width: 6),
                TactilePress(
                  key: const ValueKey<String>('memory_add_btn'),
                  onTap: () async {
                    if (!addCloud) {
                      _openMemoryEditor();
                      return;
                    }
                    final saved = await showDialog<bool>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => CreateFactDialog(controller: c),
                    );
                    if (saved == true && mounted) {
                      _searchController.clear();
                      setState(() => _searchQuery = '');
                    }
                  },
                  semanticLabel: addCloud ? '新增云端事实' : '新增本机记忆',
                  borderRadius: BorderRadius.circular(VelaRadius.pill),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: p.ctaBackground,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      PhosphorIconsRegular.plus,
                      size: 17,
                      color: p.ctaForeground,
                    ),
                  ),
                ),
              ],
            ),

            // On-demand whisper search bar
            AnimatedSize(
              duration: VelaMotion.resolve(context, VelaMotion.normal),
              curve: Curves.easeOutCubic,
              child: _searchOpen
                  ? Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: TextField(
                        controller: _searchController,
                        onChanged: (v) => setState(() => _searchQuery = v),
                        decoration: InputDecoration(
                          hintText: '搜索记忆或通话…',
                          prefixIcon: Icon(
                            PhosphorIconsRegular.magnifyingGlass,
                            size: 17,
                            color: p.inkMuted,
                          ),
                          suffixIcon: _searchQuery.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: '清空搜索',
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                  icon: Icon(
                                    PhosphorIconsRegular.x,
                                    size: 16,
                                    color: p.inkMuted,
                                  ),
                                ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            const SizedBox(height: 16),

            // 2. Telemetry Strip only when Personal Service is enabled
            if (c.usesPersonalService) ...[
              Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: p.borderSubtle),
                    bottom: BorderSide(color: p.borderSubtle),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _TelemetryStat(
                        value: '${c.pinnedMemories.length}',
                        label: '已置顶',
                      ),
                    ),
                    Container(width: 1, height: 26, color: p.borderSubtle),
                    Expanded(
                      child: _TelemetryStat(
                        value: '${c.episodes.length}',
                        label: '本机通话',
                      ),
                    ),
                    Container(width: 1, height: 26, color: p.borderSubtle),
                    Expanded(
                      child: _TelemetryStat(
                        value: storageLabel,
                        label: storageSub,
                        accent: true,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // 3. Editorial Underline Sub-Tabs (horizontally scrollable for 1.5x+ font scale)
            Container(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: p.borderSubtle.withValues(alpha: p.isDark ? 0.65 : 0.9),
                    width: 1,
                  ),
                ),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _EditorialSubTab(
                      key: const ValueKey<String>('mem_subtab_anchors'),
                      label: '${c.settings.companionName} 记得',
                      selected: effectiveSubTab == _MemorySubTab.anchors,
                      onTap: () =>
                          setState(() => _subTab = _MemorySubTab.anchors),
                    ),
                    const SizedBox(width: 22),
                    _EditorialSubTab(
                      key: const ValueKey<String>('mem_subtab_logbook'),
                      label: '通话记录',
                      selected: effectiveSubTab == _MemorySubTab.logbook,
                      onTap: () =>
                          setState(() => _subTab = _MemorySubTab.logbook),
                    ),
                    if (showCloudFacts) ...[
                      const SizedBox(width: 22),
                      _EditorialSubTab(
                        key: const ValueKey<String>('mem_subtab_facts'),
                        label: '云端事实',
                        selected: effectiveSubTab == _MemorySubTab.facts,
                        onTap: () {
                          setState(() => _subTab = _MemorySubTab.facts);
                          _ensurePersonalFacts();
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
          ],
        );

        return SafeArea(
          bottom: false,
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  isDesktop ? 32 : 20,
                  isDesktop ? 26 : 12,
                  isDesktop ? 32 : 20,
                  isDesktop ? 44 : 112,
                ),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(child: header),
                    if (effectiveSubTab == _MemorySubTab.anchors)
                      ..._buildAnchorSlivers(c)
                    else if (effectiveSubTab == _MemorySubTab.logbook) ...[
                      if (c.usesPersonalService)
                        SliverToBoxAdapter(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: () => showModalBottomSheet<void>(
                                context: context,
                                isScrollControlled: true,
                                useSafeArea: true,
                                backgroundColor: p.surface1,
                                builder: (_) =>
                                    SharedLogbookSheet(controller: c),
                              ),
                              icon: const Icon(
                                PhosphorIconsRegular.cloud,
                                size: 18,
                              ),
                              label: const Text('跨设备通话与进度'),
                            ),
                          ),
                        ),
                      _buildLogbookView(context, c, p),
                    ] else
                      SliverToBoxAdapter(
                        child: _buildCloudFactsView(context, c, p),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _buildAnchorSlivers(VelaController c) {
    final filtered = _filteredMemories(c.memories);
    final pinned = filtered.where((m) => m.pinned).toList();
    final others = filtered.where((m) => !m.pinned).toList();

    if (filtered.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 36),
            child: Column(
              children: [
                const VelaHarborEmptyMark(size: 76),
                const SizedBox(height: 12),
                Text(
                  _searchQuery.isNotEmpty ? '没找到相关记忆' : '还没有记忆',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 14),
                VelaButton(
                  label: _searchQuery.isNotEmpty ? '清空搜索' : '添加记忆',
                  variant: VelaButtonVariant.secondary,
                  compact: true,
                  onPressed: _searchQuery.isNotEmpty
                      ? () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        }
                      : () => _openMemoryEditor(),
                ),
              ],
            ),
          ),
        ),
      ];
    }

    final ordered = <MemoryItem>[...pinned, ...others];
    final p = context.vela;
    final showSeedBar = _searchQuery.isEmpty && c.seedMemoryCount > 0;
    final latestEpisode =
        _searchQuery.isEmpty && c.episodes.isNotEmpty ? c.episodes.first : null;

    return [
      if (showSeedBar)
        SliverToBoxAdapter(
          child: Container(
            key: const ValueKey<String>('memory_seed_clear_bar'),
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            decoration: BoxDecoration(
              color: p.isDark
                  ? p.inkPrimary.withValues(alpha: 0.03)
                  : p.surface1,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: p.borderSubtle.withValues(alpha: p.isDark ? 0.6 : 0.85),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '以下含预置示例，首次真实聊天后可随时一键清空',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: p.inkSecondary,
                      height: 1.4,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                VelaButton(
                  key: const ValueKey<String>('memory_seed_clear_btn'),
                  label: '清空示例',
                  variant: VelaButtonVariant.secondary,
                  compact: true,
                  onPressed: () async {
                    await c.clearSeedDataOnly();
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已清空预置示例数据')),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: _WarmSectionHead(
            title: '关于你的习惯与偏好',
            trailing: '点按可编辑',
          ),
        ),
      ),
      DecoratedSliver(
        decoration: BoxDecoration(
          color: p.surface1,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: p.borderSubtle.withValues(alpha: p.isDark ? 0.65 : 0.88),
          ),
        ),
        sliver: SliverList.builder(
          itemCount: ordered.length,
          itemBuilder: (context, index) {
            final item = ordered[index];
            return _MemoryProseRow(
              item: item,
              isLast: index == ordered.length - 1,
              onTap: () => _openMemoryDetailSheet(item),
            );
          },
        ),
      ),
      if (latestEpisode != null) ...[
        const SliverToBoxAdapter(child: SizedBox(height: 20)),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _WarmSectionHead(
              title: latestEpisode.id.startsWith('seed_') ? '对话示例' : '上次聊到',
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: _LastTalkHighlightCard(
            episode: latestEpisode,
            onTap: () => setState(() => _subTab = _MemorySubTab.logbook),
          ),
        ),
      ],
      if (!c.usesPersonalService)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Text(
              '记忆仅存于本机，可在「设置 · 高级与数据」中按需开启跨设备同步',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: p.inkMuted,
                fontSize: 11.5,
              ),
            ),
          ),
        ),
    ];
  }

  Widget _buildLogbookView(
    BuildContext context,
    VelaController c,
    VelaPalette p,
  ) {
    final episodes = _filteredEpisodes(c.episodes);
    if (episodes.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 36),
          child: Column(
            children: [
              const VelaHarborEmptyMark(size: 76),
              const SizedBox(height: 12),
              Text(
                _searchQuery.isNotEmpty ? '没找到相关通话' : '还没有通话记录',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      );
    }

    return SliverList.builder(
      itemCount: episodes.length,
      itemBuilder: (context, index) => _LogbookTimelineEntry(
        episode: episodes[index],
        showThread: index < episodes.length - 1,
      ),
    );
  }

  Widget _buildCloudFactsView(
    BuildContext context,
    VelaController c,
    VelaPalette p,
  ) {
    if (!c.usesPersonalService) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Column(
          children: [
            const VelaHarborEmptyMark(size: 72),
            const SizedBox(height: 12),
            Text(
              '未连接个人记忆服务',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              '在「设置」中连接个人记忆服务，即可查看云端事实。',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                height: 1.55,
              ),
            ),
          ],
        ),
      );
    }

    final facts = _filteredFacts(c.personalFacts);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              '共 ${c.personalFacts.length} 条事实',
              style: VelaTheme.mono(color: p.inkMuted, fontSize: 11),
            ),
            const Spacer(),
            TactilePress(
              onTap: () => c.refreshPersonalFacts(
                includeWithdrawn: !c.includeWithdrawnFacts,
              ),
              borderRadius: BorderRadius.circular(VelaRadius.pill),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: c.includeWithdrawnFacts ? p.markerBg : p.surface2,
                  borderRadius: BorderRadius.circular(VelaRadius.pill),
                  border: Border.all(
                    color: c.includeWithdrawnFacts
                        ? p.markerBorder
                        : p.borderSubtle,
                  ),
                ),
                child: Text(
                  c.includeWithdrawnFacts ? '含已撤回' : '仅当前有效',
                  style: TextStyle(
                    fontFamily: VelaFonts.sans,
                    fontFamilyFallback: VelaFonts.cjkFallback,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: c.includeWithdrawnFacts
                        ? p.markerInk
                        : p.inkSecondary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            VelaIconButton(
              icon: PhosphorIconsRegular.arrowsClockwise,
              tooltip: '刷新云端事实',
              size: 32,
              onPressed: () => c.refreshPersonalFacts(),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (c.factsError != null) ...[
          VelaSurfaceCard(
            padding: const EdgeInsets.all(14),
            borderRadius: VelaRadius.module,
            color: p.vermilionSoft,
            borderColor: p.vermilion.withValues(alpha: 0.35),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    c.factsError!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: p.inkPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                VelaButton(
                  label: '重试',
                  variant: VelaButtonVariant.secondary,
                  compact: true,
                  onPressed: () => c.refreshPersonalFacts(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (c.isLoadingFacts && facts.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (facts.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: Text(
                _searchQuery.isNotEmpty ? '没找到相关事实' : '还没有云端事实',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          )
        else ...[
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: p.borderSubtle)),
            ),
            child: Column(
              children: facts.map((fact) {
                final dateStr = DateFormat('MM-dd').format(
                  fact.effectiveAt.toLocal(),
                );
                return TactilePress(
                  key: ValueKey<String>('personal_fact_${fact.version}'),
                  onTap: () => showPersonalFactSheet(
                    context,
                    controller: c,
                    initialFact: fact,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: p.borderSubtle)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                fact.displayLabelZh,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: fact.isWithdrawn
                                          ? p.inkMuted
                                          : p.markerInk,
                                      fontWeight: FontWeight.w500,
                                    ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                fact.displayValueZh,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(
                                      color: fact.isWithdrawn
                                          ? p.inkMuted
                                          : p.inkPrimary,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '${fact.provenanceLabelZh} · $dateStr',
                          style: VelaTheme.mono(
                            color: p.inkMuted,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          if (c.hasMoreFacts) ...[
            const SizedBox(height: 14),
            Center(
              child: VelaButton(
                label: '加载更多事实',
                variant: VelaButtonVariant.secondary,
                compact: true,
                loading: c.isLoadingFacts,
                onPressed: c.loadMorePersonalFacts,
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _TelemetryStat extends StatelessWidget {
  const _TelemetryStat({
    required this.value,
    required this.label,
    this.accent = false,
  });

  final String value;
  final String label;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: accent ? VelaFonts.sans : VelaFonts.mono,
            fontFamilyFallback: VelaFonts.cjkFallback,
            fontSize: accent ? 13.5 : 16,
            fontWeight: FontWeight.w600,
            color: accent ? p.markerInk : p.inkPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: VelaFonts.sans,
            fontFamilyFallback: VelaFonts.cjkFallback,
            fontSize: 11,
            color: p.inkMuted,
          ),
        ),
      ],
    );
  }
}

class _EditorialSubTab extends StatelessWidget {
  const _EditorialSubTab({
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
        child: Text(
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
      ),
    );
  }
}

class _WarmSectionHead extends StatelessWidget {
  const _WarmSectionHead({required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Row(
      children: [
        Text(
          title,
          style: TextStyle(
            fontFamily: VelaFonts.sans,
            fontFamilyFallback: VelaFonts.cjkFallback,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: p.inkSecondary,
          ),
        ),
        const Spacer(),
        if (trailing != null)
          Text(
            trailing!,
            style: TextStyle(
              fontFamily: VelaFonts.sans,
              fontFamilyFallback: VelaFonts.cjkFallback,
              fontSize: 11.5,
              color: p.inkMuted,
            ),
          ),
      ],
    );
  }
}

class _MemoryProseRow extends StatelessWidget {
  const _MemoryProseRow({
    required this.item,
    required this.onTap,
    this.isLast = false,
  });

  final MemoryItem item;
  final VoidCallback onTap;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;

    return TactilePress(
      key: ValueKey<String>('memory_prose_${item.id}'),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          border: isLast
              ? null
              : Border(
                  bottom: BorderSide(
                    color: p.borderSubtle.withValues(alpha: p.isDark ? 0.6 : 0.85),
                  ),
                ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: p.inkPrimary,
                fontWeight: FontWeight.w600,
                fontSize: 14.5,
              ),
            ),
            if (item.content.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                item.content,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: p.inkSecondary,
                  height: 1.52,
                ),
              ),
            ],
            const SizedBox(height: 7),
            Wrap(
              spacing: 7,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (item.pinned)
                  Text(
                    '置顶',
                    style: TextStyle(
                      fontFamily: VelaFonts.sans,
                      fontFamilyFallback: VelaFonts.cjkFallback,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: p.markerInk,
                    ),
                  ),
                if (item.id.startsWith('seed_'))
                  Container(
                    key: ValueKey<String>('seed_badge_${item.id}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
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
                  ),
                Text(
                  item.category.labelZh,
                  style: TextStyle(
                    fontFamily: VelaFonts.sans,
                    fontFamilyFallback: VelaFonts.cjkFallback,
                    fontSize: 11,
                    color: p.inkMuted,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LastTalkHighlightCard extends StatelessWidget {
  const _LastTalkHighlightCard({
    required this.episode,
    required this.onTap,
  });

  final ConversationEpisode episode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final mins = (episode.durationSeconds / 60).ceil().clamp(1, 999);
    final dateStr = DateFormat('MM-dd').format(episode.startedAt.toLocal());
    final summary = episode.summary.trim().isNotEmpty
        ? episode.summary.trim()
        : episode.title;

    return TactilePress(
      key: const ValueKey<String>('memory_last_talk_card'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        decoration: BoxDecoration(
          color: p.markerBg.withValues(alpha: p.isDark ? 0.52 : 0.45),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: p.markerBorder.withValues(alpha: p.isDark ? 0.65 : 0.75),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$dateStr · 约 $mins 分钟',
              style: TextStyle(
                fontFamily: VelaFonts.sans,
                fontFamilyFallback: VelaFonts.cjkFallback,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: p.markerInk,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              summary,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: p.inkPrimary,
                height: 1.52,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '查看通话记录',
              style: TextStyle(
                fontFamily: VelaFonts.sans,
                fontFamilyFallback: VelaFonts.cjkFallback,
                fontSize: 11.5,
                color: p.inkMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LogbookTimelineEntry extends StatelessWidget {
  const _LogbookTimelineEntry({
    required this.episode,
    required this.showThread,
  });

  final ConversationEpisode episode;
  final bool showThread;

  String _formatDur(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final dt = episode.startedAt.toLocal();
    final wk = DateFormat('EEE').format(dt).toUpperCase();
    final day = DateFormat('dd').format(dt);
    final timeStr = DateFormat('HH:mm').format(dt);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left Date-Stamp Column + Hairline Thread
          SizedBox(
            width: 44,
            child: Column(
              children: [
                Text(
                  wk,
                  style: VelaTheme.mono(
                    color: p.inkMuted,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  day,
                  style: TextStyle(
                    fontFamily: VelaFonts.sans,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                    height: 1.05,
                    color: p.inkPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (showThread) ...[
                  const SizedBox(height: 8),
                  Expanded(
                    child: Container(width: 1, color: p.borderSubtle),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 14),
          // Right Editorial Entry Content
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        episode.moodTag.toUpperCase(),
                        style: VelaTheme.mono(
                          color: p.markerInk,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$timeStr · ${_formatDur(episode.durationSeconds)}',
                        style: VelaTheme.mono(
                          color: p.inkMuted,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    episode.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: p.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    episode.summary,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: p.inkSecondary,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      Text(
                        '${episode.turnCount} 轮',
                        style: VelaTheme.mono(color: p.inkMuted, fontSize: 10.5),
                      ),
                      Text(
                        '${episode.memoryCountLabel} 记忆',
                        style: VelaTheme.mono(
                          color: p.markerInk,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (episode.polishCardsCount > 0)
                        Text(
                          '${episode.polishCardsCount} 润色',
                          style: VelaTheme.mono(
                            color: p.inkMuted,
                            fontSize: 10.5,
                          ),
                        ),
                    ],
                  ),
                  if (episode.memoryReceiptDetail != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      episode.memoryReceiptDetail!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: p.inkMuted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MemoryEditorSheet extends StatefulWidget {
  const _MemoryEditorSheet({
    required this.controller,
    this.existing,
  });

  final VelaController controller;
  final MemoryItem? existing;

  @override
  State<_MemoryEditorSheet> createState() => _MemoryEditorSheetState();
}

class _MemoryEditorSheetState extends State<_MemoryEditorSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _contentCtrl;
  late MemoryCategory _category;
  late bool _pinned;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.existing?.title ?? '');
    _contentCtrl = TextEditingController(text: widget.existing?.content ?? '');
    _category = widget.existing?.category ?? MemoryCategory.lifeAndStudy;
    _pinned = widget.existing?.pinned ?? true;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _contentCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    final content = _contentCtrl.text.trim();
    if (title.isEmpty || content.isEmpty) return;

    if (widget.existing != null) {
      await widget.controller.updateMemory(
        widget.existing!.copyWith(
          title: title,
          content: content,
          category: _category,
          pinned: _pinned,
        ),
      );
    } else {
      await widget.controller.addMemory(
        title: title,
        content: content,
        category: _category,
        pinned: _pinned,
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
                          widget.existing == null ? '新增记忆' : '编辑记忆',
                          style: Theme.of(context).textTheme.titleLarge,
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
                  TextField(
                    controller: _titleCtrl,
                    decoration: const InputDecoration(
                      labelText: '标题',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _contentCtrl,
                    minLines: 3,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: '内容',
                      hintText: '写下近况、偏好或目标…',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text('分类', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: MemoryCategory.values.map((cat) {
                      final selected = _category == cat;
                      return TactilePress(
                        onTap: () => setState(() => _category = cat),
                        selected: selected,
                        borderRadius: BorderRadius.circular(VelaRadius.pill),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: selected ? p.markerBg : p.surface2,
                            borderRadius: BorderRadius.circular(VelaRadius.pill),
                            border: Border.all(
                              color: selected ? p.markerBorder : p.borderSubtle,
                            ),
                          ),
                          child: Text(
                            cat.labelZh,
                            style: TextStyle(
                              fontFamily: VelaFonts.sans,
                              fontFamilyFallback: VelaFonts.cjkFallback,
                              fontSize: 12,
                              fontWeight:
                                  selected ? FontWeight.w600 : FontWeight.w500,
                              color: selected ? p.markerInk : p.inkSecondary,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: _pinned,
                    onChanged: (v) => setState(() => _pinned = v),
                    title: Text(
                      '置顶这条记忆',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(height: 14),
                  VelaButton(
                    label: widget.existing == null ? '保存' : '保存修改',
                    icon: PhosphorIconsRegular.check,
                    expand: true,
                    onPressed: _save,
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
