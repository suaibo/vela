import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/vela_models.dart';
import '../services/memory_backend.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import 'specular_glass.dart';
import 'tactile_button.dart';

/// Opens the personal-service vocabulary detail sheet displaying:
/// - Original conversational sentence evidence (`/examples`) with strict attribution
/// - Per-session practice observation counts (`/practice`)
/// - Borrowed-phrase origins offered by Vela (`/borrowed`)
/// - Full-field target editing (`meaning_zh`, `phonetic`, `example_en`, `selected`, `self_status`)
Future<void> showVocabDetailSheet(
  BuildContext context, {
  required VelaController controller,
  required VocabItem item,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _VocabDetailSheet(
      controller: controller,
      initialItem: item,
    ),
  );
}

class _VocabDetailSheet extends StatefulWidget {
  const _VocabDetailSheet({
    required this.controller,
    required this.initialItem,
  });

  final VelaController controller;
  final VocabItem initialItem;

  @override
  State<_VocabDetailSheet> createState() => _VocabDetailSheetState();
}

class _VocabDetailSheetState extends State<_VocabDetailSheet> {
  late VocabItem _item;
  late final TextEditingController _meaningCtrl;
  late final TextEditingController _phoneticCtrl;
  late final TextEditingController _exampleCtrl;
  late bool _selected;
  late VocabStatus _status;

  List<VocabExample> _examples = const [];
  int? _examplesNextOffset;
  List<VocabPracticeRecord> _practice = const [];
  List<BorrowedPhrase> _borrowedOrigins = const [];

