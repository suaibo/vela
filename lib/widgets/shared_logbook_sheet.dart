import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/shared_logbook.dart';
import '../services/memory_backend.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';

class SharedLogbookSheet extends StatefulWidget {
  const SharedLogbookSheet({super.key, required this.controller});

  final VelaController controller;

  @override
  State<SharedLogbookSheet> createState() => _SharedLogbookSheetState();
}

class _SharedLogbookSheetState extends State<SharedLogbookSheet> {
  final _calls = <SharedCall>[];
  SharedFloor? _floor;
  CallCursor? _cursor;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final c = widget.controller;
      final (page, floor) = await (
        c.loadSharedCalls(cursor: _cursor),
        _floor == null ? c.loadSharedFloor() : Future.value(_floor!),
      ).wait;
      if (!mounted) return;
      if (page.next != null && _cursor == page.next) {
        throw const FormatException('无法读取下一页，请重新打开。');
      }
      _floor = floor;
      _cursor = page.next;
      final known = _calls.map((call) => call.id).toSet();
      _calls.addAll(page.calls.where((call) => known.add(call.id)));
    } catch (error) {
      if (!mounted) return;
      _error = MemoryHttpException.describeError(
        error is ParallelWaitError<Object, (AsyncError?, AsyncError?)>
            ? (error.errors.$1 ?? error.errors.$2)!.error
            : error,
        fallback: '未能读取共享记录，请检查个人主机。',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _duration(int? seconds) =>
      seconds == null ? '时长未记录' : '${seconds ~/ 60} 分 ${seconds % 60} 秒';

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final floor = _floor;
    final minutes = widget.controller.settings.floorMinutes;
    return FractionallySizedBox(
      heightFactor: 0.82,
      child: SafeArea(
        top: false,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          itemCount: _calls.length + 2,
          itemBuilder: (context, i) {
            if (i == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '跨设备通话与进度',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      const CloseButton(),
                    ],
                  ),
                  Text('仅统计个人服务已确认的通话，按北京时间归日。每天 $minutes 分钟或 3 轮达标。'),
                  if (floor != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      '已确认连续达标 ${floor.streak} 天',
                      style: TextStyle(color: p.markerInk),
                    ),
                    for (final d in floor.days.reversed)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          '${d.day.substring(5)}  ·  ${d.turns} 轮  ·  ${d.untimedCalls > 0 ? '已知 ' : ''}${_duration(d.knownSeconds)}'
                          '${d.untimedCalls > 0 ? '（${d.untimedCalls} 通时长未记录）' : ''}'
                          '  ${switch (d.met) {
                            true => '达标',
                            false => '未达标',
                            null => '待核实',
                          }}',
                        ),
                      ),
                    const Divider(),
                    if (_calls.isEmpty) const Text('还没有已确认的通话。'),
                  ],
                ],
              );
            }
            if (i > _calls.length) {
              return Column(
                children: [
                  if (_loading)
                    const LinearProgressIndicator()
                  else if (_error != null) ...[
                    Text(_error!),
                    TextButton(onPressed: _load, child: const Text('重试')),
                  ] else if (_cursor != null)
                    TextButton(onPressed: _load, child: const Text('更早的通话')),
                ],
              );
            }
            final call = _calls[i - 1];
            final date = DateFormat(
              'yyyy-MM-dd HH:mm',
            ).format(call.at.toUtc().add(const Duration(hours: 8)));
            return Padding(
              key: ValueKey(call.id),
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$date  ·  ${_duration(call.seconds)}'),
                  Text(
                    '我说了 ${call.turns} 轮  ·  保存 ${call.saved} 条记忆'
                    '${call.limited > 0 ? '  ·  ${call.limited} 段未完整提取' : ''}',
                    style: TextStyle(color: p.inkMuted),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
