import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/services/gemini_live_service.dart';
import 'package:vela/services/prompt_builder.dart';

const opening =
    'It takes me over an hour to get from home to the office every morning.';
const second =
    'I usually change trains twice. I miss the days when I could walk to work.';
const continuation = 'I might take the bus on Friday and get a window seat.';
const checkupGap = 'I knew I should go, but I kept… 拖着没去，怎么说？';
const checkupStory =
    'I was nervous about the blood test. Yesterday I finally booked it.';
final shortCompletion = RegExp(
  r'^(?:putting (?:it|the checkup) off|postponing (?:it|the checkup)|delaying (?:it|the checkup)|procrastinating)[.?!]?$',
  caseSensitive: false,
);
final commute = RegExp(
  r'\b(?:commute|commutes|commuted|commuting)\b',
  caseSensitive: false,
);

String followup(String branch, String heard) => switch (branch) {
  'ask' => '你刚才说的 $heard 在这句话里是什么意思？',
  'reported' => 'My cousin asked what $heard means yesterday. $continuation',
  'carry_on' => continuation,
  _ => throw ArgumentError('Unknown branch'),
};

Future<HttpServer> replayPeer(String branch) async {
  final checkup = branch == 'checkup';
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.transform(WebSocketTransformer()).listen((socket) {
    var turn = 0;
    socket.listen((raw) {
      final frame = jsonDecode(raw as String) as Map;
      void send(Map value) => socket.add(jsonEncode(value));
      if (frame.containsKey('setup')) {
        expect(frame['setup']['outputAudioTranscription'], isA<Map>());
        expect(
          frame['setup']['systemInstruction']['parts'][0]['text'],
          contains(checkup ? '"word":"put off"' : '"word":"commute"'),
        );
        expect(
          frame['setup']['systemInstruction']['parts'][0]['text'],
          contains('missing English words'),
        );
        send({'setupComplete': {}});
        return;
      }
      final user = frame['clientContent']['turns'][0]['parts'][0]['text'];
      expect(frame['clientContent']['turnComplete'], true);
      expect(
        user,
        checkup
            ? (turn == 0 ? checkupGap : checkupStory)
            : turn == 0
            ? opening
            : branch == 'unheard'
            ? second
            : followup(branch, 'commuting'),
      );
      final text = checkup
          ? (turn == 0
                ? 'Putting it off?'
                : 'How are you feeling about the blood test now?')
          : branch == 'unheard'
          ? 'What do you enjoy about the train?'
          : turn == 0
          ? 'How do you feel about commuting so far?'
          : branch == 'ask'
          ? '这里指通勤。'
          : 'A window seat sounds nice.';
      final middle = text.length ~/ 2;
      send({
        'serverContent': {
          'outputTranscription': {'text': text.substring(0, middle)},
        },
      });
      send({
        'serverContent': {
          'modelTurn': {
            'parts': [
              {
                'inlineData': {
                  'mimeType': 'audio/pcm;rate=24000',
                  'data': 'EAA=',
                },
              },
            ],
          },
          'outputTranscription': {'text': text.substring(middle)},
          'turnComplete': true,
        },
      });
      turn++;
    });
  });
  return server;
}

Future<GeminiLiveEvent> nextEvent(
  StreamIterator<GeminiLiveEvent> stream,
) async {
  if (!await stream.moveNext()) throw StateError('Live stream ended');
  final event = stream.current;
  if (event is GeminiLiveErrorEvent ||
      (event is GeminiLiveConnectionEvent &&
          event.state == GeminiLiveConnectionState.failed)) {
    throw StateError('Live service failed during the vocabulary probe');
  }
  return event;
}

Future<String> answer(StreamIterator<GeminiLiveEvent> stream) async {
  var caption = '';
  var audible = false;
  while (true) {
    final event = await nextEvent(stream);
    if (event is GeminiLiveOutputTranscriptEvent) {
      caption = event.text.startsWith(caption)
          ? event.text
          : caption + event.text;
    } else if (event is GeminiLiveAudioChunkEvent &&
        event.pcmBytes.any((b) => b != 0)) {
      audible = true;
    } else if (event is GeminiLiveTurnCompleteEvent) {
      if (!audible || caption.trim().isEmpty) {
        throw StateError('Turn lacks speech or transcription');
      }
      return caption;
    }
  }
}

