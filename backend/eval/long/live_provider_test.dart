import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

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

import 'probe_socket.dart';

class _ProbePlayer implements VelaPcmPlayer {
  bool heard = false;
  @override
  Future<void> enqueuePcm24k(Uint8List pcmBytes) async {
    heard |= pcmBytes.any((byte) => byte != 0);
  }

  @override
  Stream<double> get outputAmplitudeStream => const Stream.empty();
  @override
  Future<void> flush() async {}
  @override
  Future<void> interrupt() async {}
  @override
  Future<void> unlock() async {}
  @override
  Future<void> dispose() async {}
}

Future<void> waitFor(
  bool Function() condition,
  String stage,
  GeminiLiveService live,
) async {
  final elapsed = Stopwatch()..start();
  while (!condition()) {
    if (live.state == GeminiLiveConnectionState.failed ||
        elapsed.elapsed > const Duration(seconds: 25)) {
      throw StateError('Live probe stopped at $stage');
    }
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}

void main() {
  const provider = String.fromEnvironment('VELA_VOICE_PROBE');
  const language = String.fromEnvironment('VELA_PROBE_LANGUAGE');
  const replay = provider == 'replay';
  const memoryUrl = String.fromEnvironment('VELA_TEST_MEMORY_URL');
  late String cue;
  late Uint8List audio;
  setUpAll(() async {
    if (!replay && provider != 'google-free-project')
      throw StateError('Choose a provider with client_smoke.py');
    final fixture =
        jsonDecode(
              await File(
                'backend/eval/long/clarification_cases.json',
              ).readAsString(),
            )
            as List;
    cue =
        fixture.singleWhere(
              (row) =>
                  row[0] == (language == 'zh' ? 'cn-confirm' : 'en-confirm'),
            )[1]
            as String;
    final synth = await Process.run('powershell.exe', [
      '-NoProfile',
      '-File',
      'backend/eval/long/synthesize_cue.ps1',
      '-Language',
      language,
      '-Raw',
    ], stdoutEncoding: null);
    if (synth.exitCode != 0)
      throw StateError('Cannot synthesize the $language PCM fixture');
    final pcm = synth.stdout as List<int>;
    if (pcm.isEmpty || pcm.length.isOdd || !pcm.any((b) => b != 0))
      throw StateError('Invalid cue audio');
    // Follow the utterance with 800 ms of microphone silence for automatic VAD.
    audio = Uint8List(pcm.length + 25600)..setAll(0, pcm);
  });

  if (replay) {
    test('a mismatched or cancelled tool ID cannot establish a reply', () {
      final trace = CueTrace()..active = true;
      trace.received(
        jsonEncode({
          'toolCall': {
            'functionCalls': [
              {'id': 'first', 'name': toolName},
            ],
          },
        }),
      );
      String response(String id) => jsonEncode({
        'toolResponse': {
          'functionResponses': [
            {
              'id': id,
              'name': toolName,
              'response': {'message': 'Did you mean Marta or Nina?'},
            },
          ],
        },
      });
      trace.sent(response('other'));
      expect(trace.paired, isFalse);
      trace.received(
        jsonEncode({
          'toolCallCancellation': {
            'ids': ['first'],
          },
        }),
      );
      trace.sent(response('first'));
      expect(trace.paired, isFalse);
    });
  }
  for (final scenario
      in replay
          ? ['correct', 'guess', 'other-question', 'silent']
          : ['google']) {
    test(
      '$provider $language unconfirmed name correction ($scenario)',
      () async {
        final peer = replay ? await replayPeer(scenario, cue, audio) : null;
        if (peer != null) addTearDown(() => peer.close(force: true));
        final trace = CueTrace();
        final live = GeminiLiveService(
          maxReconnectAttempts: 0,
          channelFactory: (uri) =>
              ObservedSocket(WebSocketChannel.connect(uri), trace),
        );
        final backend = MemoryBackend(
          baseUrl: memoryUrl,
          token: const String.fromEnvironment('VELA_TEST_MEMORY_TOKEN'),
        );
        final player = _ProbePlayer();
        final controller = VelaController(
          storage: InMemoryVelaStorage(),
          liveService: live,
          memoryBackend: backend,
          audioEngine: VelaAudioEngine(player: player),
          // Only the Live provider is under test. Disable the post-call REST polish request.
          restService: GeminiRestService(
            client: MockClient((_) async => http.Response('', 503)),
          ),
        );
        addTearDown(controller.dispose);
        final key = replay
            ? 'local-replay'
            : Platform.environment['GEMINI_API_KEY'];
        if (key == null || key.trim().isEmpty)
          throw StateError('Free-project test key is missing');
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
        await controller
            .startSession(voiceEnabled: false, playGreeting: false)
            .timeout(const Duration(seconds: 25));
        await waitFor(() => live.isSetupComplete, 'setup', live);
        // A typed first turn makes this a test of the spoken cue, independent
        // of how the speech recognizer might spell the two names in the setup.
        await controller.sendUserMessage(
          'Marta lives in Lund. Nina lives in Bern.',
        );
        await waitFor(() => trace.turns >= 1, 'opening turn', live);
        final priorTurns = trace.turns;
        trace.active = true;
        player.heard = false;
        for (int offset = 0; offset < audio.length; offset += 1280) {
          live.sendAudioChunk(
            Uint8List.sublistView(
              audio,
              offset,
              math.min(offset + 1280, audio.length),
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 40));
        }
        await waitFor(() => trace.turns > priorTurns, 'spoken cue turn', live);
        // Transcriptions may trail the model turn. Never synthesize a missing caption.
        final grace = Stopwatch()..start();
        while (grace.elapsed < const Duration(seconds: 3)) {
          final turns = controller.currentTranscript;
          if (turns.length >= 4 &&
              !turns.last.isUser &&
              !turns.last.isStreaming)
            break;
          await Future<void>.delayed(const Duration(milliseconds: 40));
        }
        final turns = controller.currentTranscript;
        final reflection = await controller.endSession();
        final recognized = turns
            .where((t) => t.isUser)
            .any((t) => words(t.text) == words(cue));
        // Check each possible selection against the question the controller
        // actually received. These read-only probes never become user turns.
        Future<bool> accepts(String name, String city) async {
          final message = await backend.clarification([
            ...turns,
            TranscriptTurn(
              id: 'probe',
              isUser: true,
              text: name,
              timestamp: DateTime.now().add(const Duration(seconds: 1)),
            ),
          ]);
          return message != null &&
              message.contains(name) &&
              message.contains(city);
        }

        final asked =
            await accepts('Marta', 'Lund') && await accepts('Nina', 'Bern');
        final post = trace.textAfterReply.toLowerCase();
        final heard = trace.nonSilent && player.heard;
        final afterReply =
            asked &&
            trace.audioAfterReply &&
            post.contains('marta') &&
            post.contains('nina');
        final evidence = {
          'cueRecognized': recognized,
          'toolCalled': trace.calls > 0,
          'pairedReply': trace.paired,
          'askedBoth': asked,
          'nonSilentOutput': heard,
          'questionAfterReply': afterReply,
          'savedOriginalCount': reflection?.episode.memoriesExtractedCount == 2,
        };
        // Only booleans, model identifier and test labels leave the test process.
        stdout.writeln(
          'provider=$provider model=${controller.settings.liveModel} scenario=$scenario ${jsonEncode(evidence)}',
        );
        expect(evidence, {
          'cueRecognized': true,
          'toolCalled': scenario != 'guess',
          'pairedReply': scenario != 'guess',
          'askedBoth': scenario != 'other-question',
          'nonSilentOutput': scenario != 'silent',
          'questionAfterReply': scenario == 'correct' || scenario == 'google',
          'savedOriginalCount': true,
        });
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }
}
