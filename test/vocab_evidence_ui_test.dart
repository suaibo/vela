import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/screens/vocab_screen.dart';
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
    'VocabScreen supports exam catalog search, cross-day original sentence attribution, 409 edit conflict and 204 delete',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1100, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final targets = <Map<String, dynamic>>[
        {
          'term': 'put off',
          'meaning_zh': '推迟',
          'phonetic': '',
          'example_en': '',
          'selected': false,
          'self_status': 'queued',
          'created_at': '2026-12-07T10:00:00+00:00',
          'updated_at': '2026-12-09T10:00:00+00:00',
          'planned_sessions': 1,
          'assistant_sessions': 1,
          'asked_sessions': 0,
          'repeated_sessions': 1,
          'used_sessions': 1,
          'source': 'custom',
          'chat_gloss_zh': '推迟',
        },
      ];
      final examples = <Map<String, dynamic>>[
        {
          'id': 'ex-checkup',
          'term': 'put off',
          'session_id': '86a0147e-032e-45b0-980b-abe8dcb26f78',
          'spoken_at': '2026-12-09T15:57:00+00:00',
          'role': 'user',
          'kind': 'user_first',
          'sentence': 'I kept putting it off.',
          'topic': '体检',
          'revision': 1,
          'assistant_first': null,
        },
        {
          'id': 'ex-tied',
          'term': 'put off',
          'session_id': 'aaaa147e-032e-45b0-980b-abe8dcb26f78',
          'spoken_at': '2026-12-08T12:00:00+00:00',
          'role': 'user',
          'kind': 'user_order_unknown',
          'sentence': 'We put it off briefly.',
          'topic': null,
          'revision': 1,
          'assistant_first': null,
        },
        {
          'id': 'ex-followup',
          'term': 'put off',
          'session_id': '944ebf03-8787-47e0-a27c-ac1d972329d7',
          'spoken_at': '2026-12-07T15:56:59+00:00',
          'role': 'user',
          'kind': 'user_followup',
          'sentence': 'Yeah, I put it off.',
          'topic': '报名',
          'revision': 1,
          'assistant_first': null,
        },
        {
          'id': 'ex-assistant',
          'term': 'put off',
          'session_id': '944ebf03-8787-47e0-a27c-ac1d972329d7',
          'spoken_at': '2026-12-07T15:56:58+00:00',
          'role': 'assistant',
          'kind': 'assistant_use',
          'sentence': 'What made you put it off?',
          'topic': '报名',
          'revision': 1,
          'assistant_first': true,
        },
      ];
      var conflictOnce = true;

      final backend = MemoryBackend(
        baseUrl: 'http://127.0.0.1:56441',
        token: 'owner-token',
        client: MockClient((request) async {
          if (request.method == 'GET' && request.url.path == '/v1/vocab/targets') {
            return http.Response.bytes(
              utf8.encode(jsonEncode({'items': targets, 'next': null})),
              200,
            );
          }
          if (request.method == 'GET' && request.url.path == '/v1/vocab/catalog') {
            final q = request.url.queryParameters['q'] ?? '';
            final offset = int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
            if (q == 'sustain') {
              return http.Response.bytes(
                utf8.encode(jsonEncode({
                  'source': 'ECDICT ky @ 39cfb967',
                  'total': 1,
                  'items': [
                    {
                      'word': 'sustain',
                      'phonetic': "sә'stein",
                      'meaning_zh': 'vt. 承受, 支持, 继续',
                      'forms': 'sustained|sustaining|sustains',
                    },
                  ],
                  'next_offset': null,
                })),
                200,
              );
            }
            return http.Response.bytes(
              utf8.encode(jsonEncode({
                'source': 'ECDICT ky @ 39cfb967',
                'total': 2,
                'items': offset == 0
                    ? [
                        {
                          'word': 'adapt',
                          'phonetic': "ә'dæpt",
                          'meaning_zh': 'v. 适应',
                          'forms': 'adapted',
                        },
                      ]
                    : [
                        {
                          'word': 'commute',
                          'phonetic': "kә'mju:t",
                          'meaning_zh': 'v. 通勤',
                          'forms': 'commuted',
                        },
                      ],
                'next_offset': offset == 0 ? 1 : null,
              })),
              200,
            );
          }
          if (request.method == 'PUT' &&
              request.url.path == '/v1/vocab/targets/sustain') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            final created = {
              'term': 'sustain',
              'meaning_zh': body['meaning_zh'] ?? '',
              'phonetic': body['phonetic'] ?? '',
              'example_en': body['example_en'] ?? '',
              'selected': body['selected'] ?? true,
              'self_status': body['self_status'] ?? 'queued',
              'created_at': '2026-12-09T16:00:00+00:00',
              'updated_at': '2026-12-09T16:00:00+00:00',
              'used_sessions': 0,
              'source': 'kaoyan',
              'chat_gloss_zh': '',
            };
            targets.add(created);
            return http.Response.bytes(utf8.encode(jsonEncode(created)), 200);
          }
          if (request.method == 'GET' &&
              request.url.path == '/v1/vocab/targets/put%20off/examples') {
            return http.Response.bytes(
              utf8.encode(jsonEncode({'items': examples, 'next_offset': null})),
              200,
            );
          }
          if (request.method == 'GET' &&
              request.url.path == '/v1/vocab/targets/put%20off/practice') {
            return http.Response.bytes(
              utf8.encode(jsonEncode({
                'items': [
                  {
                    'session_id': '86a0147e-032e-45b0-980b-abe8dcb26f78',
                    'practiced_at': '2026-12-09T15:57:00+00:00',
                    'assistant_mentioned': false,
                    'asked_meaning': false,
                    'repeated': false,
                    'used_in_sentence': true,
                    'assistant_contextual_use': false,
                    'assistant_teaching': false,
                    'planned': false,
                  },
                  {
                    'session_id': '944ebf03-8787-47e0-a27c-ac1d972329d7',
                    'practiced_at': '2026-12-07T15:56:59+00:00',
                    'assistant_mentioned': true,
                    'asked_meaning': false,
                    'repeated': true,
                    'used_in_sentence': false,
                    'assistant_contextual_use': true,
                    'assistant_teaching': false,
                    'planned': true,
                  },
                ],
              })),
              200,
            );
          }
          if (request.method == 'GET' &&
              request.url.path == '/v1/vocab/targets/put%20off/borrowed') {
            return http.Response.bytes(
              utf8.encode(jsonEncode({
                'items': [
                  {
                    'id': 'borrow-1',
                    'term': 'put off',
                    'fragment': 'Putting it off',
                    'offered_at': '2026-12-07T15:56:50+00:00',
                    'session_id': '944ebf03-8787-47e0-a27c-ac1d972329d7',
                    'role': 'assistant',
                  },
                ],
                'next_offset': null,
              })),
              200,
            );
          }
          if (request.method == 'PATCH' &&
              request.url.path == '/v1/vocab/targets/put%20off/examples/ex-checkup') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            if (conflictOnce) {
              conflictOnce = false;
              examples[0]['revision'] = 2;
              return http.Response('{"detail":"Example changed on another device"}', 409);
            }
            expect(body['revision'], 2);
            examples[0]['sentence'] = body['sentence'];
            examples[0]['revision'] = 3;
            return http.Response.bytes(utf8.encode(jsonEncode(examples[0])), 200);
          }
          if (request.method == 'DELETE' &&
              request.url.path == '/v1/vocab/targets/put%20off/examples/ex-checkup') {
            if (examples[0]['revision'] == 3) {
              examples[0]['revision'] = 4;
              examples[0]['sentence'] = 'I kept putting off the checkup.';
            }
            final version = request.headers['If-Match'];
            if (version != null && version != '"4"') {
              expect(version, '"3"');
              return http.Response('{}', 409);
            }
            examples.removeWhere((e) => e['id'] == 'ex-checkup');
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
          home: Scaffold(body: VocabScreen(controller: controller)),
        ),
      );
      await pumpFrames(tester);

      // 1. Open Add Words -> Catalog tab -> paginate & search sustain -> add!
      await tester.tap(find.byKey(const ValueKey<String>('vocab_add_btn')));
      await pumpFrames(tester);
      expect(find.text('adapt'), findsOneWidget);
      await tester.tap(find.text('加载更多词条'));
      await pumpFrames(tester);
      expect(find.text('commute'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('catalog_search_field')),
        'sustain',
      );
      await tester.tap(find.text('搜索'));
      await pumpFrames(tester);
      expect(find.text('vt. 承受, 支持, 继续'), findsOneWidget);
      await tester.tap(find.text('加入词单'));
      await pumpFrames(tester);
      expect(controller.vocab.any((v) => v.word == 'sustain'), isTrue);

      Navigator.of(tester.element(find.text('添加目标词汇'))).pop();
      await pumpFrames(tester);

      // 2. Open "put off" detail sheet and verify attribution badges.
      await tester.tap(find.byKey(const ValueKey<String>('vocab_detail_put off')));
      await pumpFrames(tester);

      expect(find.text('I kept putting it off.'), findsOneWidget);
      expect(find.text('隔天自己用出'), findsOneWidget);
      expect(find.text('体检'), findsOneWidget);
      expect(find.text('先后未确定'), findsOneWidget);
      expect(find.text('本人跟说'), findsOneWidget);
      expect(find.text('搭子先用'), findsOneWidget);
      expect(find.text('借词来源（搭子提供）'), findsOneWidget);
      expect(find.text('Putting it off'), findsOneWidget);

      // 3. Edit example -> first attempt gets 409 conflict & reloads revision 2.
      await tester.tap(find.byKey(const ValueKey<String>('edit_example_ex-checkup')));
      await pumpFrames(tester);
      await tester.enterText(
        find.byKey(const ValueKey<String>('example_edit_field')),
        'I kept putting it off again.',
      );
      await tester.tap(find.text('保存'));
      await pumpFrames(tester);
      expect(find.textContaining('其他设备已修改此原句'), findsOneWidget);

      // Retry edit with refreshed revision 2 -> succeeds!
      await tester.tap(find.byKey(const ValueKey<String>('edit_example_ex-checkup')));
      await pumpFrames(tester);
      await tester.enterText(
        find.byKey(const ValueKey<String>('example_edit_field')),
        'I kept putting it off again.',
      );
      await tester.tap(find.text('保存'));
      await pumpFrames(tester);
      expect(find.text('I kept putting it off again.'), findsOneWidget);

      // Another device changes the sentence while the confirmation is open.
      await tester.tap(find.byKey(const ValueKey<String>('delete_example_ex-checkup')));
      await pumpFrames(tester);
      await tester.tap(find.text('删除'));
      await pumpFrames(tester);
      expect(examples.where((e) => e['id'] == 'ex-checkup'), hasLength(1));
      expect(find.text('I kept putting off the checkup.'), findsOneWidget);

      // Removing the refreshed revision requires a second confirmation.
      await tester.tap(find.byKey(const ValueKey<String>('delete_example_ex-checkup')));
      await pumpFrames(tester);
      await tester.tap(find.text('删除'));
      await pumpFrames(tester);
      expect(find.text('I kept putting off the checkup.'), findsNothing);
      expect(examples.where((e) => e['id'] == 'ex-checkup'), isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
