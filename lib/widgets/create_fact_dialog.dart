import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../services/memory_backend.dart';
import '../state/vela_controller.dart';

class CreateFactDialog extends StatefulWidget {
  const CreateFactDialog({super.key, required this.controller});
  final VelaController controller;

  @override
  State<CreateFactDialog> createState() => _CreateFactDialogState();
}

class _CreateFactDialogState extends State<CreateFactDialog> {
  static const _fields = {
    'home_city': '居住城市',
    'practice_partner': '口语搭档',
    'practice_date': '下次口语练习',
    'feedback_timing': '纠错时机',
    'speaking_goal': '口语目标',
    'preferred_topic': '偏好聊天话题',
    'used_expression': '用过的英语表达',
    'database_exam': '数据库考试状态',
  };
  static const _options = {
    'feedback_timing': {'after_chat': '聊完再纠错', 'during_chat': '边聊边纠错'},
    'database_exam': {'finished': '已考完', 'upcoming': '待考试'},
  };

  String _field = 'home_city';
  final _subject = TextEditingController();
  final _value = TextEditingController();
  String? _choice;
  String? _error;
  bool _saving = false;
  (String, String, String)? _previous;
  String? _requestId;

  @override
  void dispose() {
    _subject.dispose();
    _value.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final who = _field == 'home_city' ? _subject.text.trim() : '';
    final subject = who.isEmpty || who == '我' ? 'user' : who;
    final value = _choice ?? _value.text.trim();
    if (value.isEmpty) {
      setState(() => _error = '请填写或选择内容。');
      return;
    }
    final payload = (subject, _field, value);
    if (_previous != payload) {
      _previous = payload;
      _requestId = const Uuid().v4();
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.controller.createPersonalFact(
        subject: subject,
        field: _field,
        value: value,
        requestId: _requestId!,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      final status = error is MemoryHttpException ? error.status : null;
      if (status == 409 || status == 410) {
        await widget.controller.refreshPersonalFacts();
        if (!mounted) return;
      }
      setState(() {
        _saving = false;
        _error = switch (status) {
          409 => '这条事实已存在，请返回列表核对后编辑。',
          410 => '这次提交的事实已被删除，未重新创建。',
          422 => '请检查人名、日期或内容格式，内容中不能有斜线。',
          _ => MemoryHttpException.describeError(
            error,
            fallback: '未确认是否保存，请重试。',
          ),
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = _options[_field];
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        scrollable: true,
        title: const Text('新增云端事实'),
        content: AbsorbPointer(
          absorbing: _saving,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _field,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '类别'),
                items: [
                  for (final entry in _fields.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: (field) {
                  if (field == null || field == _field) return;
                  setState(() {
                    _field = field;
                    _choice = null;
                    _value.clear();
                    _subject.clear();
                    _error = null;
                  });
                },
              ),
              if (_field == 'home_city')
                TextField(
                  controller: _subject,
                  maxLength: 60,
                  decoration: const InputDecoration(labelText: '姓名（留空表示自己）'),
                ),
              if (options != null)
                DropdownButtonFormField<String>(
                  key: ValueKey(_field),
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '内容'),
                  items: [
                    for (final entry in options.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: (choice) => setState(() => _choice = choice),
                )
              else
                TextField(
                  key: const ValueKey('fact_value'),
                  controller: _value,
                  maxLength: 160,
                  decoration: InputDecoration(
                    labelText: _fields[_field],
                    hintText: switch (_field) {
                      'practice_date' => 'YYYY-MM-DD',
                      'used_expression' => '如 put off，最多六个英文单词',
                      _ => null,
                    },
                  ),
                ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? '正在保存…' : '保存到个人服务'),
          ),
        ],
      ),
    );
  }
}
