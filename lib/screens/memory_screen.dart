import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/vela_models.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import '../widgets/active_context_sheet.dart';
import '../widgets/personal_fact_sheet.dart';
import '../widgets/specular_glass.dart';
import '../widgets/tactile_button.dart';
import '../widgets/vela_lottie_orb.dart';

/// Page 2 — Memory Vault (记忆星图).
/// Displays Vela's transparent long-term memories, pinned core context,
/// active prompt inspector, and episodic conversation timeline.
class MemoryScreen extends StatefulWidget {
  const MemoryScreen({
    super.key,
    required this.controller,
  });

  final VelaController controller;

  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

class _MemoryScreenState extends State<MemoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedFilter = 'all'; // 'all', 'pinned', or MemoryCategory.name
  bool _showLocalInCloudMode = false;

  @override
  void initState() {
    super.initState();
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

  List<MemoryItem> _filteredMemories(List<MemoryItem> all) {
    final q = _searchQuery.trim().toLowerCase();
    return all.where((m) {
      if (_selectedFilter == 'pinned' && !m.pinned) return false;
      if (_selectedFilter != 'all' &&
          _selectedFilter != 'pinned' &&
          m.category.name != _selectedFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        final matchTitle = m.title.toLowerCase().contains(q);
        final matchContent = m.content.toLowerCase().contains(q);
        final matchCat =
            m.category.labelZh.toLowerCase().contains(q) ||
            m.category.labelEn.toLowerCase().contains(q);
        if (!matchTitle && !matchContent && !matchCat) return false;
      }
      return true;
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final p = context.vela;
        final width = MediaQuery.sizeOf(context).width;
        final isDesktop = width >= 768;
        final filtered = _filteredMemories(c.memories);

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
                // 1. Asymmetric Editorial Hero Card
                _MemoryHeroCard(
                  controller: c,
                  isDesktop: isDesktop,
                  onInspectPrompt: () =>
                      showActiveContextSheet(context, controller: c),
                  onAddMemory: () => _openMemoryEditor(),
                  onRefreshFacts: () => c.refreshPersonalFacts(),
                ),
                const SizedBox(height: 20),

                // 2. Search Bar
                TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: c.usesPersonalService ? '搜索云端事实或记录…' : '搜索记忆…',
                    prefixIcon: Icon(
                      PhosphorIconsRegular.magnifyingGlass,
                      size: 18,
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
                const SizedBox(height: 12),

                if (c.usesPersonalService) ...[
                  _PersonalFactsSection(
                    controller: c,
                    facts: _filteredFacts(c.personalFacts),
                    hasSearch: _searchQuery.trim().isNotEmpty,
                    onTapFact: (fact) => showPersonalFactSheet(
                      context,
                      controller: c,
                      initialFact: fact,
                    ),
                  ),
                  const SizedBox(height: 24),
                  // Clearly separated local/demo records section
                  TactilePress(
                    onTap: () => setState(
                      () => _showLocalInCloudMode = !_showLocalInCloudMode,
                    ),
                    child: Row(
                      children: [
                        Text(
                          '本机旧记录（仅此设备）',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: p.surface2,
                            borderRadius: BorderRadius.circular(VelaRadius.pill),
                            border: Border.all(color: p.borderSubtle),
                          ),
                          child: Text(
                            '本机 / 演示 · ${c.memories.length}',
                            style: VelaTheme.mono(
                              color: p.inkMuted,
                              fontSize: 10,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Container(height: 1, color: p.borderSubtle),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          _showLocalInCloudMode
                              ? PhosphorIconsRegular.caretUp
                              : PhosphorIconsRegular.caretDown,
                          size: 16,
                          color: p.inkMuted,
                        ),
                      ],
                    ),
                  ),
                  if (_showLocalInCloudMode) ...[
                    const SizedBox(height: 12),
                    if (filtered.isEmpty)
                      VelaSurfaceCard(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          '无匹配的本机记录',
                          style: Theme.of(context).textTheme.bodyMedium,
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
                            children: filtered.map((item) {
                              return SizedBox(
                                width: cardWidth,
                                child: _MemoryCard(
                                  item: item,
                                  sourceBadge: item.id.startsWith('seed_')
                                      ? '演示示例'
                                      : '本机',
                                  onTogglePin: () => c.togglePinMemory(item.id),
                                  onEdit: () => _openMemoryEditor(item),
                                  onDelete: () => c.deleteMemory(item.id),
                                ),
                              );
                            }).toList(),
                          );
                        },
                      ),
                  ],
                ] else ...[
                  // 3. Horizontal Category Filter Capsules
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _FilterPill(
                          label: 'All · ${c.memories.length}',
                          selected: _selectedFilter == 'all',
                          onTap: () => setState(() => _selectedFilter = 'all'),
                        ),
                        const SizedBox(width: 8),
                        _FilterPill(
                          label: 'Pinned · ${c.pinnedMemories.length}',
                          icon: PhosphorIconsRegular.pushPin,
                          selected: _selectedFilter == 'pinned',
                          onTap: () => setState(() => _selectedFilter = 'pinned'),
                        ),
                        ...MemoryCategory.values.map((cat) {
                          return Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: _FilterPill(
                              label: cat.labelZh,
                              icon: phosphorIconForMemoryCategory(cat),
                              selected: _selectedFilter == cat.name,
                              onTap: () =>
                                  setState(() => _selectedFilter = cat.name),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // 4. Memory Cards Grid (2-col Desktop / 1-col Mobile, overflow-free)
                  if (filtered.isEmpty)
                    _EmptyMemoryState(
                      hasFilter:
                          _selectedFilter != 'all' || _searchQuery.isNotEmpty,
                      onClearFilter: () {
                        _searchController.clear();
                        setState(() {
                          _searchQuery = '';
                          _selectedFilter = 'all';
                        });
                      },
                      onAdd: () => _openMemoryEditor(),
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
                          children: filtered.map((item) {
                            return SizedBox(
                              width: cardWidth,
                              child: _MemoryCard(
                                item: item,
                                onTogglePin: () => c.togglePinMemory(item.id),
                                onEdit: () => _openMemoryEditor(item),
                                onDelete: () => c.deleteMemory(item.id),
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),
                ],

                const SizedBox(height: 28),

                // 5. Episodic Timeline
                Row(
                  children: [
                    Text(
                      '对话记录',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(height: 1, color: p.borderSubtle),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${c.episodes.length} 场',
                      style: VelaTheme.mono(
                        color: p.inkMuted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (c.episodes.isEmpty)
                  VelaSurfaceCard(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      '对话结束后自动沉淀摘要',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  )
                else
                  Column(
                    children: c.episodes.map((ep) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _EpisodeTimelineCard(episode: ep),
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

class _MemoryHeroCard extends StatelessWidget {
  const _MemoryHeroCard({
    required this.controller,
    required this.isDesktop,
    required this.onInspectPrompt,
    required this.onAddMemory,
    required this.onRefreshFacts,
  });

  final VelaController controller;
  final bool isDesktop;
  final VoidCallback onInspectPrompt;
  final VoidCallback onAddMemory;
  final VoidCallback onRefreshFacts;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final cloud = controller.usesPersonalService;
    final storageBadge = cloud
        ? 'Personal Service'
        : (controller.storageBackendLabel.contains('SQLite')
            ? 'SQLite Local'
            : 'Persistent Vault');

    return VelaSurfaceCard(
      padding: EdgeInsets.all(isDesktop ? 24 : 18),
      borderColor: p.borderHighlight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '长期记忆',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: cloud ? p.accentSoft : p.surface2,
                            borderRadius: BorderRadius.circular(
                              VelaRadius.pill,
                            ),
                            border: Border.all(
                              color: cloud
                                  ? p.cyan.withValues(alpha: 0.45)
                                  : p.borderSubtle,
                            ),
                          ),
                          child: Text(
                            storageBadge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: VelaTheme.mono(
                              color: cloud ? p.cyan : p.inkSecondary,
                              fontSize: 10,
                              fontWeight: cloud
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      cloud
                          ? '${controller.personalFacts.length} 条云端事实 · 跨端同步'
                          : '${controller.memories.length} 条记忆 · ${controller.pinnedMemories.length} 条置顶',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Container(
                key: const ValueKey<String>('memory_constellation_medallion'),
                width: isDesktop ? 116 : 78,
                height: isDesktop ? 116 : 78,
                decoration: BoxDecoration(
                  color: const Color(0xFF0B0E17),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: p.isDark
                        ? const Color(0x28FFFFFF)
                        : const Color(0xFF1D2333),
                    width: 1.2,
                  ),
                  boxShadow: p.isDark
                      ? null
                      : [
                          BoxShadow(
                            color: const Color(0xFF090A0F).withValues(
                              alpha: 0.14,
                            ),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                ),
                alignment: Alignment.center,
                child: VelaSafeLottie(
                  assetPath: VelaAnimations.memoryPulse,
                  width: isDesktop ? 100 : 68,
                  height: isDesktop ? 100 : 68,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (cloud)
                VelaButton(
                  label: '刷新云端事实',
                  icon: PhosphorIconsRegular.arrowsClockwise,
                  variant: VelaButtonVariant.primary,
                  compact: true,
                  loading: controller.isLoadingFacts,
                  onPressed: onRefreshFacts,
                )
              else
                VelaButton(
                  label: 'Add Memory',
                  icon: PhosphorIconsRegular.plus,
                  variant: VelaButtonVariant.primary,
                  compact: true,
                  onPressed: onAddMemory,
                ),
              VelaButton(
                label: 'Inspect Active Prompt',
                icon: PhosphorIconsRegular.terminalWindow,
                variant: VelaButtonVariant.secondary,
                compact: true,
                onPressed: onInspectPrompt,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return TactilePress(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? p.accentSoft : p.surface1,
          borderRadius: BorderRadius.circular(VelaRadius.pill),
          border: Border.all(
            color: selected ? p.accent.withValues(alpha: 0.6) : p.borderSubtle,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 14,
                color: selected ? p.accent : p.inkSecondary,
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontFamily: VelaFonts.sans,
                fontFamilyFallback: VelaFonts.cjkFallback,
                fontSize: 12.5,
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

class _MemoryCard extends StatelessWidget {
  const _MemoryCard({
    required this.item,
    required this.onTogglePin,
    required this.onEdit,
    required this.onDelete,
    this.sourceBadge,
  });

  final MemoryItem item;
  final VoidCallback onTogglePin;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final String? sourceBadge;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final dateStr = DateFormat('MM-dd HH:mm').format(item.updatedAt);

    return VelaSurfaceCard(
      padding: const EdgeInsets.all(18),
      borderRadius: VelaRadius.card,
      borderColor: item.pinned
          ? p.accent.withValues(alpha: 0.42)
          : p.borderSubtle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      phosphorIconForMemoryCategory(item.category),
                      size: 14,
                      color: item.pinned ? p.cyan : p.inkMuted,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        sourceBadge != null
                            ? '${item.category.labelZh} · $sourceBadge'
                            : item.category.labelZh,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VelaTheme.mono(
                          color: item.pinned ? p.cyan : p.inkMuted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              TactilePress(
                onTap: onTogglePin,
                semanticLabel: item.pinned ? 'Unpin memory' : 'Pin memory',
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: item.pinned ? p.accentSoft : p.surface2,
                    borderRadius: BorderRadius.circular(VelaRadius.pill),
                    border: Border.all(
                      color: item.pinned
                          ? p.accent.withValues(alpha: 0.5)
                          : p.borderSubtle,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        item.pinned
                            ? PhosphorIconsFill.pushPin
                            : PhosphorIconsRegular.pushPin,
                        size: 12,
                        color: item.pinned ? p.accent : p.inkMuted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        item.pinned ? 'PINNED' : 'PIN',
                        style: VelaTheme.mono(
                          color: item.pinned ? p.accent : p.inkMuted,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            item.title,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            item.content,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              height: 1.52,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Text(
                dateStr,
                style: VelaTheme.mono(
                  color: p.inkMuted,
                  fontSize: 10.5,
                ),
              ),
              const Spacer(),
              TactilePress(
                onTap: onEdit,
                semanticLabel: 'Edit memory',
                excludeChildSemantics: true,
                borderRadius: BorderRadius.circular(VelaRadius.pill),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: Icon(
                      PhosphorIconsRegular.pencilSimple,
                      size: 16,
                      color: p.inkSecondary,
                    ),
                  ),
                ),
              ),
              TactilePress(
                onTap: onDelete,
                semanticLabel: 'Delete memory',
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

class _EpisodeTimelineCard extends StatelessWidget {
  const _EpisodeTimelineCard({required this.episode});

  final ConversationEpisode episode;

  String _formatMinSec(int s) {
    final m = s ~/ 60;
    final rem = s % 60;
    return '${m.toString().padLeft(2, '0')}:${rem.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final dateStr = DateFormat('MMM d · HH:mm').format(episode.startedAt);

    return VelaSurfaceCard(
      padding: const EdgeInsets.all(18),
      borderRadius: VelaRadius.module,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3.5,
                  ),
                  decoration: BoxDecoration(
                    color: p.accentSoft,
                    borderRadius: BorderRadius.circular(VelaRadius.pill),
                  ),
                  child: Text(
                    episode.moodTag.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VelaTheme.mono(
                      color: p.cyan,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                dateStr,
                style: VelaTheme.mono(
                  color: p.inkMuted,
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            episode.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            episode.summary,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              Text(
                'TIME ${_formatMinSec(episode.durationSeconds)}',
                style: VelaTheme.mono(color: p.inkSecondary, fontSize: 10.5),
              ),
              Text(
                'TURNS ${episode.turnCount}',
                style: VelaTheme.mono(color: p.inkSecondary, fontSize: 10.5),
              ),
              Text(
                'MEM ${episode.memoryCountLabel}',
                style: VelaTheme.mono(color: p.jade, fontSize: 10.5),
              ),
              Text(
                'POLISH +${episode.polishCardsCount}',
                style: VelaTheme.mono(color: p.vermilion, fontSize: 10.5),
              ),
              if (episode.memoryReceiptDetail != null) Text(episode.memoryReceiptDetail!),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyMemoryState extends StatelessWidget {
  const _EmptyMemoryState({
    required this.hasFilter,
    required this.onClearFilter,
    required this.onAdd,
  });

  final bool hasFilter;
  final VoidCallback onClearFilter;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return VelaSurfaceCard(
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
      child: Center(
        child: Column(
          children: [
            const VelaSafeLottie(
              assetPath: VelaAnimations.emptyOrbit,
              width: 124,
              height: 124,
            ),
            const SizedBox(height: 10),
            Text(
              hasFilter ? '无匹配结果' : '暂无记忆',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              hasFilter ? '试试清空筛选条件' : '点击添加，或先聊几句',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            VelaButton(
              label: hasFilter ? 'Clear Filters' : 'Add First Memory',
              icon: hasFilter
                  ? PhosphorIconsRegular.arrowsClockwise
                  : PhosphorIconsRegular.plus,
              variant: VelaButtonVariant.secondary,
              compact: true,
              onPressed: hasFilter ? onClearFilter : onAdd,
            ),
          ],
        ),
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
                      hintText: '如：准备考研英语',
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
                  Text(
                    '分类',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: MemoryCategory.values.map((cat) {
                      return _FilterPill(
                        label: cat.labelZh,
                        icon: phosphorIconForMemoryCategory(cat),
                        selected: _category == cat,
                        onTap: () => setState(() => _category = cat),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: _pinned,
                    onChanged: (v) => setState(() => _pinned = v),
                    title: Text(
                      '置顶（每轮注入）',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(height: 14),
                  VelaButton(
                    label: widget.existing == null ? 'Save Memory' : 'Update Memory',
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

class _PersonalFactsSection extends StatelessWidget {
  const _PersonalFactsSection({
    required this.controller,
    required this.facts,
    required this.hasSearch,
    required this.onTapFact,
  });

  final VelaController controller;
  final List<PersonalFact> facts;
  final bool hasSearch;
  final ValueChanged<PersonalFact> onTapFact;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              '云端事实',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: p.accentSoft,
                borderRadius: BorderRadius.circular(VelaRadius.pill),
              ),
              child: Text(
                '个人服务 · ${controller.personalFacts.length}',
                style: VelaTheme.mono(
                  color: p.cyan,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Spacer(),
            _FilterPill(
              label: controller.includeWithdrawnFacts ? '含已撤回' : '仅当前有效',
              icon: PhosphorIconsRegular.clockCounterClockwise,
              selected: controller.includeWithdrawnFacts,
              onTap: () => controller.refreshPersonalFacts(
                includeWithdrawn: !controller.includeWithdrawnFacts,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (controller.factsError != null) ...[
          VelaSurfaceCard(
            padding: const EdgeInsets.all(14),
            borderRadius: VelaRadius.module,
            color: p.vermilion.withValues(alpha: 0.1),
            borderColor: p.vermilion.withValues(alpha: 0.4),
            child: Row(
              children: [
                Icon(PhosphorIconsRegular.warningCircle, size: 18, color: p.vermilion),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    controller.factsError!,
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
                  onPressed: () => controller.refreshPersonalFacts(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (controller.isLoadingFacts && facts.isEmpty)
          LayoutBuilder(
            key: const ValueKey<String>('facts_loading_skeleton'),
            builder: (context, constraints) {
              final twoColumns = constraints.maxWidth >= 680;
              const gap = 14.0;
              final cardWidth = twoColumns
                  ? (constraints.maxWidth - gap) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: List<Widget>.generate(twoColumns ? 4 : 2, (_) {
                  return SizedBox(
                    width: cardWidth,
                    child: VelaSurfaceCard(
                      padding: const EdgeInsets.all(16),
                      borderRadius: VelaRadius.card,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 76,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: p.surface2,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                              ),
                              const Spacer(),
                              Container(
                                width: 52,
                                height: 18,
                                decoration: BoxDecoration(
                                  color: p.surface2,
                                  borderRadius: BorderRadius.circular(
                                    VelaRadius.pill,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Container(
                            width: 150,
                            height: 18,
                            decoration: BoxDecoration(
                              color: p.surfaceElevated,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Container(
                            width: 90,
                            height: 11,
                            decoration: BoxDecoration(
                              color: p.surface2,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              );
            },
          )
        else if (facts.isEmpty)
          VelaSurfaceCard(
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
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
                    hasSearch ? '无匹配的云端事实' : '暂无云端事实',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    hasSearch ? '试试其他关键词' : '通话中确认的搭档、住址、日程与偏好会同步到这里',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          )
        else ...[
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
                children: facts.map((fact) {
                  return SizedBox(
                    width: cardWidth,
                    child: _PersonalFactCard(
                      fact: fact,
                      onTap: () => onTapFact(fact),
                    ),
                  );
                }).toList(),
              );
            },
          ),
          if (controller.hasMoreFacts) ...[
            const SizedBox(height: 12),
            Center(
              child: VelaButton(
                label: '加载更多事实',
                icon: PhosphorIconsRegular.caretDown,
                variant: VelaButtonVariant.secondary,
                compact: true,
                loading: controller.isLoadingFacts,
                onPressed: controller.loadMorePersonalFacts,
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _PersonalFactCard extends StatelessWidget {
  const _PersonalFactCard({
    required this.fact,
    required this.onTap,
  });

  final PersonalFact fact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final dateStr = DateFormat('MM-dd HH:mm').format(fact.effectiveAt.toLocal());

    return TactilePress(
      key: ValueKey<String>('personal_fact_${fact.version}'),
      onTap: onTap,
      child: VelaSurfaceCard(
        padding: const EdgeInsets.all(16),
        borderRadius: VelaRadius.card,
        borderColor: fact.isWithdrawn
            ? p.borderSubtle
            : p.cyan.withValues(alpha: 0.35),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    fact.displayLabelZh,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VelaTheme.mono(
                      color: fact.isWithdrawn ? p.inkMuted : p.cyan,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: p.surface2,
                    borderRadius: BorderRadius.circular(VelaRadius.pill),
                    border: Border.all(color: p.borderSubtle),
                  ),
                  child: Text(
                    fact.provenanceLabelZh,
                    style: VelaTheme.mono(
                      color: p.inkSecondary,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              fact.displayValueZh,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: fact.isWithdrawn ? p.inkMuted : p.inkPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  dateStr,
                  style: VelaTheme.mono(color: p.inkMuted, fontSize: 10.5),
                ),
                const Spacer(),
                Text(
                  '修订 / 历史',
                  style: VelaTheme.mono(
                    color: p.accent,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  PhosphorIconsRegular.caretRight,
                  size: 13,
                  color: p.accent,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
