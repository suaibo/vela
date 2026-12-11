import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/services/audio_engine.dart';
import 'package:vela/services/gemini_live_service.dart';
import 'package:vela/services/gemini_rest_service.dart';
import 'package:vela/services/memory_backend.dart';
import 'package:vela/state/vela_controller.dart';

Map<String, dynamic> _example(List<dynamic> fixtures, String label) {
  return fixtures
      .cast<Map<String, dynamic>>()
      .firstWhere((item) => item['label'] == label);
}

http.Response _fixtureResponse(Map<String, dynamic> fixture) {
  final status = fixture['status'] as int;
  final headers = <String, String>{};
  if (fixture['ETag'] is String) headers['etag'] = fixture['ETag'] as String;
  if (fixture['Vela-Submission-SHA256'] is String) {
    headers['vela-submission-sha256'] =
        fixture['Vela-Submission-SHA256'] as String;
  }
  final body = fixture['response'];
  if (body == null) {
    return http.Response('', status, headers: headers);
  }
  headers['content-type'] = 'application/json; charset=utf-8';
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: headers,
  );
}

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

class _NoopLive extends GeminiLiveService {
  @override
  Future<void> connect({
    required AppSettings settings,
    required String systemInstruction,
    String? initialResumptionHandle,
    Future<Map<String, dynamic>> Function(String)? recall,
    dynamic Function(String)? workingContext,
    Future<String?> Function()? clarifyName,
    Future<Map<String, dynamic>> Function()? wordingHint,
  }) async {}
}

