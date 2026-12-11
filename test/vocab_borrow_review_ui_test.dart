import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/screens/vocab_screen.dart';
import 'package:vela/services/audio_engine.dart';
import 'package:vela/services/memory_backend.dart';
import 'package:vela/state/vela_controller.dart';
import 'package:vela/theme/vela_theme.dart';
import 'package:vela/widgets/session_reflection_sheet.dart';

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
    'SessionReflectionSheet lets user accept or dismiss borrowed phrases',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final targets = <Map<String, dynamic>>[];
      final acceptedIds = <String>[];
      final dismissedIds = <String>[];

      http.Response jsonResp(Object body, [int status = 200]) =>
          http.Response.bytes(
            utf8.encode(jsonEncode(body)),
            status,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );

      final client = MockClient((req) async {
        final path = req.url.path;
        if (req.method == 'GET' && path == '/v1/vocab/targets') {
          return jsonResp({'items': targets, 'next_offset': null});
        }
        if (req.method == 'PUT' && path == '/v1/vocab/borrowed/offer-1/accept') {
          acceptedIds.add('offer-1');
          targets.add({
            'term': 'sign up for',
            'meaning_zh': '报名',
            'phonetic': '',
            'example_en': '',
            'selected': true,
            'self_status': 'queued',
            'created_at': '2026-12-10T10:00:00+00:00',
            'updated_at': '2026-12-10T10:00:00+00:00',
            'source': 'borrowed',
          });
          return jsonResp({'term': 'sign up for', 'saved': true});
        }
        if (req.method == 'DELETE' && path == '/v1/vocab/borrowed/offer-2') {
          dismissedIds.add('offer-2');
          return http.Response('', 204);
        }
        return jsonResp({'detail': 'not found'}, 404);
      });

      final controller = VelaController(
        storage: InMemoryVelaStorage(),
        audioEngine: VelaAudioEngine(player: _SilentPlayer()),
        memoryBackend: MemoryBackend(
          baseUrl: 'http://127.0.0.1:8787',
          token: 'test-token',
          client: client,
        ),
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.updateSettings(
        controller.settings.copyWith(apiKey: 'synthetic', preferDemoMode: false),
      );

      final bundle = SessionReflectionBundle(
        episode: ConversationEpisode(
          id: 'ep-borrow',
          startedAt: DateTime.utc(2026, 12, 10, 9),
          durationSeconds: 180,
          turnCount: 6,
          title: 'Campus Sign-up',
          summary: 'Talked about signing up for a checkup.',
          moodTag: 'steady',
          memoriesExtractedCount: 1,
          polishCardsCount: 0,
        ),
        extractedMemories: const [],
        generatedPolishCards: const [],
        vocabHits: const [],
        floorNewlyMet: false,
        borrowedPhrases: [
          BorrowedPhrase(
            id: 'offer-1',
            sessionId: 'sess-1',
            offeredAt: DateTime.utc(2026, 12, 10, 9, 2),
            fragment: 'sign up for the checkup',
            term: 'sign up for',
            saved: false,
          ),
          BorrowedPhrase(
            id: 'offer-2',
            sessionId: 'sess-1',
            offeredAt: DateTime.utc(2026, 12, 10, 9, 3),
            fragment: 'wrap up early',
            term: 'wrap up',
            saved: false,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: VelaTheme.dark(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showSessionReflectionSheet(
                    context,
                    controller: controller,
                    bundle: bundle,
                  ),
                  child: const Text('Open Reflection'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Reflection'));
      await pumpFrames(tester);

      expect(find.text('BORROWED PHRASES · 搭子提供'), findsOneWidget);
      expect(find.text('sign up for the checkup'), findsOneWidget);
      expect(find.text('wrap up early'), findsOneWidget);

      // Dismiss the second offer (204 No Content).
      await tester.tap(find.text('忽略').last);
      await pumpFrames(tester);
      expect(dismissedIds, ['offer-2']);
      expect(find.text('wrap up early'), findsNothing);

      // Accept the first offer (200) and refresh shared vocab.
      await tester.tap(find.text('收入词单').first);
      await pumpFrames(tester);
      expect(acceptedIds, ['offer-1']);
      expect(find.text('已收入词单：sign up for'), findsOneWidget);
      expect(controller.vocab.map((v) => v.word), contains('sign up for'));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'VocabScreen loads pending borrowed offers and VocabReviewSheet preserves review_id on retry and reloads on 409',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1100, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final targets = <Map<String, dynamic>>[
        {
          'term': 'sustain',
          'meaning_zh': '维持，承受',
          'phonetic': '/səˈsteɪn/',
          'example_en': '',
          'selected': true,
          'self_status': 'queued',
          'created_at': '2026-12-08T10:00:00+00:00',
          'updated_at': '2026-12-09T10:00:00+00:00',
          'source': 'kaoyan',
        },
        {
          'term': 'put off',
          'meaning_zh': '推迟',
          'phonetic': '',
          'example_en': '',
          'selected': true,
          'self_status': 'queued',
          'created_at': '2026-12-07T10:00:00+00:00',
          'updated_at': '2026-12-09T10:00:00+00:00',
          'source': 'custom',
        },
      ];

      final pendingOffers = <Map<String, dynamic>>[
        {
          'id': 'offer-pending-1',
          'session_id': 'sess-9',
          'offered_at': '2026-12-10T08:00:00+00:00',
          'fragment': 'follow up on it',
          'term': 'follow up',
          'saved': false,
          'role': 'assistant',
        },
      ];

      var reviewLoads = 0;
      var sustainAttempts = 0;
      final recordedSustainReviewIds = <String>[];
      final recordedSustainPrevious = <String?>[];

      http.Response jsonResp(Object body, [int status = 200]) =>
          http.Response.bytes(
            utf8.encode(jsonEncode(body)),
            status,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );

      final client = MockClient((req) async {
        final path = req.url.path;
        if (req.method == 'GET' && path == '/v1/vocab/targets') {
          return jsonResp({'items': targets, 'next_offset': null});
        }
        if (req.method == 'GET' && path == '/v1/vocab/borrowed') {
          return jsonResp({'items': pendingOffers});
        }
        if (req.method == 'PUT' &&
            path == '/v1/vocab/borrowed/offer-pending-1/accept') {
          pendingOffers.clear();
          targets.add({
            'term': 'follow up',
            'meaning_zh': '跟进',
            'phonetic': '',
            'example_en': '',
            'selected': true,
            'self_status': 'queued',
            'created_at': '2026-12-10T10:00:00+00:00',
            'updated_at': '2026-12-10T10:00:00+00:00',
            'source': 'borrowed',
          });
          return jsonResp({'term': 'follow up', 'saved': true});
        }
        if (req.method == 'GET' && path == '/v1/vocab/review') {
          reviewLoads++;
          if (reviewLoads == 1) {
            return jsonResp({
              'items': [
                {
                  ...targets[0],
                  'reason': 'due',
                  'last_review_id': 'prev-rev-1',
                  'due_at': '2026-12-10T08:00:00+00:00',
                },
                {
                  ...targets[1],
                  'reason': 'repeated',
                  'last_review_id': 'prev-rev-2',
                  'due_at': '2026-12-10T09:00:00+00:00',
                },
              ],
            });
          }
          // After 409 conflict reload, queue is now empty.
          return jsonResp({'items': []});
        }
        if (req.method == 'GET' &&
            path == '/v1/vocab/targets/sustain/examples') {
          return jsonResp({
            'items': [
              {
                'id': 'ex-1',
                'term': 'sustain',
                'session_id': 'sess-1',
                'spoken_at': '2026-12-09T10:00:00+00:00',
                'role': 'user',
                'kind': 'user_first',
                'sentence': 'I want to sustain this reading habit.',
                'topic': null,
                'revision': 1,
                'assistant_first': null,
              },
            ],
            'next_offset': null,
          });
        }
        if (req.method == 'PUT' &&
            path.startsWith('/v1/vocab/targets/sustain/reviews/')) {
          final reviewId = path.split('/').last;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          recordedSustainReviewIds.add(reviewId);
          recordedSustainPrevious.add(body['previous_review'] as String?);
          sustainAttempts++;
          if (sustainAttempts == 1) {
            return jsonResp({'detail': 'temporary error'}, 503);
          }
          return jsonResp({
            'term': 'sustain',
            'review_id': reviewId,
            'previous_review': body['previous_review'],
            'rating': body['rating'],
            'step': 0,
            'reviewed_at': '2026-12-10T10:05:00+00:00',
            'due_at': '2026-12-10T18:05:00+00:00',
          });
        }
        if (req.method == 'PUT' &&
            path.startsWith('/v1/vocab/targets/put%20off/reviews/')) {
          return jsonResp({'detail': 'conflict'}, 409);
        }
        return jsonResp({'detail': 'not found'}, 404);
      });

      final controller = VelaController(
        storage: InMemoryVelaStorage(),
        audioEngine: VelaAudioEngine(player: _SilentPlayer()),
        memoryBackend: MemoryBackend(
          baseUrl: 'http://127.0.0.1:8787',
          token: 'test-token',
          client: client,
        ),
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

      // Pending borrowed sub-tab loaded automatically.
      expect(find.text('待收表达'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('vocab_subtab_borrowed')));
      await pumpFrames(tester);
      expect(find.text('follow up on it'), findsOneWidget);

      // Accept borrowed offer from VocabScreen.
      await tester.tap(find.text('收入'));
      await pumpFrames(tester);
      expect(find.text('follow up on it'), findsNothing);
      await tester.tap(find.byKey(const ValueKey<String>('vocab_subtab_lexicon')));
      await pumpFrames(tester);
      expect(find.text('follow up'), findsOneWidget);

      // Open spaced-repetition review sheet.
      await tester.tap(find.byKey(const ValueKey<String>('vocab_review_btn')));
      await pumpFrames(tester);

      expect(find.text('词汇复习'), findsOneWidget);
      expect(find.text('到期复习'), findsOneWidget);
      expect(find.text('sustain'), findsWidgets);

      // Reveal meaning and original sentence.
      await tester.tap(find.text('查看释义与原句'));
      await pumpFrames(tester);
      expect(find.text('维持，承受'), findsWidgets);
      expect(
        find.text('“I want to sustain this reading habit.”'),
        findsOneWidget,
      );

      // First submit gets 503 -> shows retry button.
      await tester.tap(find.text('还想不起来'));
      await pumpFrames(tester);
      expect(find.text('重试提交'), findsOneWidget);

      // Retry must reuse the exact same review_id UUID and previous_review.
      await tester.tap(find.text('重试提交'));
      await pumpFrames(tester);
      expect(recordedSustainReviewIds.length, 2);
      expect(recordedSustainReviewIds[0], recordedSustainReviewIds[1]);
      expect(recordedSustainPrevious, ['prev-rev-1', 'prev-rev-1']);

      // Now on card 2 ('put off'). Submitting gets 409 -> reloads queue.
      expect(find.text('曾跟说过'), findsOneWidget);
      await tester.tap(find.text('想起来了'));
      await pumpFrames(tester);

      expect(reviewLoads, 2);
      expect(find.text('该词已在其他设备完成复习，已刷新队列。'), findsOneWidget);
      expect(find.text('本轮复习已完成'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('review_complete_ae_badge')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