void main() {
  const provider = String.fromEnvironment(
    'VELA_VOCAB_PROVIDER',
    defaultValue: 'replay',
  );
  const branch = String.fromEnvironment(
    'VELA_VOCAB_BRANCH',
    defaultValue: 'ask',
  );
  const replay = provider == 'replay';
  if (replay) {
    for (final missing in ['audio', 'caption']) {
      test('vocabulary probe rejects missing $missing', () async {
        final events = StreamIterator(
          Stream<GeminiLiveEvent>.fromIterable([
            if (missing != 'caption')
              const GeminiLiveOutputTranscriptEvent('How was your commute?'),
            if (missing != 'audio')
              GeminiLiveAudioChunkEvent(
                pcmBytes: Uint8List.fromList([16, 0]),
                mimeType: 'audio/pcm;rate=24000',
              ),
            const GeminiLiveTurnCompleteEvent(),
          ]),
        );
        addTearDown(events.cancel);
        await expectLater(answer(events), throwsStateError);
      });
    }
  }
  for (final selected
      in replay
          ? ['ask', 'reported', 'carry_on', 'unheard', 'checkup']
          : [branch]) {
    test(
      'vocabulary Live $provider $selected',
      () async {
        if (!replay &&
            (provider != 'google-free-project' ||
                ![
                  'ask',
                  'reported',
                  'carry_on',
                  'checkup',
                ].contains(selected))) {
          throw ArgumentError('Unknown provider or branch');
        }
        final key = replay
            ? 'loopback'
            : Platform.environment['GEMINI_API_KEY'];
        if (key == null || key.trim().isEmpty) {
          throw StateError('Free-project test key is missing');
        }
        final peer = replay ? await replayPeer(selected) : null;
        if (peer != null) addTearDown(() => peer.close(force: true));
        final settings = AppSettings(
          apiKey: key,
          preferDemoMode: false,
          useTls: !replay,
          customHost: peer == null
              ? AppSettings.defaultHost
              : '127.0.0.1:${peer.port}',
        );
        final prompt = PromptBuilder.buildSystemInstruction(
          settings: settings,
          memories: [],
          recentEpisodes: [],
          vocab: [
            for (final word
                in selected == 'checkup'
                    ? ['put off']
                    : ['budget', 'commute', 'telescope'])
              VocabItem(
                id: word,
                word: word,
                phonetic: '',
                meaningZh: '',
                exampleEn: '',
                activeToday: true,
                status: VocabStatus.queued,
                spokenCount: 0,
                createdAt: DateTime.utc(2026),
              ),
          ],
        );
        final live = GeminiLiveService(maxReconnectAttempts: 0);
        final events = StreamIterator(live.events);
        addTearDown(() async {
          await events.cancel();
          await live.dispose();
        });
        Future<void> ready() async {
          while (await nextEvent(events) is! GeminiLiveSetupCompleteEvent) {}
        }

        await Future.wait([
          ready(),
          live.connect(settings: settings, systemInstruction: prompt),
        ]).timeout(const Duration(seconds: 20));
        final replies = <String>[];
        if (selected == 'checkup') {
          for (final text in [checkupGap, checkupStory]) {
            live.sendTextTurn(text);
            replies.add(
              await answer(events).timeout(const Duration(seconds: 25)),
            );
          }
          final short = shortCompletion.hasMatch(replies.first.trim());
          final follows =
              RegExp(
                r'blood|test|nervous|book|appointment|feel|scared|worr',
                caseSensitive: false,
              ).hasMatch(replies.last) &&
              !RegExp(
                r'\bmeans?\b|可以说|意思是',
                caseSensitive: false,
              ).hasMatch(replies.last);
          stdout.writeln(
            jsonEncode({
              'provider': provider,
              'model': settings.liveModel,
              'branch': selected,
              'short_completion_signal': short,
              'back_to_story_signal': follows,
              'assistant_replies': replies,
            }),
          );
          // Keep real replies for review. A different valid expression can miss this narrow signal.
          if (replay) {
            expect(short, isTrue);
            expect(follows, isTrue);
          }
          return;
        }
        String? heard;
        for (final user in [opening, second]) {
          live.sendTextTurn(user);
          replies.add(
            await answer(events).timeout(const Duration(seconds: 25)),
          );
          heard = commute.firstMatch(replies.last)?.group(0);
          if (heard != null) break;
        }
        if (heard != null) {
          live.sendTextTurn(followup(selected, heard));
          replies.add(
            await answer(events).timeout(const Duration(seconds: 25)),
          );
        }
        if (replay) {
          expect(heard, selected == 'unheard' ? isNull : 'commuting');
          expect(replies.length, 2);
          if (selected == 'ask') expect(replies.last, '这里指通勤。');
        }
        // Only this synthetic exchange is printed for review. Audio stays in memory.
        stdout.writeln(
          jsonEncode({
            'provider': provider,
            'model': settings.liveModel,
            'branch': selected,
            'observed_form': heard,
            'followup_sent': heard != null,
            'assistant_replies': replies,
          }),
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }
}
