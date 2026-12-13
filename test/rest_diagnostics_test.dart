import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/services/gemini_live_service.dart';
import 'package:vela/services/gemini_rest_service.dart';

const keyMarker = 'fixture-key-private';
const speechMarker = 'fixture-sentence-private';
const settings = AppSettings(
  apiKey: keyMarker,
  customHost: 'proxy.invalid:8443',
);

void expectPrivate(String diagnostic) {
  expect(diagnostic, isNot(contains(keyMarker)));
  expect(diagnostic, isNot(contains(speechMarker)));
}

Future<String> chat(
  GeminiRestService service, [
  AppSettings config = settings,
]) => service.sendTextChat(
  settings: config,
  systemInstruction: 'test',
  history: [],
  userMessage: speechMarker,
);

void main() {
  test('standalone expressions get one-turn help only on the learner’s request', () {
    final failures = <String>[];
    for (final (turn, expected) in [
      ('往后拖，用英语怎么说？', true),
      ('往後拖，用英語怎麼說？', true),
      ('往 後 拖，用 英 語 怎 麼 說？', true),
      ('“往后拖”英文怎么说？', true),
      ('开，用英文怎么接？', true),
      ("What's the English for 接？", true),
      ('我又把体检往后拖了。', false),
      ('我妹妹问我往后拖用英语怎么说。', false),
      ('我已经知道往后拖用英语怎么说了。', false),
      ('“票用英语怎么说？”是她问的。', false),
      ('我念一下教材：“票，用英语怎么说？', false),
      ('你刚才说的 put off 是什么意思？', false),
      ('往后拖，用英语怎么说？算了，我想起来了。', false),
      ('往后拖，用英语怎么说？算了。开，用英语怎么说？', true),
      ('用英语怎么说？', false),
    ]) {
      final policy = GeminiRestService.policyForTextTurn('Vela', turn);
      if (policy.contains('missing fragment ONLY') != expected) failures.add(turn);
    }
    expect(failures, isEmpty);
  });
  test('use the final wording request after speaker revisions', () async {
    final cases = jsonDecode(await File('backend/eval/wording-revisions.json').readAsString()) as List;
    final failures = <String>[];
    for (final row in cases) {
      final policy = GeminiRestService.policyForTextTurn('Vela', row[1] as String);
      if (policy.contains('missing fragment ONLY') != (row[2] != null)) failures.add(row[0] as String);
    }
    expect(failures, isEmpty, reason: '${cases.length - failures.length}/${cases.length} correct');
  });
  test('only an explicit personal word search gets a one-turn completion prompt', () async {
    final policies = <String>[];
    final service = GeminiRestService(client: MockClient((request) async {
      final body = jsonDecode(request.body);
      policies.add(body['system_instruction']['parts'][0]['text'] as String);
      return http.Response(jsonEncode({'candidates': [{'content': {'parts': [{'text':'OK'}]}}]}), 200);
    }));
    for (final turn in ['I kept… 拖着没去，怎么说？', 'I kept 拖着，怎么说？', 'It was the waiting room.',
      '我弟问我 I kept… 拖着怎么说？', 'I kept…', '“I kept… 怎么说？”是她问的。']) {
      await service.sendTextChat(settings: settings, systemInstruction: 'Vela', history: [], userMessage: turn);
    }
    expect(policies.map((p) => p.contains('missing fragment ONLY')), [true, true, false, false, false, false]);
  });

  final failures = <String, (int?, String, MockClientHandler)>{
    'quota with JSON echo': (
      429,
      '429',
      (_) async => http.Response(
        jsonEncode({
          'error': {'message': '$keyMarker $speechMarker'},
        }),
        429,
      ),
    ),
    'prepayment depleted 402': (
      402,
      '预付额度',
      (_) async => http.Response(
        jsonEncode({
          'error': {
            'code': 402,
            'message': 'Your prepayment credits are depleted. $keyMarker $speechMarker',
            'status': 'RESOURCE_EXHAUSTED',
          },
        }),
        402,
      ),
    ),
    'proxy with HTML echo': (
      502,
      '502',
      (_) async => http.Response('<p>$speechMarker $keyMarker</p>', 502),
    ),
    'transport with keyed URL': (
      null,
      '网络',
      (request) async => throw http.ClientException(speechMarker, request.url),
    ),
    'timeout with private detail': (
      null,
      '超时',
      (_) async => throw TimeoutException('$keyMarker $speechMarker'),
    ),
    'invalid JSON from successful HTTP': (
      200,
      '格式',
      (_) async => http.Response('<p>$speechMarker $keyMarker</p>', 200),
    ),
  };
  for (final fixture in failures.entries) {
    final (status, hint, handler) = fixture.value;
    test('probe and chat diagnostics for ${fixture.key}', () async {
      final service = GeminiRestService(client: MockClient(handler));
      final probe = await service.testConnection(settings);
      expect(probe.ok, isFalse);
      expect(probe.statusCode, status);
      expect(probe.message, contains(hint));
      expectPrivate('${probe.message} ${probe.endpoint}');
      await expectLater(
        chat(service),
        throwsA(
          isA<GeminiRestException>()
              .having((e) => e.statusCode, 'status', status)
              .having((e) => e.message, 'actionable message', contains(hint))
              .having(
                (e) => e.message,
                'privacy',
                predicate<String>(
                  (s) => !s.contains(keyMarker) && !s.contains(speechMarker),
                ),
              ),
        ),
      );
    });
  }

  test('invalid configuration never echoes pasted credentials', () async {
    final config = settings.copyWith(
      customHost: 'user:$keyMarker@proxy.invalid',
      restModel: 'gemini?key=$keyMarker',
    );
    var requests = 0;
    final service = GeminiRestService(
      client: MockClient((_) async {
        requests++;
        return http.Response('', 403);
      }),
    );
    final result = await service.testConnection(config);
    expect(result.ok, isFalse);
    expectPrivate('${result.message} ${result.endpoint}');
    await expectLater(
      chat(service, config),
      throwsA(
        isA<GeminiRestException>().having(
          (e) => e.message,
          'safe message',
          isNot(contains(keyMarker)),
        ),
      ),
    );
    expect(requests, 0);
  });

  for (final body in [
    '{"candidates":[]}',
    '{"promptFeedback":{}}',
    '{"candidates":[{"content":{"parts":[{"text":"  "}]}}]}',
    '{"candidates":[{"content":{"parts":[{"text":42}]}}]}',
    '{"candidates":[{"content":{"parts":[{"thought":true,"text":"private"}]}}]}',
    '{"candidates":[{"finishReason":"SAFETY","content":{"parts":[{"text":"private"}]}}]}',
  ]) {
    test('probe requires visible generated text $body', () async {
      final service = GeminiRestService(
        client: MockClient((_) async => http.Response(body, 200)),
      );
      final result = await service.testConnection(settings);
      expect(result.statusCode, 200);
      expect(result.ok, isFalse);
      expect(result.message, contains('未生成有效文字'));
      expect(result.message, isNot(contains('private')));
    });
  }

  test('valid proxy retains port, key and successful text reply', () async {
    final service = GeminiRestService(
      client: MockClient((request) async {
        expect(request.url.port, 8443);
        expect(request.url.hasQuery, isFalse);
        expect(request.headers['x-goog-api-key'], keyMarker);
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'Thanks for clarifying.'},
                  ],
                },
              },
            ],
          }),
          200,
        );
      }),
    );
    final result = await service.testConnection(settings);
    expect(result.ok, isTrue);
    expect(result.message, '文字生成正常');
    expect(result.endpoint, contains('proxy.invalid:8443'));
    expectPrivate('${result.endpoint} ${result.message}');
    expect(await chat(service), 'Thanks for clarifying.');
  });

  test('both Gemini transports reject remote cleartext before sending and allow IPv6 loopback', () async {
    final remote = settings.copyWith(useTls: false);
    final local = remote.copyWith(customHost: '[::1]:9000');
    var requests = 0;
    final service = GeminiRestService(client: MockClient((_) async {
      requests++;
      return http.Response('', 200);
    }));
    expect((await service.testConnection(remote)).ok, isFalse);
    expect(requests, 0);
    expect(() => GeminiLiveService.buildWebSocketUri(remote), throwsFormatException);
    expect(GeminiRestService.buildGenerateContentUri(local).port, 9000);
    expect(GeminiLiveService.buildWebSocketUri(local).scheme, 'ws');
  });

  test('a REST redirect fails without a second credential-bearing request', () async {
    final source = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final destination = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final client = IOClient(HttpClient()..findProxy = (_) => 'DIRECT');
    addTearDown(() async {
      client.close();
      await source.close(force: true);
      await destination.close(force: true);
    });
    var forwarded = 0;
    destination.listen((request) async {
      forwarded++;
      await request.response.close();
    });
    String? receivedKey;
    Uri? receivedUri;
    source.listen((request) async {
      receivedKey = request.headers.value('x-goog-api-key');
      receivedUri = request.uri;
      await request.drain<void>();
      await request.response.redirect(Uri.http('127.0.0.1:${destination.port}', '/elsewhere'), status: 303);
    });
    final service = GeminiRestService(client: client);
    final result = await service.testConnection(settings.copyWith(customHost: '127.0.0.1:${source.port}', useTls: false));
    expect(result.ok, isFalse);
    expect(result.statusCode, 303);
    expect(receivedKey, keyMarker);
    expect(receivedUri?.hasQuery, isFalse);
    expect(forwarded, 0);
  });

  test('testConnection disables thinking budget for Gemini 2.5/3.x/4 models so visible text is not starved', () async {
    Map<String, dynamic>? captured;
    final service = GeminiRestService(
      client: MockClient((request) async {
        captured = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'finishReason': 'STOP',
                'content': {
                  'parts': [
                    {'text': 'OK'},
                  ],
                },
              },
            ],
          }),
          200,
        );
      }),
    );
    final res = await service.testConnection(
      settings.copyWith(restModel: 'gemini-3.8-flash'),
    );
    expect(res.ok, isTrue);
    expect(captured?['generationConfig']?['thinkingConfig']?['thinkingBudget'], 0);
    expect(captured?['generationConfig']?['maxOutputTokens'], 16);
  });
}
