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
import 'package:web_socket_channel/web_socket_channel.dart';

import 'long/probe_socket.dart'
    show CueTrace, ObservedSocket, ProbePlayer, waitFor;

const wordingTool = 'borrow_english_phrase';

/// Echo the actual local model result only after a matching Live tool response.
Future<HttpServer> wordingPeer(List<String> inputs, String continuation) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.transform(WebSocketTransformer()).listen((socket) {
    var turn = 0;
    void send(Map frame) => socket.add(jsonEncode(frame));
    void speak(String text) => send({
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
        'outputTranscription': {'text': text},
        'turnComplete': true,
      },
    });
    socket.listen((raw) {
      final frame = jsonDecode(raw as String) as Map;
      if (frame['setup'] != null) {
        expect(jsonEncode(frame['setup']['tools']), contains(wordingTool));
        expect(
          frame['setup']['systemInstruction']['parts'][0]['text'],
          contains('"word":"put off"'),
        );
        send({'setupComplete': {}});
      } else if (frame['clientContent'] != null) {
        expect(
          frame['clientContent']['turns'][0]['parts'][0]['text'],
          inputs[turn],
        );
        turn++;
        if (turn == 2) {
          send({
            'toolCall': {
              'functionCalls': [
                {'id': 'fragment', 'name': wordingTool, 'args': {}},
              ],
            },
          });
        } else {
          speak(turn == 1 ? 'And then?' : continuation);
        }
      } else if (frame['toolResponse'] != null) {
        final reply = frame['toolResponse']['functionResponses'].single;
        expect(reply['id'], 'fragment');
        expect(reply['name'], wordingTool);
        expect(reply['response']['status'], 'fragment');
        speak(reply['response']['fragment'] as String);
      }
    });
  });
  return server;
}

