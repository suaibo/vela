import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:uuid/uuid.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/services/memory_backend.dart';

void main() {
  final turn = TranscriptTurn(
    id: '1',
    isUser: true,
    text: 'Mae lives in Lima.',
    timestamp: DateTime.utc(2026, 12),
  );
  const realUrl = String.fromEnvironment('VELA_TEST_MEMORY_URL');
  const realToken = String.fromEnvironment('VELA_TEST_MEMORY_TOKEN');
  test('reads a matching receipt after losing real PUT replies', () async {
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
        final result = await http.Response.fromStream(await transport.send(forwarded));
        if (request.method == 'PUT') {
          expect(result.statusCode, 200);
          throw http.ClientException('test dropped a response after commit');
        }
        expect(request.bodyBytes, isEmpty);
        return result;
      }),
    );
    addTearDown(backend.close);
    final observation = TranscriptTurn(
      id: 'ack', isUser: true, text: 'Juno lives in Cork. 今天有一点累。',
      timestamp: DateTime.utc(2026, 1, 2),
    );
    final receipt = await backend.finishWithReceipt(const Uuid().v4(), [observation], []);
    expect(receipt, (saved: 1, limitedTurns: 0));
    expect(methods, ['PUT', 'GET']);
  }, skip: realUrl.isEmpty || realToken.isEmpty);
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