void main() {
  final fixtures =
      jsonDecode(File('docs/V1_API_EXAMPLES.json').readAsStringSync()) as List;

  group('MemoryBackend V1 HTTP contract against docs/V1_API_EXAMPLES.json', () {
    test('catalog search, practice history, examples CRUD & 204/409/422 handling', () async {
      final catalogFix = _example(fixtures, 'exam catalog');
      final practiceFix = _example(fixtures, 'practice by call');
      final examplesFix = _example(fixtures, 'who said each sentence');
      final editFix = _example(fixtures, 'edit my example');
      final staleFix = _example(fixtures, 'stale example revision');
      final invalidFix = _example(fixtures, 'invalid example');
      final removeFix = _example(fixtures, 'remove example');

      var patchCalls = 0;
      final backend = MemoryBackend(
        baseUrl: 'http://127.0.0.1:56441',
        token: 'owner-token',
        client: MockClient((request) async {
          expect(request.headers['Authorization'], 'Bearer owner-token');
          if (request.method == 'GET' && request.url.path == '/v1/vocab/catalog') {
            expect(request.url.queryParameters['q'], 'sustain');
            expect(request.url.queryParameters['limit'], '1');
            return _fixtureResponse(catalogFix);
          }
          if (request.method == 'GET' &&
              request.url.path == '/v1/vocab/targets/put%20off/practice') {
            return _fixtureResponse(practiceFix);
          }
          if (request.method == 'GET' &&
              request.url.path == '/v1/vocab/targets/put%20off/examples') {
            return _fixtureResponse(examplesFix);
          }
          if (request.method == 'PATCH' &&
              request.url.path ==
                  editFix['path']) {
            patchCalls++;
            if (patchCalls == 1) return _fixtureResponse(editFix);
            if (patchCalls == 2) return _fixtureResponse(staleFix);
            return _fixtureResponse(invalidFix);
          }
          if (request.method == 'DELETE' &&
              request.url.path ==
                  editFix['path']) {
            return _fixtureResponse(removeFix);
          }
          return http.Response('{"detail":"unexpected"}', 500);
        }),
      );
      addTearDown(backend.close);

      final catalog = await backend.searchCatalog('sustain', limit: 1);
      expect(catalog.source, 'ECDICT ky @ 39cfb967');
      expect(catalog.total, 1);
      expect(catalog.items.single.word, 'sustain');
      expect(catalog.nextOffset, isNull);

      final practice = await backend.vocabPractice('put off');
      expect(practice, hasLength(2));
      expect(practice.first.planned, isFalse);
      expect(practice.first.usedInSentence, isTrue);
      expect(practice.last.assistantContextualUse, isTrue);

      final examples = await backend.vocabExamples('put off');
      expect(examples.items, hasLength(3));
      final checkup = examples.items[0];
      final followup = examples.items[1];
      final assistant = examples.items[2];
      expect(checkup.kind, 'user_first');
      expect(checkup.topic, '体检');
      expect(followup.kind, 'user_followup');
      expect(assistant.assistantFirst, isTrue);
      expect(assistant.attributionLabelZh(), '搭子先用');
      expect(followup.attributionLabelZh(), '本人跟说');
      expect(
        checkup.attributionLabelZh(earliestAssistantSessionAt: assistant.spokenAt),
        '另一场自己先用',
      );
      expect(
        checkup
            .copyWithForTest(spokenAt: assistant.spokenAt.add(const Duration(days: 2)))
            .attributionLabelZh(earliestAssistantSessionAt: assistant.spokenAt),
        '隔天自己用出',
      );

      final edited = await backend.editVocabExample(
        'put off',
        checkup.id,
        sentence: 'I kept putting it off again.',
        revision: 1,
      );
      expect(edited.revision, 2);
      expect(edited.sentence, 'I kept putting it off again.');

      await expectLater(
        backend.editVocabExample(
          'put off',
          checkup.id,
          sentence: 'I kept putting it off again.',
          revision: 1,
        ),
        throwsA(isA<MemoryHttpException>().having((e) => e.status, 'status', 409)),
      );
      await expectLater(
        backend.editVocabExample(
          'put off',
          checkup.id,
          sentence: 'Hello.',
          revision: 2,
        ),
        throwsA(isA<MemoryHttpException>().having((e) => e.status, 'status', 422)),
      );

      // DELETE returns 204 No Content and must succeed cleanly.
      await backend.deleteVocabExample('put off', checkup.id, revision: edited.revision);
    });

    test('borrowed phrases (list, accept, dismiss 204, saved origins) & review queue', () async {
      final pendingFix = _example(fixtures, 'phrases offered after I asked');
      final dismissFix = _example(fixtures, 'dismiss a pending phrase');
      final acceptFix = _example(fixtures, 'save offered phrase');
      final savedFix = _example(fixtures, 'source of saved phrase');
      final reviewFix = _example(fixtures, 'review queue');
      final ratingFix = _example(fixtures, 'submit own rating');
      final sessionId = Uri.parse(pendingFix['path'] as String).queryParameters['session_id']!;
      final reviewId = Uri.parse(ratingFix['path'] as String).pathSegments.last;

      final backend = MemoryBackend(
        baseUrl: 'http://127.0.0.1:56441',
        token: 'owner-token',
        client: MockClient((request) async {
          if (request.method == 'GET' && request.url.path == '/v1/vocab/borrowed') {
            expect(
              request.url.queryParameters['session_id'],
              sessionId,
            );
            return _fixtureResponse(pendingFix);
          }
          if (request.method == 'DELETE' &&
              request.url.path ==
                  dismissFix['path']) {
            return _fixtureResponse(dismissFix);
          }
          if (request.method == 'PUT' &&
              request.url.path ==
                  acceptFix['path']) {
            return _fixtureResponse(acceptFix);
          }
          if (request.method == 'GET' &&
              request.url.path == '/v1/vocab/targets/catch%20my%20breath/borrowed') {
            return _fixtureResponse(savedFix);
          }
          if (request.method == 'GET' && request.url.path == '/v1/vocab/review') {
            return _fixtureResponse(reviewFix);
          }
          if (request.method == 'PUT' &&
              request.url.path ==
                  ratingFix['path']) {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body['rating'], 'recalled');
            expect(body['previous_review'], isNull);
            return _fixtureResponse(ratingFix);
          }
          return http.Response('{"detail":"unexpected"}', 500);
        }),
      );
      addTearDown(backend.close);

      final pending = await backend.listPendingBorrowed(
        sessionId: sessionId,
      );
      expect(pending, hasLength(2));
      expect(pending.first.fragment, 'Postpone');

      await backend.dismissBorrowed(pending.first.id);
      final acceptedTerm = await backend.acceptBorrowed(pending.last.id);
      expect(acceptedTerm, 'catch my breath');

      final savedOrigins = await backend.listSavedBorrowed('catch my breath');
      expect(savedOrigins.items.single.role, 'assistant');
      expect(savedOrigins.items.single.fragment, 'Catch my breath');

      final queue = await backend.reviewQueue();
      expect(queue, hasLength(2));
      expect(queue.first.reason, 'new');
      expect(queue.last.vocab.word, 'put off');
      expect(queue.last.reason, 'used_in_chat');

      final receipt = await backend.submitReview(
        'put off',
        reviewId,
        rating: 'recalled',
        previousReview: null,
      );
      expect(receipt.step, 1);
      expect(receipt.rating, 'recalled');
    });

    test('facts list, get with ETag, history, PATCH with If-Match, 412 conflict & DELETE 204', () async {
      final listFix = _example(fixtures, 'current personal memories');
      final getFix = _example(fixtures, 'read current version');
      final patchFix = _example(fixtures, 'owner correction');
      final historyFix = _example(fixtures, 'fact revisions');
      final conflictFix = _example(fixtures, 'stale edit from second device');
      final deleteFix = _example(fixtures, 'forget this fact');
      final deletedFix = _example(fixtures, 'deleted fact');

      var patchCalls = 0;
      var getCalls = 0;
      final backend = MemoryBackend(
        baseUrl: 'http://127.0.0.1:56441',
        token: 'owner-token',
        client: MockClient((request) async {
          if (request.method == 'GET' && request.url.path == '/v1/facts') {
            return _fixtureResponse(listFix);
          }
          if (request.method == 'GET' &&
              request.url.path == getFix['path']) {
            getCalls++;
            return getCalls == 1
                ? _fixtureResponse(getFix)
                : _fixtureResponse(deletedFix);
          }
          if (request.method == 'GET' &&
              request.url.path ==
                  historyFix['path']) {
            return _fixtureResponse(historyFix);
          }
          if (request.method == 'PATCH' &&
              request.url.path == getFix['path']) {
            expect(
              request.headers['If-Match'],
              getFix['ETag'],
            );
            patchCalls++;
            return patchCalls == 1
                ? _fixtureResponse(patchFix)
                : _fixtureResponse(conflictFix);
          }
          if (request.method == 'DELETE' &&
              request.url.path == getFix['path']) {
            expect(
              request.headers['If-Match'],
              patchFix['ETag'],
            );
            return _fixtureResponse(deleteFix);
          }
          return http.Response('{"detail":"unexpected"}', 500);
        }),
      );
      addTearDown(backend.close);

      final page = await backend.listFacts();
      expect(page.items, hasLength(2));
      final city = page.items.singleWhere((item) => item.displayLabelZh == 'Mae 的居住城市');
      expect(page.items.map((item) => item.displayLabelZh), contains('口语搭档'));

      final current = await backend.getFact(city.version);
      expect(current.etag, getFix['ETag']);

      final updated = await backend.patchFact(
        current.version,
        value: 'Oslo',
        ifMatch: current.etag!,
      );
      expect(updated.value, 'Oslo');
      expect(updated.isOwnerEdited, isTrue);
      expect(updated.etag, patchFix['ETag']);

      final history = await backend.factHistory(current.version);
      expect(history.items, hasLength(2));
      expect(history.items.first.revises, current.version);

      await expectLater(
        backend.patchFact(current.version, value: 'Bern', ifMatch: current.etag!),
        throwsA(isA<MemoryHttpException>().having((e) => e.status, 'status', 412)),
      );

      await backend.deleteFact(current.version, ifMatch: updated.etag!);

      await expectLater(
        backend.getFact(current.version),
        throwsA(isA<MemoryHttpException>().having((e) => e.status, 'status', 404)),
      );
    });

    test('controller refreshes shared vocab after call even when call plan was empty', () async {
      var targetReads = 0;
      final backend = MemoryBackend(
        baseUrl: 'http://127.0.0.1:56441',
        token: 'owner-token',
        client: MockClient((request) async {
          if (request.method == 'GET' && request.url.path == '/v1/vocab/plan') {
            return http.Response('{"items":[]}', 200);
          }
          if (request.method == 'GET' && request.url.path == '/v1/vocab/targets') {
            targetReads++;
            final used = targetReads >= 2 ? 1 : 0;
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'term': 'put off',
                    'meaning_zh': '推迟',
                    'phonetic': '',
                    'example_en': '',
                    'selected': false,
                    'self_status': 'queued',
                    'used_sessions': used,
                    'created_at': '2026-12-09T15:56:58+00:00',
                  },
                ],
                'next': null,
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (request.method == 'PUT' && request.url.path.startsWith('/v1/sessions/')) {
            return http.Response('{"saved":0,"limited_turns":0}', 200);
          }
          return http.Response('{"items":[],"status":"unknown","next":null}', 200);
        }),
      );
      final c = VelaController(
        storage: InMemoryVelaStorage(),
        liveService: _NoopLive(),
        audioEngine: VelaAudioEngine(player: _SilentPlayer()),
        memoryBackend: backend,
        restService: GeminiRestService(
          client: MockClient((_) async => http.Response('{"candidates":[{"content":{"parts":[{"text":"[]"}]}}]}', 200)),
        ),
      );
      addTearDown(c.dispose);
      await c.initialize();
      await c.updateSettings(c.settings.copyWith(apiKey: 'synthetic', preferDemoMode: false));
      expect(c.vocab.single.spokenCount, 0);

      await c.startSession(voiceEnabled: false, playGreeting: false);
      await c.sendUserMessage('I finally booked my checkup. I kept putting it off.');
      await c.endSession();

      expect(targetReads, greaterThanOrEqualTo(2));
      expect(c.vocab.single.spokenCount, 1);
    });
  });
}

extension on VocabExample {
  VocabExample copyWithForTest({DateTime? spokenAt}) => VocabExample(
    id: id,
    term: term,
    sessionId: sessionId,
    spokenAt: spokenAt ?? this.spokenAt,
    role: role,
    kind: kind,
    sentence: sentence,
    topic: topic,
    revision: revision,
    assistantFirst: assistantFirst,
  );
}