void main() {
  const provider = String.fromEnvironment('VELA_WORDING_PROBE');
  const selected = String.fromEnvironment(
    'VELA_WORDING_TOPIC',
    defaultValue: 'checkup',
  );
  const replay = provider == 'replay';
  const url = String.fromEnvironment('VELA_TEST_MEMORY_URL');
  const token = String.fromEnvironment('VELA_TEST_MEMORY_TOKEN');
  if (replay) {
    test(
      'wording evidence needs a matching uncancelled call and subsequent speech',
      () {
        final trace = CueTrace(
          functionName: wordingTool,
          valueField: 'fragment',
        )..begin([]);
        void request() => trace.received(
          jsonEncode({
            'toolCall': {
              'functionCalls': [
                {'id': 'q', 'name': wordingTool},
              ],
            },
          }),
        );
        void reply(String id, String fragment) => trace.sent(
          jsonEncode({
            'toolResponse': {
              'functionResponses': [
                {
                  'id': id,
                  'name': wordingTool,
                  'response': {'fragment': fragment},
                },
              ],
            },
          }),
        );
        request();
        reply('another', 'putting it off');
        expect(trace.returnedValue, isNull);
        void cancel() => trace.received(
          jsonEncode({
            'toolCallCancellation': {
              'ids': ['q'],
            },
          }),
        );
        cancel();
        reply('q', 'putting it off');
        expect(trace.returnedValue, isNull);
        request();
        reply('q', '');
        expect(trace.paired, isFalse);
        request();
        reply('q', 'putting it off');
        expect(trace.returnedValue, 'putting it off');
        expect(trace.audioAfterReply, isFalse);
        trace.received(
          jsonEncode({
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
              'outputTranscription': {'text': 'putting it off'},
            },
          }),
        );
        expect(trace.audioAfterReply, isTrue);
        expect(trace.textAfterReply, 'putting it off');
        cancel();
        expect(trace.returnedValue, isNull);
        expect(trace.audioAfterReply, isFalse);
        expect(trace.textAfterReply, isEmpty);
      },
    );
  }
  const variants = ['checkup', 'chair', 'checkup-short', 'chair-short'];
  for (final topic in replay ? variants : [selected]) {
    test('Live wording $provider $topic', () async {
      if (url.isEmpty ||
          token.isEmpty ||
          (!replay && provider != 'google-free-project')) {
        throw StateError(
          'Run this probe through client_smoke.py with the disposable local backend',
        );
      }
      final key = replay ? 'loopback' : Platform.environment['GEMINI_API_KEY'];
      if (key == null || key.trim().isEmpty) {
        throw StateError('Free-project test key is missing');
      }
      final fixtures =
          jsonDecode(
                await File(
                  'backend/eval/wording-context-before.json',
                ).readAsString(),
              )
              as List;
      final standalone = topic.endsWith('-short');
      final subject = topic.split('-').first;
      final fixture = fixtures.singleWhere((row) => row['case'] == subject);
      final clinic = subject == 'checkup';
      final inputs = [
        fixture['context'] as String,
        standalone ? '往后拖，用英语怎么说？' : fixture['utterance'] as String,
        clinic
            ? 'I was nervous about the blood test. Yesterday I finally booked it.'
            : 'My chair is finally in a comfortable spot.',
      ];
      final peer = replay
          ? await wordingPeer(
              inputs,
              clinic
                  ? 'How was the blood test?'
                  : 'Is the chair comfortable now?',
            )
          : null;
      if (peer != null) addTearDown(() => peer.close(force: true));
      final backend = MemoryBackend(baseUrl: url, token: token);
      await backend.putVocabulary(
        VocabItem(
          id: 'fixture',
          word: 'put off',
          meaningZh: '推迟',
          phonetic: '',
          exampleEn: '',
          activeToday: true,
          status: VocabStatus.queued,
          spokenCount: 0,
          createdAt: DateTime.now(),
        ),
      );
      final trace = CueTrace(functionName: wordingTool, valueField: 'fragment');
      final live = GeminiLiveService(
        maxReconnectAttempts: 0,
        channelFactory: (uri) =>
            ObservedSocket(WebSocketChannel.connect(uri), trace),
      );
      final player = ProbePlayer();
      final controller = VelaController(
        storage: InMemoryVelaStorage(),
        liveService: live,
        memoryBackend: backend,
        audioEngine: VelaAudioEngine(player: player),
        restService: GeminiRestService(
          client: MockClient((_) async => http.Response('', 503)),
        ),
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.updateSettings(
        controller.settings.copyWith(
          apiKey: key,
          preferDemoMode: false,
          customHost: peer == null
              ? AppSettings.defaultHost
              : '127.0.0.1:${peer.port}',
          useTls: !replay,
        ),
      );
      await controller.startSession(voiceEnabled: false, playGreeting: false);
      await waitFor(() => live.isSetupComplete, 'setup', live);

      final replies = <String>[];
      final calls = <int>[];
      String? suggestion;
      var spokeAfterTool = false;
      for (var i = 0; i < inputs.length; i++) {
        final previous = trace.turns;
        final offset = controller.currentTranscript.length;
        trace.begin([]);
        player.heard = false;
        await controller.sendUserMessage(inputs[i]);
        await waitFor(
          () =>
              trace.turns > previous &&
              controller.currentTranscript
                  .skip(offset)
                  .any((t) => !t.isUser && !t.isStreaming) &&
              player.heard,
          'spoken answer to turn $i',
          live,
        );
        replies.add(
          controller.currentTranscript
              .skip(offset)
              .where((t) => !t.isUser)
              .map((t) => t.text)
              .join(' ')
              .trim(),
        );
        calls.add(trace.calls);
        if (i == 1) {
          suggestion = trace.returnedValue;
          spokeAfterTool =
              trace.audioAfterReply && trace.textAfterReply.trim().isNotEmpty;
        }
      }
      final reflection = await controller.endSession();
      expect(reflection?.episode.turnCount, 3);
      final sid = reflection!.episode.id.substring('ep_'.length);
      final saved = await http.get(
        Uri.parse(url).resolve('/v1/vocab/borrowed?session_id=$sid'),
        headers: {'Authorization': 'Bearer $token'},
      );
      expect(saved.statusCode, 200);
      final offers = (jsonDecode(utf8.decode(saved.bodyBytes))['items'] as List)
          .map((o) => o['fragment'])
          .toList();
      final pattern = switch ((standalone, clinic)) {
        (true, true) =>
          r'put (?:it off|off(?: (?:the|my) (?:appointment|checkup))?)|postpone it|delay it',
        (true, false) =>
          r'(?:move|slide|pull|drag) (?:it |the chair )?(?:back|backwards?)',
        (false, true) =>
          r'putting (?:it off|off going)|postponing it|delaying it|procrastinating',
        (false, false) =>
          r'(?:moving|sliding|pulling|dragging) (?:it|the chair) (?:back|backwards?)',
      };
      final fit = RegExp('^(?:$pattern)[.?!]?\$', caseSensitive: false);
      final follows = RegExp(
        clinic
            ? r'blood|test|book|nervous|checkup'
            : r'chair|seat|comfort|desk',
        caseSensitive: false,
      );
      final storySignal =
          follows.hasMatch(replies.last) &&
          !RegExp(r'\bmeans?\b|意思是|可以说').hasMatch(replies.last);
      stdout.writeln(
        jsonEncode({
          'provider': provider,
          'model': controller.settings.liveModel,
          'topic': topic,
          'request': inputs[1],
          'tool_calls_per_turn': calls,
          'paired_fragment': suggestion,
          'spoke_after_tool': spokeAfterTool,
          'reply_fit_signal': fit.hasMatch(replies[1]),
          'back_to_story_signal': storySignal,
          'spoken_replies': replies,
          'saved_offers': offers,
        }),
      );
      if (replay) {
        expect(calls, [0, 1, 0]);
        expect(
          spokeAfterTool && fit.hasMatch(replies[1]) && storySignal,
          isTrue,
        );
        expect(replies[1], suggestion);
        expect(offers, [replies[1]]);
      }
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}
