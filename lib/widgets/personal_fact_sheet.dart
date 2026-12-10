import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/vela_models.dart';
import '../services/memory_backend.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import 'specular_glass.dart';
import 'tactile_button.dart';

/// Opens the detail, ETag-guarded edit/withdraw/forget, and revision-history
/// sheet for a single fact stored in the personal memory service (`/v1/facts`).
Future<void> showPersonalFactSheet(
  BuildContext context, {
  required VelaController controller,
  required PersonalFact initialFact,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _PersonalFactSheet(
      controller: controller,
      initialFact: initialFact,
    ),
  );
}

class _PersonalFactSheet extends StatefulWidget {
  const _PersonalFactSheet({
    required this.controller,
    required this.initialFact,
  });

  final VelaController controller;
  final PersonalFact initialFact;

  @override
  State<_PersonalFactSheet> createState() => _PersonalFactSheetState();
}

class _PersonalFactSheetState extends State<_PersonalFactSheet> {
  late PersonalFact _fact;
  late final TextEditingController _valueCtrl;
  String? _selectedEnum;

  List<PersonalFact> _history = const [];
  String? _historyNext;
  bool _loading = true;
  bool _loadingMoreHistory = false;
  bool _submitting = false;
  String? _error;
  String? _conflictNotice;

  bool get _isFeedbackField => _fact.field == 'feedback_timing';
  bool get _isExamField => _fact.field == 'database_exam';
  bool get _isDateField => _fact.field == 'practice_date';
  bool get _usesEnumPicker => _isFeedbackField || _isExamField;

  @override
  void initState() {
    super.initState();
    _fact = widget.initialFact;
    _valueCtrl = TextEditingController(text: _fact.value ?? '');
    _selectedEnum = _fact.value;
    _loadLatestAndHistory(syncInput: true);
  }

  @override
  void dispose() {
    _valueCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadLatestAndHistory({required bool syncInput}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object>([
        widget.controller.loadPersonalFactDetail(_fact.version),
        widget.controller.loadPersonalFactHistory(_fact.version),
      ]);
      if (!mounted) return;
      final latest = results[0] as PersonalFact;
      final historyPage = results[1] as PersonalFactPage;
      setState(() {
        _fact = latest;
        if (syncInput) {
          _valueCtrl.text = latest.value ?? '';
          _selectedEnum = latest.value;
        }
        _history = historyPage.items;
        _historyNext = historyPage.next;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = MemoryHttpException.describeError(
          error,
          fallback: '无法读取该事实的最新版本，请稍后重试。',
        );
      });
    }
  }

  Future<void> _loadMoreHistory() async {
    final beforeRaw = _historyNext;
    if (_loadingMoreHistory || beforeRaw == null) return;
    final before = DateTime.tryParse(beforeRaw);
    if (before == null) return;
    setState(() => _loadingMoreHistory = true);
    try {
      final page = await widget.controller.loadPersonalFactHistory(
        _fact.version,
        before: before,
      );
      if (!mounted) return;
      final seen = {for (final item in _history) item.version};
      setState(() {
        _history = [
          ..._history,
          for (final item in page.items)
            if (seen.add(item.version)) item,
        ];
        _historyNext = page.next;
        _loadingMoreHistory = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingMoreHistory = false;
        _error = MemoryHttpException.describeError(error);
      });
    }
  }

