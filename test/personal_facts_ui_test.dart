import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/screens/memory_screen.dart';
import 'package:vela/services/audio_engine.dart';
import 'package:vela/services/memory_backend.dart';
import 'package:vela/state/vela_controller.dart';
import 'package:vela/theme/vela_theme.dart';

class _SilentPlayer implements VelaPcmPlayer {
  @override
  Future<void> dispose() async {}
  @override
  Future<void> enqueuePcm24k(dynamic data) async {}
  @override
  Future<void> flush() async {}
  @override
  Future<void> interrupt() async {}
  @override
  Future<void> unlock() async {}
  @override
  Stream<double> get outputAmplitudeStream => const Stream.empty();
}

void main() {
  Future<void> pumpFrames(WidgetTester tester, {int count = 6}) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets(
    'MemoryScreen loads personal facts, handles ETag edit, 412 conflict reload, withdraw and 204 delete',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1024, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      var cityValue = 'Lima';
      var cityVersion = '7076a6cf-5c07-5f93-a772-c3db7a75f2fe';
      var simulateConflictOnce = true;
      var cityDeleted = false;
      final history = <Map<String, dynamic>>[
        {
          'version': '7076a6cf-5c07-5f93-a772-c3db7a75f2fe',
          'key': 'mae/home_city',
          'value': 'Lima',
          'effective_at': '2026-12-09T15:56:59+00:00',
          'source_session': '944ebf03-8787-47e0-a27c-ac1d972329d7',
          'revises': null,
        },
      ];
      final seenIfMatch = <String>[];
      final creates = <http.Request>[];

      final backend = MemoryBackend(
        baseUrl: 'http://127.0.0.1:56441',
        token: 'owner-token',
        client: MockClient((request) async {
          if (request.method == 'GET' && request.url.path == '/v1/vocab/targets') {
            return http.Response('{"items":[],"next":null}', 200);
          }
          if (request.method == 'POST' && request.url.path == '/v1/facts') {
            creates.add(request);
            if (creates.length == 1) return http.Response('{}', 503);
            return http.Response(jsonEncode({
              'version': cityVersion,
              'key': 'user/home_city',
              'value': 'Dublin',
              'effective_at': '2026-12-11T14:30:00Z',
              'source': 'owner',
            }), 200, headers: {'ETag': '"$cityVersion"'});
          }
          if (request.method == 'GET' && request.url.path == '/v1/facts') {
            final after = request.url.queryParameters['after'];
            if (after == null) {
              return http.Response.bytes(
                utf8.encode(jsonEncode({
                  'items': [
                    if (!cityDeleted)
                      {
                        'version': cityVersion,
                        'key': 'mae/home_city',
                        'value': cityValue,
                        'effective_at': '2026-12-09T15:56:59+00:00',
                        'source_session': '944ebf03-8787-47e0-a27c-ac1d972329d7',
                        'revises': null,
                      },
                  ],
                  'next': 'cursor-page-2',
                })),
                200,
              );
            }
            expect(after, 'cursor-page-2');
            return http.Response.bytes(
              utf8.encode(jsonEncode({
                'items': [
                  {
                    'version': '894c417d-1979-516c-8c79-421b005c8e8a',
                    'key': 'user/practice_partner',
                    'value': 'Mae',
                    'effective_at': '2026-12-09T15:56:59+00:00',
                    'source_session': '944ebf03-8787-47e0-a27c-ac1d972329d7',
                    'revises': null,
                  },
                ],
                'next': null,
              })),
              200,
            );
          }
          if (request.method == 'GET' &&
              request.url.path.startsWith('/v1/facts/') &&
              !request.url.path.endsWith('/history')) {
            final ref = request.url.pathSegments.last;
            final known = history.any((row) => row['version'] == ref);
            if (!known || cityDeleted) {
              return http.Response('{"detail":"Unknown fact"}', 404);
            }
            return http.Response.bytes(
              utf8.encode(jsonEncode({
                'version': cityVersion,
                'key': 'mae/home_city',
                'value': cityValue,
                'effective_at': '2026-12-09T15:57:01+00:00',
                'source': history.length > 1 ? 'owner' : null,
                'source_session': history.length > 1
                    ? null
                    : '944ebf03-8787-47e0-a27c-ac1d972329d7',
                'revises': history.length > 1 ? history[1]['version'] : null,
              })),
              200,
              headers: {'ETag': '"$cityVersion"'},
            );
          }
          if (request.method == 'GET' &&
              request.url.path.endsWith('/history')) {
            return http.Response.bytes(
              utf8.encode(jsonEncode({'items': history, 'next': null})),
              200,
            );
          }
          if (request.method == 'PATCH' &&
              request.url.path.startsWith('/v1/facts/')) {
            final ifMatch = request.headers['If-Match'];
            expect(ifMatch, isNotNull);
            seenIfMatch.add(ifMatch!);
            if (simulateConflictOnce) {
              simulateConflictOnce = false;
              cityValue = 'Bern';
              cityVersion = 'b0000000-0000-4000-8000-000000000002';
              history.insert(0, {
                'version': cityVersion,
                'key': 'mae/home_city',
                'value': cityValue,
                'effective_at': '2026-12-09T15:57:00+00:00',
                'source': 'owner',
                'revises': '7076a6cf-5c07-5f93-a772-c3db7a75f2fe',
              });
              return http.Response(
                '{"detail":"Fact has changed. Read its current version."}',
                412,
              );
            }
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            cityValue = body['value'] as String;
            final prev = cityVersion;
            cityVersion = '6043255c-f5d3-4d6b-8234-e8d4dd108312';
            final updated = {
              'version': cityVersion,
              'key': 'mae/home_city',
              'value': cityValue,
              'effective_at': '2026-12-09T15:57:02+00:00',
              'source': 'owner',
              'revises': prev,
            };
            history.insert(0, updated);
            return http.Response.bytes(
              utf8.encode(jsonEncode(updated)),
              200,
              headers: {'ETag': '"$cityVersion"'},
            );
          }
          if (request.method == 'DELETE' &&
              request.url.path == '/v1/facts/$cityVersion') {
            expect(request.headers['If-Match'], '"$cityVersion"');
            cityDeleted = true;
            return http.Response('', 204);
          }
          return http.Response('{"detail":"unexpected ${request.method} ${request.url}"}', 500);
        }),
      );

      final controller = VelaController(
        storage: InMemoryVelaStorage(),
        audioEngine: VelaAudioEngine(player: _SilentPlayer()),
        memoryBackend: backend,
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.updateSettings(
        controller.settings.copyWith(apiKey: 'synthetic', preferDemoMode: false),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: VelaTheme.dark(),
          home: Scaffold(body: MemoryScreen(controller: controller)),
        ),
      );
      await pumpFrames(tester);

      // Page 1 cloud fact loaded and separated cleanly from local anchors sub-tab.
      expect(find.text('云端同步'), findsOneWidget);
      expect(find.text('Mae 的居住城市'), findsOneWidget);
      expect(find.text('Lima'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('mem_subtab_anchors')), findsOneWidget);

      // Load page 2 via cursor.
      await tester.tap(find.text('加载更多事实'));
      await pumpFrames(tester);
      expect(find.text('口语搭档'), findsOneWidget);
      expect(find.text('Mae'), findsOneWidget);

      // Open Mae's home city sheet.
      await tester.tap(find.text('Mae 的居住城市'));
      await pumpFrames(tester);
      expect(find.text('修订历史'), findsOneWidget);

      // Attempt edit -> triggers 412 conflict -> reloads latest version ("Bern") & ETag.
      await tester.enterText(
        find.byKey(const ValueKey<String>('fact_value_field')),
        'Oslo',
      );
      await tester.tap(find.text('保存修订'));
      await pumpFrames(tester);
      expect(find.textContaining('服务端当前值：Bern'), findsOneWidget);

      // Retry with refreshed ETag -> succeeds!
      await tester.tap(find.text('保存修订'));
      await pumpFrames(tester);
      expect(seenIfMatch, [
        '"7076a6cf-5c07-5f93-a772-c3db7a75f2fe"',
        '"b0000000-0000-4000-8000-000000000002"',
      ]);
      expect(find.text('Oslo'), findsWidgets);

      // Permanently delete (204) -> confirmation dialog -> removes from list.
      await tester.tap(find.text('永久删除'));
      await pumpFrames(tester);
      await tester.tap(find.text('永久删除').last);
      await pumpFrames(tester);
      expect(cityDeleted, isTrue);
      expect(find.text('Mae 的居住城市'), findsNothing);

      final localCount = controller.memories.length;
      await tester.tap(find.byKey(const ValueKey('memory_add_btn')));
      await pumpFrames(tester);
      expect(find.text('新增云端事实'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('fact_value')), 'Dublin');
      await tester.tap(find.text('保存到个人服务'));
      await pumpFrames(tester);
      expect(creates, hasLength(1));
      await tester.tap(find.text('保存到个人服务'));
      await pumpFrames(tester);
      expect(creates, hasLength(2));
      expect(creates.first.headers['Idempotency-Key'], isNotEmpty);
      expect(creates.last.headers['Idempotency-Key'], creates.first.headers['Idempotency-Key']);
      expect(jsonDecode(creates.last.body), {'field':'home_city','value':'Dublin','subject':'user'});
      expect(find.text('Dublin'), findsOneWidget);
      expect(controller.memories.length, localCount);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
