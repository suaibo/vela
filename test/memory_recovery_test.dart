import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/services/memory_backend.dart';

void main() {
  ConversationEpisode pendingEpisode(String session) => ConversationEpisode(
    id: 'ep_$session', title: 'Call', summary: '', moodTag: '',
    startedAt: DateTime.utc(2026, 12), durationSeconds: 30, turnCount: 2,
    memoriesExtractedCount: 0, polishCardsCount: 0, pendingMemoryDigest: 'a' * 64,
  );

  test('batch reconciliation verifies identity, digest and counts across two pages', () async {
    final sessions = List.generate(65, (_) => const Uuid().v4());
    final episodes = sessions.map(pendingEpisode).toList();
    final requests = <List<dynamic>>[];
    final backend = MemoryBackend(baseUrl: 'http://localhost', token: 'test',
      client: MockClient((req) async {
        final body = jsonDecode(req.body) as Map;
        expect(body.keys, ['sessions']);
        final ids = body['sessions'] as List;
        requests.add(ids);
        Map<String, dynamic> receipt(String session, int saved, int limited) => {
          'session': session, 'digest': episodes.first.pendingMemoryDigest,
          'saved': saved, 'limited_turns': limited,
        };
        return http.Response(jsonEncode({'items': ids.length == 1
          ? [receipt(ids.single, 0, 0)]
          : [
              receipt(ids[0], 3, 1),
              {...receipt(ids[1], 2, 0), 'digest': 'b' * 64},
              receipt(ids[2], -1, 0),
              receipt(ids[3], 1, 3),
              receipt(ids[4], 1, 0)..remove('limited_turns'),
              receipt(sessions.last, 42, 0),
            ]}), 200);
      }));
    addTearDown(backend.close);
    final matched = await backend.pendingReceipts(episodes).toList();
    expect(requests.map((r) => r.length), [64, 1]);
    expect(requests.expand((ids) => ids), sessions);
    expect(matched, [
      (episode: episodes.first, saved: 3, limitedTurns: 1),
      (episode: episodes.last, saved: 0, limitedTurns: 0),
    ]);
  });

  test('late receipts preserve newer fields, changed submissions and deleted episodes', () async {
    SharedPreferences.setMockInitialValues({});
    final stores = [
      InMemoryVelaStorage(),
      SharedPreferencesVelaStorage(preferences: await SharedPreferences.getInstance()),
    ];
    final expected = pendingEpisode(const Uuid().v4());
    for (final store in stores) {
      await store.initialize();
      await store.upsertEpisode(expected.copyWith(polishCardsCount: 3));
      await store.confirmEpisodeMemory(expected, 0, 1);
      expect((await store.loadEpisodes()).single, expected.copyWith(
        polishCardsCount: 3, limitedMemoryTurns: 1, pendingMemoryDigest: '',
      ));
      final replaced = expected.copyWith(pendingMemoryDigest: 'b' * 64);
      await store.upsertEpisode(replaced);
      await store.confirmEpisodeMemory(expected, 1, 0);
      expect((await store.loadEpisodes()).single, replaced);
      await store.deleteEpisode(expected.id);
      await store.confirmEpisodeMemory(expected, 1, 0);
      expect(await store.loadEpisodes(), isEmpty);
    }
  });

  final turn = TranscriptTurn(
    id: '1',
    isUser: true,
    text: 'Mae lives in Lima.',
    timestamp: DateTime.utc(2026, 12),
  );
  const realUrl = String.fromEnvironment('VELA_TEST_MEMORY_URL');
  const realToken = String.fromEnvironment('VELA_TEST_MEMORY_TOKEN');
  for (final damage in ['lost', 'truncated']) {
    test(
      'reads a matching receipt after a $damage real PUT reply',
      () async {
        final transport = http.Client();
        addTearDown(transport.close);
        final methods = <String>[];
        final backend = MemoryBackend(
          baseUrl: realUrl,
          token: realToken,
          client: MockClient((request) async {
            methods.add(request.method);
            final forwarded = http.Request(request.method, request.url)
              ..headers.addAll(request.headers)
              ..bodyBytes = request.bodyBytes;
            final result = await http.Response.fromStream(
              await transport.send(forwarded),
            );
            if (request.method == 'PUT') {
              expect(result.statusCode, 200);
              if (damage == 'truncated') return http.Response('{"saved":', 200);
              throw http.ClientException(
                'test dropped a response after commit',
              );
            }
            expect(request.bodyBytes, isEmpty);
            return result;
          }),
        );
        addTearDown(backend.close);
        final observation = TranscriptTurn(
          id: 'ack',
          isUser: true,
          text: damage == 'lost'
              ? 'Juno lives in Cork. 今天有一点累。'
              : 'Kira lives in Graz.',
          timestamp: DateTime.utc(2026, 1, 2),
        );
        final receipt = await backend.finishWithReceipt(const Uuid().v4(), [
          observation,
        ], []);
        expect(receipt, (saved: 1, limitedTurns: 0));
        expect(methods, ['PUT', 'GET']);
      },
      skip: realUrl.isEmpty || realToken.isEmpty,
    );
  }
  for (final broken in [
    '{"saved":',
    '<html>private-fixture</html>',
    '[]',
    '{}',
    '{"saved":-1}',
    '{"saved":"2"}',
    '{"saved":2,"limited_turns":-1}',
    '{"saved":2,"limited_turns":3}',
  ]) {
    test(
      'reconciles an unreadable or impossible acknowledgement $broken',
      () async {
        String? digest;
        final methods = <String>[];
        final backend = MemoryBackend(
          baseUrl: 'http://localhost',
          token: 'test',
          client: MockClient((request) async {
            methods.add(request.method);
            if (request.method == 'PUT') {
              digest = sha256.convert(request.bodyBytes).toString();
              return http.Response(broken, 200);
            }
            expect(request.bodyBytes, isEmpty);
            return http.Response(
              '{"saved":2,"limited_turns":1}',
              200,
              headers: {'Vela-Submission-SHA256': digest!},
            );
          }),
        );
        addTearDown(backend.close);
        expect(await backend.finishWithReceipt('same-id', [turn], []), (
          saved: 2,
          limitedTurns: 1,
        ));
        expect(methods, ['PUT', 'GET']);
      },
    );
  }
  for (final recovered in [true, false]) {
    test(
      'bounded recovery with corrupt PUT and receipt replies (recovered=$recovered)',
      () async {
        final methods = <String>[];
        final digests = <String>[];
        final backend = MemoryBackend(
          baseUrl: 'http://localhost',
          token: 'test',
          client: MockClient((request) async {
            methods.add(request.method);
            if (request.method == 'PUT') {
              digests.add(sha256.convert(request.bodyBytes).toString());
              if (digests.length == 2 && recovered) {
                return http.Response('{"saved":0}', 200);
              }
            }
            return http.Response(
              'private-fixture',
              200,
              headers: {'Vela-Submission-SHA256': digests.first},
            );
          }),
        );
        addTearDown(backend.close);
        final result = backend.finish('same-id', [turn], []);
        if (recovered) {
          expect(await result, 0);
        } else {
          await expectLater(
            result,
            throwsA(
              predicate((e) => !e.toString().contains('private-fixture')),
            ),
          );
        }
        expect(
          methods,
          recovered ? ['PUT', 'GET', 'PUT'] : ['PUT', 'GET', 'PUT', 'GET'],
        );
        expect(digests, [digests.first, digests.first]);
      },
    );
  }
  test('a committed partial extraction returns coverage without resubmission', () async {
    var attempts = 0;
    final backend = MemoryBackend(
      baseUrl: 'http://localhost',
      token: 'test',
      client: MockClient((_) async {
        attempts++;
        return http.Response('{"saved":2,"limited_turns":1,"limited_turn_indices":[0]}', 200);
      }),
    );
    addTearDown(backend.close);
    final receipt = await backend.finishWithReceipt('same-id', [turn], []);
    expect(receipt, (saved: 2, limitedTurns: 1));
    expect(attempts, 1);
  });
  for (final failure in ['timeout', 'connection', '502', '503', '504']) {
    test('replays the same session PUT after $failure', () async {
      final requests = <http.Request>[];
      final backend = MemoryBackend(
        baseUrl: 'http://localhost',
        token: 'test',
        client: MockClient((request) async {
          requests.add(request);
          if (requests.length == 1) {
            if (failure == 'timeout') throw TimeoutException('lost reply');
            if (failure == 'connection') throw http.ClientException('offline');
            return http.Response('', int.parse(failure));
          }
          return http.Response('{"saved":1}', 200);
        }),
      );
      addTearDown(backend.close);
      expect(await backend.finish('same-id', [turn], ['at ease']), 1);
      expect(requests.map((r) => r.method), ['PUT', 'GET', 'PUT']);
      expect(requests[1].bodyBytes, isEmpty);
      expect(requests.first.url, requests.last.url);
      expect(requests.first.bodyBytes, requests.last.bodyBytes);
    });
  }
  for (final status in [401, 409, 422, 503]) {
    test('bounds attempts on persistent HTTP $status', () async {
      var attempts = 0;
      final backend = MemoryBackend(
        baseUrl: 'http://localhost',
        token: 'test',
        client: MockClient((_) async {
          attempts++;
          return http.Response('', status);
        }),
      );
      addTearDown(backend.close);
      await expectLater(
        backend.finish('same-id', [turn], []),
        throwsA(anything),
      );
      expect(attempts, status == 503 ? 4 : 1);
    });
  }
  for (final match in [false, true]) {
    test('checks the body digest on the last receipt probe (match=$match)', () async {
      String? original;
      final methods = <String>[];
      final backend = MemoryBackend(
        baseUrl: 'http://localhost',
        token: 'test',
        client: MockClient((req) async {
          methods.add(req.method);
          if (req.method == 'PUT') {
            final digest = sha256.convert(req.bodyBytes).toString();
            expect(digest, original ?? digest);
            original = digest;
            throw http.ClientException('lost reply');
          }
          expect(req.bodyBytes, isEmpty);
          if (methods.length == 2) return http.Response('', 404);
          return http.Response('{"saved":2,"limited_turns":1}', 200, headers: {
            'Vela-Submission-SHA256': match ? original! : sha256.convert([]).toString(),
          });
        }),
      );
      addTearDown(backend.close);
      final result = backend.finishWithReceipt('same-id', [turn], []);
      if (match) {
        expect(await result, (saved: 2, limitedTurns: 1));
      } else {
        await expectLater(result, throwsA(isA<http.ClientException>()));
      }
      expect(methods, ['PUT', 'GET', 'PUT', 'GET']);
    });
  }
}
