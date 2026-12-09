import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/services/gemini_rest_service.dart';
import 'package:vela/services/working_context.dart';
import 'package:vela/services/memory_backend.dart';

void main() {
  test('retrieve a passage from a long turn after a bilingual chat', () {
    const booking =
        'Registration was closing. My sister offered to split the fee.';
    const checkup = '体检改到周五了，因为周四要陪妹妹搬家。';
    const radio =
        'The sound at the start of the radio show was a bicycle bell.';
    final padding = 'I took a slow walk around the park. 晚上一路聊天。' * 42;
    final noisy = '风很大🙂，\n窗上写着"雾"。' * 90;
    final cases = [
      (
        4,
        '$booking $padding',
        'Back to registration, why did I wait?',
        booking,
      ),
      (5, '$padding $checkup $padding', '体检为什么改期了？', checkup),
      (4, '$padding $radio', 'What sound opened the radio show?', radio),
      (6, '$noisy$checkup$noisy', '再说说体检吧。', checkup),
      (237, '$booking $padding', 'What happened with registration?', booking),
      (238, '$padding $checkup $noisy', '怎么安排体检的？', checkup),
    ];
    final missed = <String>[];
    for (final (index, longTurn, question, detail) in cases) {
      final history = List.generate(
        240,
        (i) => TranscriptTurn(
          id: '$i',
          isUser: i.isEven,
          timestamp: DateTime.utc(2026).add(Duration(seconds: 15 * i)),
          text: i == index
              ? longTurn
              : i == 239
              ? 'We can continue after tea.'
              : '闲聊过后又走了一段路。',
        ),
      );
      final packet = WorkingContext.select(history, question);
      final rows = [...packet['earlier'] as List, ...packet['recent'] as List];
      final role = history[index].isUser ? 'user' : 'model';
      if (!rows.any(
        (row) =>
            row['role'] == role && (row['text'] as String).contains(detail),
      )) {
        missed.add(question);
      }
      expect(packet['recent'].last['text'], history.last.text);
      expect(
        utf8.encode(jsonEncode(packet)).length,
        lessThanOrEqualTo(WorkingContext.maxBytes),
      );
      for (final row in rows) {
        final text = (row['text'] as String)
            .replaceFirst(RegExp('^…'), '')
            .replaceFirst(RegExp(r'…$'), '');
        expect(history.any((turn) => turn.text.contains(text)), isTrue);
        expect(text, isNot(contains('�')));
      }
    }
    expect(
      missed,
      isEmpty,
      reason: 'complete detail with its speaker in the bounded packet',
    );
  });

  test(
    'a repeated keyword in the recent tail still finds the earlier reason',
    () {
      const reason =
          'Registration cost eighty euros. My sister offered to pay half.';
      const tail = 'I will finish registration later.';
      final history = [
        TranscriptTurn(
          id: 'user',
          timestamp: DateTime.utc(2026),
          isUser: true,
          text: '$reason ${'后来一路聊到天黑。' * 110} $tail',
        ),
      ];
      final packet = WorkingContext.select(history, 'registration');
      expect(packet['recent'].single['text'], endsWith(tail));
      expect(packet['earlier'].single['text'], contains(reason));
      expect(packet['earlier'].single['role'], 'user');
      expect(WorkingContext.select(history, 'lighthouse')['earlier'], isEmpty);
    },
  );

  test(
    'telling a story about delay or parking versus resuming a parked subject',
    () {
      const registration =
          'I put off registration until my sister could split the fee.';
      const checkup = '体检先搁置了，因为当时要搬家。';
      const parking = 'I parked the scooter at the west gate.';
      const money = 'I set aside fifty euros for the train.';
      const cover = "Waxed linen. Let's park that until tomorrow.";
      const episode = 'A bicycle bell. 这件事先搁一下。';
      final history = List.generate(
        120,
        (i) => TranscriptTurn(
          id: '$i',
          timestamp: DateTime.utc(2026),
          isUser: i.isOdd,
          text: switch (i) {
            1 => registration,
            3 => checkup,
            5 => parking,
            7 => money,
            10 => 'Which cover did you choose for the lantern?',
            11 => cover,
            16 => 'What sound opens the episode?',
            17 => episode,
            _ => '后来我们沿着小路走。',
          },
        ),
      );
      final failures = <String>[];
      for (final (question, expected) in [
        ('Why did I put off registration?', registration),
        ('回到报名，why did I put off registration?', registration),
        ('我当时为什么把体检搁置了？', checkup),
        ('Where was the scooter parked?', parking),
        ('How much did I set aside for the train?', money),
        (
          'Back to the topic we parked: which cover did we choose for the lantern?',
          cover,
        ),
        ('Which sound opens the episode we set aside?', episode),
        ('接着聊刚才没聊完的那个话题，the lantern cover 用什么材料？', cover),
      ]) {
        final rows =
            WorkingContext.select(history, question)['earlier'] as List;
        final answers = rows
            .where((r) => r['role'] == 'user')
            .map((r) => r['text']);
        if (!answers.contains(expected) ||
            [
              cover,
              episode,
            ].any((other) => other != expected && answers.contains(other))) {
          failures.add(question);
        }
      }
      expect(failures, isEmpty);
      // Without a topic name, the excerpts can support more than one answer.
      final ambiguous = WorkingContext.select(
        history,
        'Which topic did we put off?',
      );
      final candidates = (ambiguous['earlier'] as List)
          .where((row) => row['role'] == 'user')
          .map((row) => row['text']);
      expect(candidates, unorderedEquals([cover, episode]));
    },
  );

  test('a long answer keeps its opening beside the question it answers', () {
    const detail =
        'Waxed linen, because the rain goes straight through cotton.';
    final history = List.generate(
      120,
      (i) => TranscriptTurn(
        id: '$i',
        timestamp: DateTime.utc(2026),
        isUser: i.isOdd,
        text: switch (i) {
          2 => 'Which material should we use for the cover?',
          3 => '$detail ${'一路上又聊了很久。' * 120}',
          _ => 'An ordinary afternoon.',
        },
      ),
    );
    final earlier = WorkingContext.select(
      history,
      'Which material?',
    )['earlier'];
    expect(earlier.first, {'role': 'model', 'text': history[2].text});
    expect(earlier.last['text'], contains(detail));
    expect(earlier.last['role'], 'user');
  });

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
            4 => 'Our lighthouse project is called 青禾。${'沿着海边我们聊了很久。' * 110}',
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
          expect(
            turns.last['parts'].first['text'],
            contains('Our lighthouse project is called 青禾。'),
          );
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