  Future<void> _pickDate() async {
    final initial = DateTime.tryParse(_valueCtrl.text.trim()) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked == null || !mounted) return;
    final formatted = DateFormat('yyyy-MM-dd').format(picked);
    setState(() => _valueCtrl.text = formatted);
  }

  Future<void> _saveRevision() async {
    final etag = _fact.etag;
    if (etag == null || etag.isEmpty) {
      await _loadLatestAndHistory(syncInput: false);
      return;
    }
    final nextValue = _usesEnumPicker
        ? (_selectedEnum ?? '').trim()
        : _valueCtrl.text.trim();
    if (nextValue.isEmpty) {
      setState(() => _error = '请输入新的内容，或点击“撤回此事实”。');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
      _conflictNotice = null;
    });
    try {
      final updated = await widget.controller.patchPersonalFact(
        _fact.version,
        value: nextValue,
        ifMatch: etag,
      );
      if (!mounted) return;
      final historyPage = await widget.controller.loadPersonalFactHistory(
        updated.version,
      );
      if (!mounted) return;
      setState(() {
        _fact = updated;
        _valueCtrl.text = updated.value ?? '';
        _selectedEnum = updated.value;
        _history = historyPage.items;
        _historyNext = historyPage.next;
        _submitting = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已保存修订'),
          duration: Duration(milliseconds: 1400),
        ),
      );
    } on MemoryHttpException catch (error) {
      if (!mounted) return;
      if (error.status == 412 || error.status == 428) {
        setState(() {
          _submitting = false;
          _conflictNotice = '另一台设备已更新此事实，已为您重新读取最新版本，请核对后再提交。';
        });
        await _loadLatestAndHistory(syncInput: false);
        await widget.controller.refreshPersonalFacts(silent: true);
        return;
      }
      if (error.status == 404) {
        await widget.controller.refreshPersonalFacts(silent: true);
      }
      setState(() {
        _submitting = false;
        _error = MemoryHttpException.describeError(error);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = MemoryHttpException.describeError(error);
      });
    }
  }

  Future<void> _withdrawFact() async {
    final etag = _fact.etag;
    if (etag == null || etag.isEmpty) {
      await _loadLatestAndHistory(syncInput: false);
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
      _conflictNotice = null;
    });
    try {
      await widget.controller.patchPersonalFact(
        _fact.version,
        value: null,
        ifMatch: etag,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已撤回该事实（保留历史版本）'),
          duration: Duration(milliseconds: 1500),
        ),
      );
    } on MemoryHttpException catch (error) {
      if (!mounted) return;
      if (error.status == 412 || error.status == 428) {
        setState(() {
          _submitting = false;
          _conflictNotice = '版本已变化，已刷新最新内容，请核对后再操作。';
        });
        await _loadLatestAndHistory(syncInput: true);
        await widget.controller.refreshPersonalFacts(silent: true);
        return;
      }
      setState(() {
        _submitting = false;
        _error = MemoryHttpException.describeError(error);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = MemoryHttpException.describeError(error);
      });
    }
  }

  Future<void> _confirmAndDelete() async {
    final etag = _fact.etag;
    if (etag == null || etag.isEmpty) {
      await _loadLatestAndHistory(syncInput: false);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('永久删除这条事实？'),
        content: const Text('将彻底抹除该事实及其全部历史版本，并阻止旧通话补录重建。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('永久删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _submitting = true;
      _error = null;
      _conflictNotice = null;
    });
    try {
      await widget.controller.deletePersonalFact(
        _fact.version,
        ifMatch: etag,
        factKey: _fact.key,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已永久删除该事实'),
          duration: Duration(milliseconds: 1500),
        ),
      );
    } on MemoryHttpException catch (error) {
      if (!mounted) return;
      if (error.status == 412 || error.status == 428) {
        setState(() {
          _submitting = false;
          _conflictNotice = '另一台设备已更改该事实，已刷新最新版本，请核对后再删除。';
        });
        await _loadLatestAndHistory(syncInput: true);
        await widget.controller.refreshPersonalFacts(silent: true);
        return;
      }
      setState(() {
        _submitting = false;
        _error = MemoryHttpException.describeError(error);
      });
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
    final timeStr = DateFormat('yyyy-MM-dd HH:mm').format(
      _fact.effectiveAt.toLocal(),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 24, 12, 12 + bottomInset),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 620, maxHeight: maxH),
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
                            Text(
                              _fact.displayLabelZh,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${_fact.key} · ${_fact.provenanceLabelZh} · $timeStr',
                              style: VelaTheme.mono(
                                color: p.inkMuted,
                                fontSize: 10.5,
                              ),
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
                  if (_conflictNotice != null) ...[
                    _NoticeBanner(
                      color: p.vermilion,
                      icon: PhosphorIconsRegular.warningCircle,
                      title: _conflictNotice!,
                      detail: '服务端当前值：${_fact.displayValueZh}',
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_error != null) ...[
                    _NoticeBanner(
                      color: p.vermilion,
                      icon: PhosphorIconsRegular.warningCircle,
                      title: _error!,
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  else ...[
                    // Current value editor
                    if (_isFeedbackField)
                      _EnumChoiceGroup(
                        options: const [
                          ('after_chat', '聊完再纠错'),
                          ('during_chat', '边聊边纠错'),
                        ],
                        selected: _selectedEnum,
                        onSelect: (v) => setState(() => _selectedEnum = v),
                      )
                    else if (_isExamField)
                      _EnumChoiceGroup(
                        options: const [
                          ('finished', '已考完'),
                          ('upcoming', '待考试'),
                        ],
                        selected: _selectedEnum,
                        onSelect: (v) => setState(() => _selectedEnum = v),
                      )
                    else
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: const ValueKey<String>('fact_value_field'),
                              controller: _valueCtrl,
                              enabled: !_submitting,
                              decoration: InputDecoration(
                                labelText: '当前值',
                                hintText: _isDateField ? 'YYYY-MM-DD' : '输入修订后的内容',
                              ),
                            ),
                          ),
                          if (_isDateField) ...[
                            const SizedBox(width: 8),
                            VelaIconButton(
                              icon: PhosphorIconsRegular.calendarBlank,
                              tooltip: '选择日期',
                              size: 42,
                              onPressed: _submitting ? null : _pickDate,
                            ),
                          ],
                        ],
                      ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        VelaButton(
                          label: '保存修订',
                          icon: PhosphorIconsRegular.check,
                          variant: VelaButtonVariant.primary,
                          compact: true,
                          loading: _submitting,
                          onPressed: _submitting ? null : _saveRevision,
                        ),
                        if (!_fact.isWithdrawn)
                          VelaButton(
                            label: '撤回事实',
                            icon: PhosphorIconsRegular.arrowCounterClockwise,
                            variant: VelaButtonVariant.secondary,
                            compact: true,
                            onPressed: _submitting ? null : _withdrawFact,
                          ),
                        VelaButton(
                          label: '永久删除',
                          icon: PhosphorIconsRegular.trash,
                          variant: VelaButtonVariant.danger,
                          compact: true,
                          onPressed: _submitting ? null : _confirmAndDelete,
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Text(
                          '修订历史',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Container(height: 1, color: p.borderSubtle),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '${_history.length} 条',
                          style: VelaTheme.mono(color: p.inkMuted, fontSize: 10.5),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_history.isEmpty)
                      Text(
                        '暂无修订记录',
                        style: Theme.of(context).textTheme.bodySmall,
                      )
                    else
                      Column(
                        children: _history.map((rev) {
                          final revTime = DateFormat('MM-dd HH:mm').format(
                            rev.effectiveAt.toLocal(),
                          );
                          final isCurrent = rev.version == _fact.version;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: VelaSurfaceCard(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              borderRadius: VelaRadius.module,
                              color: p.surface2,
                              borderColor: isCurrent
                                  ? p.cyan.withValues(alpha: 0.45)
                                  : p.borderSubtle,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          rev.displayValueZh,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleSmall
                                              ?.copyWith(
                                                color: rev.isWithdrawn
                                                    ? p.inkMuted
                                                    : p.inkPrimary,
                                              ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          '${rev.provenanceLabelZh} · $revTime',
                                          style: VelaTheme.mono(
                                            color: p.inkMuted,
                                            fontSize: 10,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (isCurrent)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: p.accentSoft,
                                        borderRadius: BorderRadius.circular(
                                          VelaRadius.pill,
                                        ),
                                      ),
                                      child: Text(
                                        '当前',
                                        style: VelaTheme.mono(
                                          color: p.cyan,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    if (_historyNext != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: VelaButton(
                          label: '加载更早记录',
                          variant: VelaButtonVariant.ghost,
                          compact: true,
                          loading: _loadingMoreHistory,
                          onPressed: _loadMoreHistory,
                        ),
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

class _EnumChoiceGroup extends StatelessWidget {
  const _EnumChoiceGroup({
    required this.options,
    required this.selected,
    required this.onSelect,
  });

  final List<(String, String)> options;
  final String? selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: options.map((opt) {
        final (value, label) = opt;
        final active = selected == value;
        return TactilePress(
          onTap: () => onSelect(value),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: active ? p.accentSoft : p.surface2,
              borderRadius: BorderRadius.circular(VelaRadius.pill),
              border: Border.all(
                color: active
                    ? p.accent.withValues(alpha: 0.65)
                    : p.borderSubtle,
              ),
            ),
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: active ? p.inkPrimary : p.inkSecondary,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({
    required this.color,
    required this.icon,
    required this.title,
    this.detail,
  });

  final Color color;
  final IconData icon;
  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(VelaRadius.module),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: p.inkPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    detail!,
                    style: VelaTheme.mono(color: p.inkSecondary, fontSize: 10.5),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
