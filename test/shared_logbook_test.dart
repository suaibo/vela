import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/screens/memory_screen.dart';
import 'package:vela/services/memory_backend.dart';
import 'package:vela/state/vela_controller.dart';
import 'package:vela/theme/vela_theme.dart';

void main() {
  testWidgets(
    'logbook separates server time, unknown calls and tied cursor times',
    (t) async {
      const at = '2026-12-11T01:02:03.123456Z';
      const id = '6ecbfc52-5445-41a8-88f4-9e12d7b4de42';
      final reads = <Uri>[];
      final backend = MemoryBackend(
        baseUrl: 'http://localhost',
        token: 'fixture',
        client: MockClient((request) async {
          final url = request.url;
          if (url.path == '/v1/progress/daily') {
            reads.add(url);
            return http.Response(
              jsonEncode({
                'confirmed_streak_days': 2,
                'items': [
                  {
                    'day': '2026-12-11',
                    'turns': 1,
                    'known_seconds': 0,
                    'untimed_calls': 1,
                    'floor_met': null,
                  },
                ],
              }),
              200,
            );
          }
          if (url.path == '/v1/episodes') {
            reads.add(url);
            final more = url.queryParameters.containsKey('before');
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'session_id': more ? 'old' : id,
                    'sort_at': at,
                    'duration_seconds': more ? null : 185,
                    'user_turns': 4,
                    'saved': more ? 0 : 2,
                    'limited_turns': more ? 1 : 0,
                  },
                ],
                'next': more ? null : {'before': at, 'before_id': id},
              }),
              200,
            );
          }
          return http.Response('{"items":[]}', 200);
        }),
      );
      final storage = InMemoryVelaStorage();
      await storage.saveSettings(
        const AppSettings(
          apiKey: 'fixture',
          preferDemoMode: false,
          floorMinutes: 5,
        ),
      );
      final c = VelaController(storage: storage, memoryBackend: backend);
      addTearDown(c.dispose);
      await c.initialize();
      final localCount = c.episodes.length;
      await t.pumpWidget(
        MaterialApp(
          theme: VelaTheme.dark(),
          home: Scaffold(body: MemoryScreen(controller: c)),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('mem_subtab_logbook')));
      await t.pumpAndSettle();
      expect(reads, isEmpty);
      await t.tap(find.text('跨设备通话与保底'));
      await t.pumpAndSettle();
      expect(find.textContaining('3 分 5 秒'), findsOneWidget);
      expect(find.textContaining('时长未记录'), findsOneWidget);
      expect(find.textContaining('未达标'), findsNothing);
      final daily = reads.singleWhere((url) => url.path.endsWith('daily'));
      expect(daily.queryParameters, {
        'timezone': 'Asia/Shanghai',
        'floor_minutes': '5',
      });
      await t.tap(find.text('更早的通话'));
      await t.pumpAndSettle();
      expect(reads.last.queryParameters['before'], at);
      expect(reads.last.queryParameters['before_id'], id);
      expect(find.textContaining('时长未记录'), findsNWidgets(2));
      expect(find.textContaining('1 段未完整提取'), findsOneWidget);
      expect(c.episodes.length, localCount);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
