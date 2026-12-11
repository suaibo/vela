import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/main.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/services/memory_backend.dart';
import 'package:vela/state/vela_controller.dart';

void main() {
  testWidgets(
    'offline startup exposes navigation and recovers without demo words',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final storage = InMemoryVelaStorage();
      await storage.saveSettings(
        const AppSettings(apiKey: 'fixture', preferDemoMode: false),
      );
      final blocked = Completer<http.Response>();
      var reads = 0;
      final c = VelaController(
        storage: storage,
        memoryBackend: MemoryBackend(
          baseUrl: 'http://localhost',
          token: 'fixture',
          client: MockClient((req) async {
            if (req.url.path == '/v1/vocab/targets') {
              if (++reads == 1) return blocked.future;
              return http.Response(
                '{"items":[{"term":"recovered","selected":true,"self_status":"queued","created_at":"2026-12-11T00:00:00Z"}]}',
                200,
              );
            }
            return http.Response('{"items":[]}', 200);
          }),
        ),
      );
      addTearDown(c.dispose);
      await t.pumpWidget(VelaApp(controller: c));
      Future<void> advance() async {
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 80));
        }
      }

      await advance();
      expect(reads, 1);
      final nav = find.byKey(const ValueKey('nav_tab_vocab'));
      expect(nav, findsOneWidget);
      await t.tap(nav);
      await advance();
      expect(find.text('正在读取个人词单…'), findsOneWidget);
      expect(c.vocab, isEmpty);
      blocked.complete(http.Response('{}', 503));
      await advance();
      expect(c.vocab, isEmpty);
      await t.tap(find.text('重试读取词单'));
      await advance();
      expect(c.vocab.single.word, 'recovered');
      expect(
        find.byKey(const ValueKey('vocab_detail_recovered')),
        findsOneWidget,
      );
      expect(c.lastError, isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
