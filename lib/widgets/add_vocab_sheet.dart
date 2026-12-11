import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../data/vocab_import.dart';
import '../models/vela_models.dart';
import '../services/memory_backend.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import 'specular_glass.dart';
import 'tactile_button.dart';

/// Opens the Add Vocab modal sheet (supports Kaoyan catalog search when
/// connected to Personal Service, plus Single and Batch import).
Future<void> showAddVocabSheet(
  BuildContext context, {
  required VelaController controller,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _AddVocabSheet(controller: controller),
  );
}

enum _AddVocabMode { catalog, single, batch }

class _AddVocabSheet extends StatefulWidget {
  const _AddVocabSheet({required this.controller});

  final VelaController controller;

  @override
  State<_AddVocabSheet> createState() => _AddVocabSheetState();
}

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
                          '添加目标词汇',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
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
                            if (hasCatalog)
                              _ModeChip(
                                label: '考研词库',
                                selected: _mode == _AddVocabMode.catalog,
                                onTap: () => setState(
                                  () => _mode = _AddVocabMode.catalog,
                                ),
                              ),
                            _ModeChip(
                              label: '单个',
                              selected: _mode == _AddVocabMode.single,
                              onTap: () => setState(
                                () => _mode = _AddVocabMode.single,
                              ),
                            ),
                            _ModeChip(
                              label: '批量',
                              selected: _mode == _AddVocabMode.batch,
                              onTap: () => setState(
                                () => _mode = _AddVocabMode.batch,
                              ),
                            ),
                          ],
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
                        color: p.vermilionSoft,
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
                                          color: p.markerInk,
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
                          ? '批量收入词单'
                          : '收入今日词单',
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

class _ModeChip extends StatelessWidget {
  const _ModeChip({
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
          color: selected ? p.surface1 : Colors.transparent,
          borderRadius: BorderRadius.circular(VelaRadius.pill),
          border: selected ? Border.all(color: p.borderSubtle) : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: VelaFonts.sans,
            fontFamilyFallback: VelaFonts.cjkFallback,
            color: selected ? p.inkPrimary : p.inkSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