  bool _loading = true;
  bool _loadingMoreExamples = false;
  bool _savingTarget = false;
  bool _showTargetEditor = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _item = widget.initialItem;
    _meaningCtrl = TextEditingController(text: _item.meaningZh);
    _phoneticCtrl = TextEditingController(text: _item.phonetic);
    _exampleCtrl = TextEditingController(text: _item.exampleEn);
    _selected = _item.activeToday;
    _status = _item.status;
    _loadAll();
  }

  @override
  void dispose() {
    _meaningCtrl.dispose();
    _phoneticCtrl.dispose();
    _exampleCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object>([
        widget.controller.loadVocabExamples(_item.word),
        widget.controller.loadVocabPractice(_item.word),
        widget.controller.loadSavedBorrowedForWord(_item.word),
      ]);
      if (!mounted) return;
      final examplesPage = results[0] as VocabExamplesPage;
      final practice = results[1] as List<VocabPracticeRecord>;
      final borrowedPage = results[2] as BorrowedPhrasePage;
      setState(() {
        _examples = examplesPage.items;
        _examplesNextOffset = examplesPage.nextOffset;
        _practice = practice;
        _borrowedOrigins = borrowedPage.items;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = MemoryHttpException.describeError(
          error,
          fallback: '无法加载该词条的原句和练习记录。',
        );
      });
    }
  }

  Future<void> _loadMoreExamples() async {
    final offset = _examplesNextOffset;
    if (_loadingMoreExamples || offset == null) return;
    setState(() => _loadingMoreExamples = true);
    try {
      final page = await widget.controller.loadVocabExamples(
        _item.word,
        offset: offset,
      );
      if (!mounted) return;
      final seen = {for (final e in _examples) e.id};
      setState(() {
        _examples = [
          ..._examples,
          for (final e in page.items)
            if (seen.add(e.id)) e,
        ];
        _examplesNextOffset = page.nextOffset;
        _loadingMoreExamples = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingMoreExamples = false;
        _error = MemoryHttpException.describeError(error);
      });
    }
  }

  DateTime? _earliestAssistantBefore(VocabExample target) {
    DateTime? earliest;
    void consider(DateTime ts, String sessionId) {
      if (sessionId == target.sessionId) return;
      if (!ts.isBefore(target.spokenAt)) return;
      if (earliest == null || ts.isBefore(earliest!)) {
        earliest = ts;
      }
    }

    for (final ex in _examples) {
      if (ex.isAssistant) consider(ex.spokenAt, ex.sessionId);
    }
    for (final p in _practice) {
      if (p.assistantMentioned || p.assistantContextualUse == true) {
        consider(p.practicedAt, p.sessionId);
      }
    }
    return earliest;
  }

  Future<void> _saveTargetEdits() async {
    setState(() {
      _savingTarget = true;
      _error = null;
      _notice = null;
    });
    try {
      final updated = _item.copyWith(
        meaningZh: _meaningCtrl.text.trim(),
        phonetic: _phoneticCtrl.text.trim(),
        exampleEn: _exampleCtrl.text.trim(),
        activeToday: _selected,
        status: _status,
      );
      await widget.controller.updateVocab(updated);
      if (!mounted) return;
      final refreshed = widget.controller.vocab
          .where((v) => v.word == _item.word)
          .firstOrNull;
      setState(() {
        _item = refreshed ?? updated;
        _meaningCtrl.text = _item.meaningZh;
        _phoneticCtrl.text = _item.phonetic;
        _exampleCtrl.text = _item.exampleEn;
        _selected = _item.activeToday;
        _status = _item.status;
        _savingTarget = false;
        _showTargetEditor = false;
        _notice = '词条设置已更新';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _savingTarget = false;
        _error = MemoryHttpException.describeError(error);
      });
    }
  }

  Future<void> _editExample(VocabExample example) async {
    final outcome = await showDialog<({VocabExample? updated, bool conflict})>(
      context: context,
      builder: (ctx) => _ExampleEditDialog(
        word: _item.word,
        example: example,
        onSubmit: (sentence) => widget.controller.editVocabExample(
          _item.word,
          example.id,
          sentence: sentence,
          revision: example.revision,
        ),
      ),
    );
    if (!mounted || outcome == null) return;
    if (outcome.conflict) {
      setState(() {
        _notice = '其他设备已修改此原句，已为您刷新最新记录。';
      });
      await _loadAll();
      return;
    }
    final updated = outcome.updated;
    if (updated != null) {
      setState(() {
        _examples = _examples
            .map((e) => e.id == updated.id ? updated : e)
            .toList(growable: false);
        _notice = '原句已更新';
      });
    }
  }

  Future<void> _deleteExample(VocabExample example) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这条原句？'),
        content: const Text('删除后无法恢复，历史会话计数保持不变。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.controller.deleteVocabExample(
        _item.word,
        example.id,
        revision: example.revision,
      );
      if (!mounted) return;
      setState(() {
        _examples = _examples
            .where((e) => e.id != example.id)
            .toList(growable: false);
        _notice = '原句已删除';
      });
    } catch (error) {
      if (!mounted) return;
      if (error is MemoryHttpException && error.status == 409) {
        setState(() => _notice = '其他设备已更新原句，本次没有删除。请核对新内容。');
        await _loadAll();
        return;
      }
      setState(() => _error = MemoryHttpException.describeError(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxH = MediaQuery.sizeOf(context).height * 0.88;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 24, 12, 12 + bottomInset),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 640, maxHeight: maxH),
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
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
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
                                  _item.word,
                                  style: Theme.of(context).textTheme.headlineSmall,
                                ),
                                if (_item.source == 'kaoyan')
                                  _TagPill(label: '考研词库', color: p.accent)
                                else if (_item.source == 'custom')
                                  _TagPill(label: '自选表达', color: p.cyan),
                              ],
                            ),
                            if (_item.phonetic.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                _item.phonetic,
                                style: VelaTheme.mono(
                                  color: p.inkMuted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                            if (_item.meaningZh.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                _item.meaningZh,
                                style: Theme.of(context).textTheme.bodyLarge,
                              ),
                            ],
                          ],
                        ),
                      ),
                      VelaIconButton(
                        icon: _showTargetEditor
                            ? PhosphorIconsRegular.caretUp
                            : PhosphorIconsRegular.pencilSimple,
                        tooltip: '编辑词条',
                        size: 34,
                        onPressed: () => setState(
                          () => _showTargetEditor = !_showTargetEditor,
                        ),
                      ),
                      const SizedBox(width: 6),
                      VelaIconButton(
                        icon: PhosphorIconsRegular.x,
                        tooltip: '关闭',
                        size: 34,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Session evidence summary chips (never equate repetition with mastery)
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _TagPill(
                        label: '自评 ${_item.status.labelZh}',
                        color: _item.status == VocabStatus.naturalized
                            ? p.jade
                            : p.inkSecondary,
                      ),
                      _TagPill(
                        label: '自己用出 ${_item.spokenCount} 场',
                        color: p.jade,
                      ),
                      _TagPill(
                        label: '跟说 ${_item.repeatedSessions} 场',
                        color: p.cyan,
                      ),
                      _TagPill(
                        label: '搭子用过 ${_item.assistantSessions} 场',
                        color: p.accent,
                      ),
                      if (_item.askedSessions > 0)
                        _TagPill(
                          label: '问过词义 ${_item.askedSessions} 场',
                          color: p.vermilion,
                        ),
                    ],
                  ),

                  if (_notice != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: p.accentSoft,
                        borderRadius: BorderRadius.circular(VelaRadius.module),
                        border: Border.all(
                          color: p.cyan.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        _notice!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: p.inkPrimary,
                        ),
                      ),
                    ),
                  ],

                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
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

                  if (_showTargetEditor) ...[
                    const SizedBox(height: 14),
                    VelaSurfaceCard(
                      padding: const EdgeInsets.all(14),
                      borderRadius: VelaRadius.module,
                      color: p.surface2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '编辑词条（保留完整字段）',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            key: const ValueKey<String>('vocab_edit_meaning'),
                            controller: _meaningCtrl,
                            decoration: const InputDecoration(
                              labelText: '中文义项',
                              hintText: '例如：推迟',
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _phoneticCtrl,
                            decoration: const InputDecoration(labelText: '音标'),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _exampleCtrl,
                            decoration: const InputDecoration(labelText: '自定义例句'),
                          ),
                          const SizedBox(height: 8),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            value: _selected,
                            onChanged: (v) => setState(() => _selected = v),
                            title: const Text('纳入后续通话候选'),
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: VocabStatus.values.map((st) {
                              final active = _status == st;
                              return TactilePress(
                                onTap: () => setState(() => _status = st),
                                child: _TagPill(
                                  label: st.labelZh,
                                  color: active ? p.accent : p.inkMuted,
                                  filled: active,
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 12),
                          VelaButton(
                            label: '保存词条设置',
                            icon: PhosphorIconsRegular.check,
                            compact: true,
                            loading: _savingTarget,
                            onPressed: _saveTargetEdits,
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Text(
                        '通话原句',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(height: 1, color: p.borderSubtle),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${_examples.length} 句',
                        style: VelaTheme.mono(color: p.inkMuted, fontSize: 10.5),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  else if (_examples.isEmpty)
                    VelaSurfaceCard(
                      padding: const EdgeInsets.all(16),
                      borderRadius: VelaRadius.module,
                      color: p.surface2,
                      child: Text(
                        '暂无保留的通话原句。对话中搭子自然带出或本人说出口后，会记录在这里。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    )
                  else ...[
                    ..._examples.map((ex) {
                      final earliestAssistant = ex.kind == 'user_first'
                          ? _earliestAssistantBefore(ex)
                          : null;
                      final badge = ex.attributionLabelZh(
                        earliestAssistantSessionAt: earliestAssistant,
                      );
                      final badgeColor = switch (ex.kind) {
                        'user_first' => p.jade,
                        'user_after_cue' => p.jade,
                        'user_followup' => p.cyan,
                        'user_order_unknown' => p.inkMuted,
                        _ => p.accent,
                      };
                      final timeStr = DateFormat('MM-dd HH:mm').format(
                        ex.spokenAt.toLocal(),
                      );
                      final shortSession = ex.sessionId.length >= 8
                          ? ex.sessionId.substring(0, 8)
                          : ex.sessionId;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: VelaSurfaceCard(
                          padding: const EdgeInsets.all(14),
                          borderRadius: VelaRadius.module,
                          color: p.surface2,
                          borderColor: ex.isUser
                              ? badgeColor.withValues(alpha: 0.35)
                              : p.borderSubtle,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  _TagPill(label: badge, color: badgeColor),
                                  if (ex.topic != null &&
                                      ex.topic!.trim().isNotEmpty) ...[
                                    const SizedBox(width: 6),
                                    _TagPill(
                                      label: ex.topic!,
                                      color: p.inkSecondary,
                                    ),
                                  ],
                                  const Spacer(),
                                  Text(
                                    ex.isUser ? 'YOU' : 'VELA',
                                    style: VelaTheme.mono(
                                      color: ex.isUser ? p.jade : p.cyan,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                ex.sentence,
                                style: Theme.of(context).textTheme.bodyLarge
                                    ?.copyWith(height: 1.45),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '$timeStr · 会话 $shortSession',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: VelaTheme.mono(
                                        color: p.inkMuted,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ),
                                  TactilePress(
                                    key: ValueKey<String>(
                                      'edit_example_${ex.id}',
                                    ),
                                    onTap: () => _editExample(ex),
                                    semanticLabel: 'Edit example',
                                    excludeChildSemantics: true,
                                    borderRadius: BorderRadius.circular(
                                      VelaRadius.pill,
                                    ),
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
                                    key: ValueKey<String>(
                                      'delete_example_${ex.id}',
                                    ),
                                    onTap: () => _deleteExample(ex),
                                    semanticLabel: 'Delete example',
                                    excludeChildSemantics: true,
                                    borderRadius: BorderRadius.circular(
                                      VelaRadius.pill,
                                    ),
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
                        ),
                      );
                    }),
                    if (_examplesNextOffset != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: VelaButton(
                          label: '加载更多原句',
                          variant: VelaButtonVariant.ghost,
                          compact: true,
                          loading: _loadingMoreExamples,
                          onPressed: _loadMoreExamples,
                        ),
                      ),
                  ],

                  if (_borrowedOrigins.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Text(
                          '借词来源（搭子提供）',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Container(height: 1, color: p.borderSubtle),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ..._borrowedOrigins.map((origin) {
                      final timeStr = DateFormat('MM-dd HH:mm').format(
                        origin.offeredAt.toLocal(),
                      );
                      final shortSession = origin.sessionId.length >= 8
                          ? origin.sessionId.substring(0, 8)
                          : origin.sessionId;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: VelaSurfaceCard(
                          padding: const EdgeInsets.all(12),
                          borderRadius: VelaRadius.module,
                          color: p.surface2,
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      origin.fragment,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall,
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '搭子提供 · $timeStr · 会话 $shortSession',
                                      style: VelaTheme.mono(
                                        color: p.inkMuted,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              _TagPill(label: '借半句收入', color: p.cyan),
                            ],
                          ),
                        ),
                      );
                    }),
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

class _ExampleEditDialog extends StatefulWidget {
  const _ExampleEditDialog({
    required this.word,
    required this.example,
    required this.onSubmit,
  });

  final String word;
  final VocabExample example;
  final Future<VocabExample> Function(String sentence) onSubmit;

  @override
  State<_ExampleEditDialog> createState() => _ExampleEditDialogState();
}

class _ExampleEditDialogState extends State<_ExampleEditDialog> {
  late final TextEditingController _ctrl;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.example.sentence);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final nextText = _ctrl.text.trim();
    if (nextText.isEmpty) {
      setState(() => _error = '原句不能为空。');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final res = await widget.onSubmit(nextText);
      if (mounted) {
        Navigator.of(context).pop((updated: res, conflict: false));
      }
    } on MemoryHttpException catch (err) {
      if (!mounted) return;
      if (err.status == 409) {
        Navigator.of(context).pop((updated: null, conflict: true));
        return;
      }
      setState(() {
        _saving = false;
        _error = err.status == 422
            ? '请保留包含“${widget.word}”的完整单句。'
            : MemoryHttpException.describeError(err);
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = MemoryHttpException.describeError(err);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('改正原句'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const ValueKey<String>('example_edit_field'),
            controller: _ctrl,
            enabled: !_saving,
            maxLines: 3,
            maxLength: 240,
            decoration: const InputDecoration(
              labelText: '原句内容',
              hintText: '保持单句并包含目标表达',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: context.vela.vermilion, fontSize: 12),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? '保存中…' : '保存'),
        ),
      ],
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({
    required this.label,
    required this.color,
    this.filled = false,
  });

  final String label;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(VelaRadius.pill),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: VelaTheme.mono(
          color: filled ? Colors.white : color,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
