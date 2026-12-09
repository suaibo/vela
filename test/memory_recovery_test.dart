import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/services/memory_backend.dart';

void main() {
  final turn = TranscriptTurn(
    id: '1',
    isUser: true,
    text: 'Mae lives in Lima.',
    timestamp: DateTime.utc(2026, 12),
  );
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
      expect(requests, hasLength(2));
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
      expect(attempts, status == 503 ? 2 : 1);
    });
  }
}
