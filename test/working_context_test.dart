import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/services/gemini_rest_service.dart';
import 'package:vela/services/working_context.dart';
import 'package:vela/services/memory_backend.dart';

void main() {
  test(
    'residence preview abstains on incomplete or oversized evidence',
    () async {
      final memory = MemoryBackend(
        baseUrl: 'http://localhost',
        token: 'test',
        client: MockClient(
          (_) async => throw StateError('Unexpected partial request'),
        ),
      );
      addTearDown(memory.close);
      final t = TranscriptTurn(
        id: '1',
        isUser: true,
        text: 'Tara lives in Rennes.',
        timestamp: DateTime.utc(2026),
      );
      for (final history in [
        [t.copyWith(isStreaming: true)],
        List.filled(33, t),
        [t.copyWith(text: 'Tara lives in Rennes. ${'语' * 2200}')],
      ]) {
        final result = await memory.recall(
          'Where does Tara live?',
          history: history,
        );
        expect(result['status'], 'unavailable');
      }
    },
  );
  test(
    'post-call polish samples the whole call and saves only grounded user quotes',
    () async {
      final history = List.generate(
        120,
        (i) => TranscriptTurn(
          id: 'u$i',
          isUser: true,
          timestamp: DateTime.utc(2026),
          text: 'I said sentence $i.',
        ),
      );
      history.add(
        history.last.copyWith(isUser: false, text: 'Assistant-only claim.'),
      );
      final rest = GeminiRestService(
        client: MockClient((req) async {
          final prompt =
              jsonDecode(
                    utf8.decode(req.bodyBytes),
                  )['contents'][0]['parts'][0]['text']
                  as String;
          expect('I said sentence'.allMatches(prompt), hasLength(8));
          expect(prompt, contains('I said sentence 0.'));
          expect(prompt, contains('I said sentence 119.'));
          expect(prompt, isNot(contains('Assistant-only claim.')));
          final result = jsonEncode([
            {
              'youSaid': 'I said sentence 119.',
              'nativeWay': 'My last sentence.',
            },
            {
              'youSaid': 'Assistant-only claim.',
              'nativeWay': 'Should be discarded.',
            },
          ]);
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'text': result},
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }),
      );
      addTearDown(rest.dispose);
      final cards = await rest.generateNativePolish(
        settings: const AppSettings(apiKey: 'test'),
        transcript: history,
      );
      expect(cards.single.youSaid, 'I said sentence 119.');
    },
  );

  test(
    'one simulated hour preserves the last reply and a relevant early turn',
    () async {
      final start = DateTime.utc(2026);
      final history = List.generate(
        240,
        (i) => TranscriptTurn(
          id: 'turn-$i',
          isUser: i.isEven,
          timestamp: start.add(Duration(seconds: 15 * i)),
          text: switch (i) {
            4 => 'Our lighthouse project is called 青禾。',
            239 => 'What material did we pick yesterday?',
            _ => 'ordinary unrelated conversation turn $i',
          },
        ),
      );
      const question = 'Back to the lighthouse 青禾, which material?';
      final window = WorkingContext.select(history, question);
      expect(
        utf8.encode(jsonEncode(window)).length,
        lessThanOrEqualTo(WorkingContext.maxBytes),
      );
      expect(window['earlier'].single['text'], contains('青禾'));
      final rest = GeminiRestService(
        client: MockClient((req) async {
          final payload = jsonDecode(utf8.decode(req.bodyBytes));
          final turns = payload['contents'] as List;
          expect(
            turns[turns.length - 2]['parts'][0]['text'],
            history.last.text,
          );
          expect(turns.last['parts'].last['text'], question);
          expect(turns.last['parts'].first['text'], contains('青禾'));
          expect(
            turns.last['parts'].first['text'],
            contains('historical data'),
          );
          expect(
            payload['system_instruction']['parts'][0]['text'],
            'test instruction',
          );
          expect(jsonEncode(turns), isNot(contains('conversation turn 100')));
          return http.Response(
            jsonEncode({
              'candidates': [
                {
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
      addTearDown(rest.dispose);
      expect(
        await rest.sendTextChat(
          settings: const AppSettings(apiKey: 'test'),
          systemInstruction: 'test instruction',
          history: history,
          userMessage: question,
          personalMemory: {'value': 'historical data'},
        ),
        'OK',
      );
      final huge = history
          .map((t) => t.copyWith(text: '换行\n🙂"' * 300))
          .toList();
      final bounded = WorkingContext.select(huge, '换行');
      expect(
        utf8.encode(jsonEncode(bounded)).length,
        lessThanOrEqualTo(WorkingContext.maxBytes),
      );
      expect(bounded['recent'].last['text'], startsWith('…'));
    },
  );
}
