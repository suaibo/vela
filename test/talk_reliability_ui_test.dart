import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vela/services/gemini_rest_service.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vela/main.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/screens/talk_screen.dart';
import 'package:vela/services/audio_engine.dart';
import 'package:vela/services/gemini_live_service.dart';
import 'package:vela/services/memory_backend.dart';
import 'package:vela/services/speech_synthesizer.dart';
import 'package:vela/state/vela_controller.dart';
import 'package:vela/theme/vela_theme.dart';
import 'package:vela/widgets/vela_onboarding_sheet.dart';
import 'package:vela/widgets/vela_sailboat_stage.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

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

class _TestMic implements AudioRecorder {
  bool allowed = false;
  bool active = false;
  final samples = StreamController<Uint8List>.broadcast();

  @override
  Future<bool> hasPermission({bool request = true}) async => allowed;

  @override
  Future<Stream<Uint8List>> startStream(RecordConfig config) async {
    active = true;
    return samples.stream;
  }

  @override
  Future<bool> isRecording() async => active;

  @override
  Future<String?> stop() async {
    active = false;
    return null;
  }

  @override
  Future<void> dispose() => samples.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CapturingPlayer extends _SilentPlayer {
  final chunks = <Uint8List>[];

  @override
  Future<void> enqueuePcm24k(dynamic data) async => chunks.add(data as Uint8List);
}

class _FakeSupportedSpeechSynthesizer implements VelaSpeechSynthesizer {
  @override
  bool get isSupported => true;

  @override
  bool get isSpeaking => false;

  @override
  void prime() {}

  @override
  Future<void> speak(
    String text, {
    required String voicePersona,
    double rate = 0.94,
    void Function()? onStart,
    void Function()? onComplete,
  }) async {
    onStart?.call();
    onComplete?.call();
  }

  @override
  Future<void> stop() async {}

  @override
  void dispose() {}
}

class _FakeWebSocketChannel implements WebSocketChannel {
  _FakeWebSocketChannel({this.onSend});

  final void Function(dynamic data, _FakeWebSocketChannel channel)? onSend;
  final StreamController<dynamic> _incoming =
      StreamController<dynamic>.broadcast();
  final List<dynamic> sentFrames = <dynamic>[];
  late final _FakeWebSocketSink _sink = _FakeWebSocketSink(sentFrames, (data) {
    onSend?.call(data, this);
  });

  void emitServerFrame(dynamic frame) {
    if (!_incoming.isClosed) {
      _incoming.add(frame);
    }
  }

  Future<void> simulateRemoteClose() async {
    if (!_incoming.isClosed) {
      await _incoming.close();
    }
  }

  @override
  Future<void> get ready => Future<void>.value();

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;

  @override
  String? get protocol => null;

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  WebSocketSink get sink => _sink;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWebSocketSink implements WebSocketSink {
  _FakeWebSocketSink(this._sent, this._onSend);

  final List<dynamic> _sent;
  final void Function(dynamic data) _onSend;
  final Completer<void> _done = Completer<void>();

  @override
  void add(dynamic data) {
    _sent.add(data);
    _onSend(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<dynamic> addStream(Stream<dynamic> stream) async {
    await for (final item in stream) {
      add(item);
    }
  }

  @override
  Future<dynamic> close([int? closeCode, String? closeReason]) async {
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<dynamic> get done => _done.future;
}

void main() {
  Future<void> pumpFrames(WidgetTester tester, {int count = 6}) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('first run walks through 3-step onboarding once, and skip never starts a call', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final c = VelaController(
      storage: InMemoryVelaStorage(),
      audioEngine: VelaAudioEngine(player: _SilentPlayer()),
    );
    addTearDown(c.dispose);
    await c.initialize();
    Future<void> launch() async {
      await tester.pumpWidget(VelaApp(controller: c, offerFirstRun: true));
      await pumpFrames(tester, count: 9);
    }
    await launch();
    expect(find.text('初次使用 Vela'), findsOneWidget);
    expect(find.text('STEP 1 / 3'), findsOneWidget);
    // Advance to Step 2 and Step 3, enter draft key, then tap skip.
    await tester.tap(find.byKey(const ValueKey('onboarding_goal_5')));
    await pumpFrames(tester);
    await tester.tap(find.byKey(const ValueKey('onboarding_next_btn')));
    await pumpFrames(tester);
    expect(find.text('STEP 2 / 3'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('onboarding_voice_Zephyr')));
    await pumpFrames(tester);
    await tester.tap(find.byKey(const ValueKey('onboarding_next_btn')));
    await pumpFrames(tester);
    expect(find.text('STEP 3 / 3'), findsOneWidget);
    expect(find.text('Gemini API Key'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('live_api_key')), 'discard-this-draft');
    await tester.tap(find.byKey(const ValueKey('onboarding_skip_btn')));
    await pumpFrames(tester);
    expect(c.isSessionActive, isFalse);
    expect(c.settings.apiKey, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await launch();
    expect(find.text('初次使用 Vela'), findsNothing);
    expect(find.text('开启语音'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('first run onboarding saves preferences, configures voice, and offers seed cleanup', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final c = VelaController(
      storage: InMemoryVelaStorage(),
      audioEngine: VelaAudioEngine(player: _SilentPlayer()),
    );
    addTearDown(c.dispose);
    await c.initialize();
    expect(c.hasSeedData, isTrue);

    await tester.pumpWidget(VelaApp(controller: c, offerFirstRun: true));
    await pumpFrames(tester, count: 9);

    await tester.tap(find.byKey(const ValueKey('onboarding_goal_5')));
    await tester.tap(find.byKey(const ValueKey('onboarding_next_btn')));
    await pumpFrames(tester);
    await tester.tap(find.byKey(const ValueKey('onboarding_voice_Kore')));
    await tester.tap(find.byKey(const ValueKey('onboarding_next_btn')));
    await pumpFrames(tester);
    await tester.enterText(find.byKey(const ValueKey('live_api_key')), 'AIzaSySyntheticOnboardingKey12345');
    await tester.tap(find.byKey(const ValueKey('onboarding_save_voice_btn')));
    await pumpFrames(tester);

    expect(c.isDemoMode, isFalse);
    expect(c.settings.floorMinutes, 5);
    expect(c.settings.voiceName, 'Kore');
    expect(find.text('Gemini Live 语音已就绪'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('seed_clear_confirm_btn')));
    await pumpFrames(tester);
    expect(c.hasSeedData, isFalse);
    expect(c.memories, isEmpty);
    expect(c.vocab, isEmpty);
    expect(c.episodes, isEmpty);
    expect(c.currentStreakDays, 0);
    expect(c.dailyProgress.where((d) => d.spokenSeconds > 0), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('first run onboarding try-demo button opens text mode without starting a live call', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final c = VelaController(
      storage: InMemoryVelaStorage(),
      audioEngine: VelaAudioEngine(player: _SilentPlayer()),
    );
    addTearDown(c.dispose);
    await c.initialize();

    await tester.pumpWidget(VelaApp(controller: c, offerFirstRun: true));
    await pumpFrames(tester, count: 9);

    await tester.tap(find.byKey(const ValueKey('onboarding_next_btn')));
    await pumpFrames(tester);
    await tester.tap(find.byKey(const ValueKey('onboarding_next_btn')));
    await pumpFrames(tester);
    await tester.tap(find.byKey(const ValueKey('onboarding_try_demo_btn')));
    await pumpFrames(tester);

    expect(c.isDemoMode, isTrue);
    expect(c.isSessionActive, isFalse);
    expect(c.isTextInputMode, isTrue);
    expect(find.byKey(const ValueKey('talk_composer_field')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('voice entry opens Live setup instead of an unrecorded demo call', (tester) async {
    final c = VelaController(
      storage: InMemoryVelaStorage(),
      audioEngine: VelaAudioEngine(player: _SilentPlayer()),
    );
    await c.initialize();
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: VelaTheme.dark(),
      home: Scaffold(body: TalkScreen(controller: c)),
    ));
    await pumpFrames(tester);
    await tester.tap(find.byKey(const ValueKey('talk_primary_cta')));
    await pumpFrames(tester);
    expect(c.isSessionActive, isFalse);
    expect(find.text('Gemini API Key'), findsOneWidget);
    final stage = find.byType(VelaSailboatStage, skipOffstage: false);
    expect(TickerMode.of(tester.element(stage)), isFalse);
    expect(find.text('设置语音'), findsWidgets);
    expect(find.text('测试文字接口'), findsNothing);
    expect(find.text('语音模型'), findsNothing);
    await tester.tap(find.text('主机与模型'));
    await pumpFrames(tester);
    expect(find.text('语音模型'), findsOneWidget);
    await tester.tap(find.text('主机与模型'));
    await pumpFrames(tester);
    expect(find.text('复盘与记忆模型'), findsNothing);
    final save = find.text('保存配置');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await pumpFrames(tester);
    expect(find.text('请输入 Gemini API 密钥'), findsOneWidget);
    expect(c.isDemoMode, isTrue);
    final field = find.byKey(const ValueKey('live_api_key'));
    await tester.ensureVisible(field);
    await tester.enterText(field, 'synthetic-test');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await pumpFrames(tester);
    expect(c.isDemoMode, isFalse);
    expect(c.isSessionActive, isFalse);
    expect(TickerMode.of(tester.element(stage)), isTrue);
    expect(find.text('开始说话'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('voice entry shows a denied mic, retries, and sends and plays audio', (tester) async {
    final recorder = _TestMic();
    final output = _CapturingPlayer();
    final socket = _FakeWebSocketChannel(onSend: (data, ch) {
      final message = jsonDecode(data as String);
      if (message['setup'] != null) {
        ch.emitServerFrame('{"setupComplete":{}}');
      } else if (message['realtimeInput'] != null) {
        ch.emitServerFrame('{"serverContent":{"modelTurn":{"parts":[{"inlineData":{"mimeType":"audio/pcm;rate=24000","data":"AQIDBA=="}}]},"turnComplete":true}}');
      }
    });
    final c = VelaController(
      storage: InMemoryVelaStorage(),
      audioEngine: VelaAudioEngine(player: output, recorder: recorder),
      liveService: GeminiLiveService(channelFactory: (_) => socket),
    );
    await c.initialize();
    await c.updateSettings(c.settings.copyWith(apiKey: 'synthetic-test', preferDemoMode: false));
    await tester.pumpWidget(MaterialApp(
      theme: VelaTheme.dark(),
      home: Scaffold(body: TalkScreen(controller: c)),
    ));
    await pumpFrames(tester);
    await tester.tap(find.byKey(const ValueKey('talk_primary_cta')));
    await pumpFrames(tester);
    expect(c.isTextInputMode, isTrue);
    expect(find.textContaining('麦克风权限'), findsOneWidget);
    expect(find.text('在听'), findsNothing);
    expect(recorder.active, isFalse);
    recorder.allowed = true;
    await tester.tap(find.text('重试麦克风'));
    await pumpFrames(tester);
    expect(c.isTextInputMode, isFalse);
    expect(recorder.active, isTrue);
    expect(find.textContaining('麦克风权限'), findsNothing);
    recorder.samples.add(Uint8List.fromList([1, 2, 3, 4]));
    await pumpFrames(tester);
    expect(socket.sentFrames.last, contains('audio/pcm;rate=16000'));
    expect(output.chunks.single, [1, 2, 3, 4]);
    recorder.samples.addError(StateError('lost recording device'));
    await pumpFrames(tester);
    expect(find.text('重试麦克风'), findsOneWidget);
    expect(c.isTextInputMode, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    c.dispose();
    await tester.pump(const Duration(seconds: 2));
  });

  test('muting and hanging up does not silence the next Live call', () async {
    final recorder = _TestMic()..allowed = true;
    final sockets = <_FakeWebSocketChannel>[];
    final c = VelaController(
      storage: InMemoryVelaStorage(),
      audioEngine: VelaAudioEngine(player: _SilentPlayer(), recorder: recorder),
      liveService: GeminiLiveService(channelFactory: (_) {
        final socket = _FakeWebSocketChannel(onSend: (data, ch) {
          if (jsonDecode(data as String)['setup'] != null) {
            ch.emitServerFrame('{"setupComplete":{}}');
          }
        });
        sockets.add(socket);
        return socket;
      }),
    );
    await c.initialize();
    addTearDown(c.dispose);
    await c.updateSettings(c.settings.copyWith(apiKey: 'synthetic-test', preferDemoMode: false));
    for (var call = 0; call < 2; call++) {
      await c.startSession();
      await Future<void>.delayed(Duration.zero);
      expect(recorder.active, isTrue);
      expect(c.isMicReady, isTrue);
      recorder.samples.add(Uint8List.fromList([1, 2, 3, 4]));
      await Future<void>.delayed(Duration.zero);
      expect(sockets[call].sentFrames.last, contains('audio/pcm;rate=16000'));
      c.toggleMute();
      final sent = sockets[call].sentFrames.length;
      recorder.samples.add(Uint8List.fromList([1, 2, 3, 4]));
      await Future<void>.delayed(Duration.zero);
      expect(sockets[call].sentFrames, hasLength(sent));
      await c.endSession().timeout(const Duration(seconds: 3));
      expect(recorder.active, isFalse);
    }
  });

  test(
    'GeminiLiveService clears stale resumption handle after repeated pre-setup failures and connects fresh',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final service = GeminiLiveService(
        connectionTimeout: const Duration(milliseconds: 500),
      );
      final seenHandles = <String?>[];
      final connections = <WebSocket>[];

      server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        connections.add(socket);
        await for (final frame in socket) {
          final decoded = jsonDecode(frame as String) as Map<String, dynamic>;
          final setup = decoded['setup'] as Map<String, dynamic>?;
          if (setup != null) {
            final resumption =
                setup['sessionResumption'] as Map<String, dynamic>?;
            final handle = resumption?['handle'] as String?;
            seenHandles.add(handle);
            if (handle == 'expired-handle') {
              // Simulate Gemini rejecting an expired session handle before setupComplete.
              await socket.close();
              return;
            }
            socket.add('{"setupComplete":{}}');
          }
        }
      });

      addTearDown(() async {
        await service.dispose();
        for (final s in connections) {
          await s.close();
        }
        await server.close(force: true);
      });

      final setupDone = service.events
          .firstWhere((e) => e is GeminiLiveSetupCompleteEvent);

      await service.connect(
        settings: AppSettings(
          apiKey: 'local-test',
          customHost: '127.0.0.1:${server.port}',
          useTls: false,
          enableSessionResumption: true,
        ),
        systemInstruction: 'Test',
        initialResumptionHandle: 'expired-handle',
      );

      await setupDone.timeout(const Duration(seconds: 8));
      expect(service.state, GeminiLiveConnectionState.connected);
      // Two failed tries with expired handle, then third try succeeds cleanly without handle.
      expect(seenHandles, ['expired-handle', 'expired-handle', null]);
    },
  );

  testWidgets(
    'TalkScreen hides Replay voice on NoopSpeechSynthesizer and shows it when supported',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // Default speech synthesizer on VM/IO is NoopSpeechSynthesizer (isSupported == false).
      final unsupportedController = VelaController(
        storage: InMemoryVelaStorage(),
        audioEngine: VelaAudioEngine(player: _SilentPlayer()),
      );
      await unsupportedController.initialize();

      await tester.pumpWidget(
        MaterialApp(
          theme: VelaTheme.dark(),
          home: Scaffold(body: TalkScreen(controller: unsupportedController)),
        ),
      );
      unawaited(
        unsupportedController.startSession(
          voiceEnabled: false,
          playGreeting: true,
        ),
      );
      await pumpFrames(tester, count: 20);

      expect(unsupportedController.supportsVoiceReplay, isFalse);
      expect(unsupportedController.currentTranscript, isNotEmpty);
      expect(find.bySemanticsLabel('Replay voice'), findsNothing);

      // With a supported synthesizer (Web), Replay voice button is shown.
      final supportedController = VelaController(
        storage: InMemoryVelaStorage(),
        audioEngine: VelaAudioEngine(player: _SilentPlayer()),
        speechSynthesizer: _FakeSupportedSpeechSynthesizer(),
      );
      await supportedController.initialize();

      await tester.pumpWidget(
        MaterialApp(
          theme: VelaTheme.dark(),
          home: Scaffold(body: TalkScreen(controller: supportedController)),
        ),
      );
      unawaited(
        supportedController.startSession(
          voiceEnabled: false,
          playGreeting: true,
        ),
      );
      await pumpFrames(tester, count: 20);

      expect(supportedController.supportsVoiceReplay, isTrue);
      expect(supportedController.currentTranscript, isNotEmpty);
      expect(find.bySemanticsLabel('Replay voice'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      unsupportedController.dispose();
      supportedController.dispose();
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets(
    'TalkScreen offers inline reconnect button when Live connection enters failed state and recovers cleanly',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final channels = <_FakeWebSocketChannel>[];
      final liveService = GeminiLiveService(
        connectionTimeout: const Duration(seconds: 2),
        channelFactory: (_) {
          final index = channels.length;
          final channel = _FakeWebSocketChannel(
            onSend: (data, ch) {
              final decoded =
                  jsonDecode(data as String) as Map<String, dynamic>;
              if (decoded.containsKey('setup')) {
                scheduleMicrotask(() {
                  ch.emitServerFrame('{"setupComplete":{}}');
                  if (index == 0) {
                    ch.emitServerFrame(
                      '{"serverContent":{"outputTranscription":{"text":"Good evening!"},"turnComplete":true}}',
                    );
                  }
                });
              }
            },
          );
          channels.add(channel);
          return channel;
        },
      );

      final controller = VelaController(
        storage: InMemoryVelaStorage(),
        audioEngine: VelaAudioEngine(player: _SilentPlayer()),
        liveService: liveService,
      );

      await controller.initialize();
      await controller.updateSettings(
        controller.settings.copyWith(
          apiKey: 'local-test',
          customHost: '127.0.0.1:8788',
          useTls: false,
          preferDemoMode: false,
          enableSessionResumption: false,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: VelaTheme.dark(),
          home: Scaffold(body: TalkScreen(controller: controller)),
        ),
      );
      await pumpFrames(tester);

      await controller.startSession(voiceEnabled: false, playGreeting: false);
      await pumpFrames(tester);

      expect(channels.length, 1);
      expect(find.text('Good evening!'), findsOneWidget);
      expect(controller.canReconnectLive, isFalse);

      // Drop the socket; because enableSessionResumption is false, it transitions immediately to failed.
      await channels.first.simulateRemoteClose();
      await pumpFrames(tester);

      expect(controller.canReconnectLive, isTrue);
      expect(find.text('重新连接'), findsOneWidget);

      // Tapping 重新连接 recovers the Live socket and clears the error banner without losing transcript.
      await tester.tap(find.text('重新连接'));
      await pumpFrames(tester);

      expect(channels.length, 2);
      expect(controller.canReconnectLive, isFalse);
      expect(controller.lastError, isNull);
      expect(find.text('重新连接'), findsNothing);
      expect(find.text('Good evening!'), findsOneWidget);

      // Blind listening toggle obscures assistant captions until tapped to reveal (Speak/Pi pattern).
      await tester.tap(find.byKey(const ValueKey<String>('caption_blind_toggle')));
      await pumpFrames(tester);
      expect(find.text('Good evening!'), findsNothing);
      expect(find.byKey(const ValueKey<String>('caption_blind_reveal')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('caption_blind_reveal')));
      await pumpFrames(tester);
      expect(find.text('Good evening!'), findsOneWidget);

      // Muting mic displays inline muted reminder pill above caption card (Claude pattern).
      controller.toggleMute();
      await pumpFrames(tester);
      expect(find.byKey(const ValueKey<String>('talk_mic_muted_banner')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('talk_mic_muted_banner')));
      await pumpFrames(tester);
      expect(controller.isMicMuted, isFalse);
      expect(find.byKey(const ValueKey<String>('talk_mic_muted_banner')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('demo text mode shows guided starters and triggers demo loop on tap', (tester) async {
    final c = VelaController(
      storage: InMemoryVelaStorage(),
      audioEngine: VelaAudioEngine(player: _SilentPlayer()),
    );
    await c.initialize();
    await c.setTextInputMode(true);

    await tester.pumpWidget(MaterialApp(
      theme: VelaTheme.dark(),
      home: Scaffold(body: TalkScreen(controller: c)),
    ));
    await pumpFrames(tester);

    expect(find.byKey(const ValueKey<String>('demo_guided_starter_tray')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('demo_guided_starter_0')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('demo_guided_starter_0')));
    await pumpFrames(tester, count: 10);

    expect(c.isSessionActive, isTrue);
    expect(c.currentTranscript.length, greaterThanOrEqualTo(2));
    expect(c.currentTranscript.first.text, contains('拖到最后'));
    expect(find.byKey(const ValueKey<String>('demo_guided_starter_tray')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    c.dispose();
    await tester.pump(const Duration(seconds: 2));
  });

  for (final noPlan in [false, true]) {
    testWidgets('connected hint uses the call plan (empty=$noPlan)', (tester) async {
      const shelf = ['anchor', 'budget', 'commute', 'sustain'];
      const plan = ['sustain', 'budget', 'commute'];
      final backend = MemoryBackend(
        baseUrl: 'http://localhost', token: 'fixture',
        client: MockClient((request) async {
          final isPlan = request.url.path.endsWith('/plan');
          final words = isPlan ? (noPlan ? const <String>[] : plan) : shelf;
          return http.Response(jsonEncode({
            'items': [for (final word in words)
              {'term': word, 'selected': true, 'created_at': '2026-12-10T12:00:00Z'}],
          }), 200);
        }),
      );
      final c = VelaController(
        storage: InMemoryVelaStorage(),
        memoryBackend: backend,
        audioEngine: VelaAudioEngine(player: _SilentPlayer(), recorder: _TestMic()..allowed = true),
        liveService: GeminiLiveService(channelFactory: (_) => _FakeWebSocketChannel(
          onSend: (data, socket) {
            if (jsonDecode(data as String)['setup'] != null) {
              socket.emitServerFrame('{"setupComplete":{}}');
            }
          },
        )),
      );
      addTearDown(c.dispose);
      await c.initialize();
      await c.updateSettings(c.settings.copyWith(apiKey: 'fixture', preferDemoMode: false));
      await tester.pumpWidget(MaterialApp(
        theme: VelaTheme.dark(), home: Scaffold(body: TalkScreen(controller: c)),
      ));
      await pumpFrames(tester);
      await tester.tap(find.byKey(const ValueKey('talk_primary_cta')));
      await pumpFrames(tester);
      expect(c.isMicReady, isTrue);
      expect(c.activeTodayVocab.first.word, 'anchor');
      expect(c.buildCurrentSystemInstruction().contains('sustain'), !noPlan);
      expect(find.text('anchor'), findsNothing);
      expect(find.text('sustain'), noPlan ? findsNothing : findsOneWidget);
      expect(find.byKey(const ValueKey('talk_connected_icebreaker')),
          noPlan ? findsNothing : findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('mic pre-prompt explains permission once, supports switching to text, and connects on allow', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final recorder = _TestMic()..allowed = true;
    final output = _CapturingPlayer();
    final channels = <_FakeWebSocketChannel>[];
    final c = VelaController(
      storage: InMemoryVelaStorage(),
      audioEngine: VelaAudioEngine(player: output, recorder: recorder),
      liveService: GeminiLiveService(channelFactory: (_) {
        late final _FakeWebSocketChannel ch;
        ch = _FakeWebSocketChannel(onSend: (data, channel) {
          final message = jsonDecode(data as String);
          if (message['setup'] != null) {
            channel.emitServerFrame('{"setupComplete":{}}');
          }
        });
        channels.add(ch);
        return ch;
      }),
    );
    await c.initialize();
    await c.updateSettings(c.settings.copyWith(apiKey: 'synthetic-test', preferDemoMode: false));

    await tester.pumpWidget(MaterialApp(
      theme: VelaTheme.dark(),
      home: Scaffold(
        body: TalkScreen(controller: c, offerMicPrePrompt: true),
      ),
    ));
    await pumpFrames(tester);

    // First tap shows pre-permission sheet; choosing text mode does not start call or mark seen.
    await tester.tap(find.byKey(const ValueKey<String>('talk_primary_cta')));
    await pumpFrames(tester);
    expect(find.byKey(const ValueKey<String>('mic_pre_prompt_sheet')), findsOneWidget);
    expect(c.isSessionActive, isFalse);

    await tester.tap(find.byKey(const ValueKey<String>('mic_pre_prompt_text')));
    await pumpFrames(tester);
    expect(c.isSessionActive, isFalse);
    expect(c.isTextInputMode, isTrue);
    expect(find.byKey(const ValueKey<String>('talk_composer_field')), findsOneWidget);

    // Switch back to voice dock and tap primary CTA again: pre-prompt appears again until allowed.
    await tester.tap(find.byKey(const ValueKey<String>('talk_exit_text_mode')));
    await pumpFrames(tester);
    await tester.tap(find.byKey(const ValueKey<String>('talk_primary_cta')));
    await pumpFrames(tester);
    expect(find.byKey(const ValueKey<String>('mic_pre_prompt_sheet')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('mic_pre_prompt_allow')));
    await pumpFrames(tester, count: 6);
    expect(c.isSessionActive, isTrue);
    expect(c.isMicReady, isTrue);

    // While connected with no turns yet and today vocab present, icebreaker card is visible.
    expect(find.byKey(const ValueKey<String>('talk_connected_icebreaker')), findsOneWidget);
    expect(find.textContaining(c.activeTodayVocab.first.word), findsWidgets);

    // Once an assistant transcript turn arrives, icebreaker card auto-hides.
    channels.first.emitServerFrame(
      '{"serverContent":{"outputTranscription":{"text":"Hey, how is your day going?"},"turnComplete":true}}',
    );
    await pumpFrames(tester);
    expect(find.byKey(const ValueKey<String>('talk_connected_icebreaker')), findsNothing);
    expect(find.text('Hey, how is your day going?'), findsOneWidget);

    // Persistence check: seen flag is saved, and a new launch does not re-show the pre-prompt.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('vela.micPrePrompt.seen'), isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    c.dispose();
    await tester.pump(const Duration(seconds: 2));

    final recorder2 = _TestMic()..allowed = true;
    final c2 = VelaController(
      storage: InMemoryVelaStorage(),
      audioEngine: VelaAudioEngine(player: _CapturingPlayer(), recorder: recorder2),
      liveService: GeminiLiveService(channelFactory: (_) => _FakeWebSocketChannel(
        onSend: (data, channel) {
          final message = jsonDecode(data as String);
          if (message['setup'] != null) {
            channel.emitServerFrame('{"setupComplete":{}}');
          }
        },
      )),
    );
    await c2.initialize();
    await c2.updateSettings(c2.settings.copyWith(apiKey: 'synthetic-test', preferDemoMode: false));

    await tester.pumpWidget(MaterialApp(
      theme: VelaTheme.dark(),
      home: Scaffold(
        body: TalkScreen(controller: c2, offerMicPrePrompt: true),
      ),
    ));
    await pumpFrames(tester);
    await tester.tap(find.byKey(const ValueKey<String>('talk_primary_cta')));
    await pumpFrames(tester, count: 6);
    expect(find.byKey(const ValueKey<String>('mic_pre_prompt_sheet')), findsNothing);
    expect(c2.isSessionActive, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    c2.dispose();
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets(
    'onboarding clipboard paste is explicit with >=44px targets, landscape sheets stay overflow-free, and demo tray yields to keyboard & empty vocab',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewInsets();
      });

      // 1. Step 3 never reads clipboard silently on entry; explicit paste button >= 44px fills key.
      tester.view.physicalSize = const Size(390, 844);
      var clipboardReads = 0;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') {
          clipboardReads += 1;
          return <String, dynamic>{'text': 'AIzaSyExplicitPasteKey1234567890'};
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

      final c = VelaController(
        restService: GeminiRestService(client: MockClient((_) async =>
            http.Response('{"candidates":[]}', 200))),
        storage: InMemoryVelaStorage(),
        audioEngine: VelaAudioEngine(player: _SilentPlayer()),
        clock: () => DateTime(2026, 12, 12, 20, 0),
      );
      addTearDown(c.dispose);
      await c.initialize();

      await tester.pumpWidget(VelaApp(controller: c, offerFirstRun: true));
      await pumpFrames(tester, count: 9);
      await tester.tap(find.byKey(const ValueKey<String>('onboarding_next_btn')));
      await pumpFrames(tester);
      await tester.tap(find.byKey(const ValueKey<String>('onboarding_next_btn')));
      await pumpFrames(tester);

      expect(clipboardReads, 0);
      expect(find.text('测试文字接口'), findsOneWidget);
      expect(
        tester.getRect(find.byKey(const ValueKey<String>('onboarding_copy_key_url'))).height,
        greaterThanOrEqualTo(44.0),
      );
      expect(
        tester.getRect(find.byKey(const ValueKey<String>('onboarding_paste_clipboard_key'))).height,
        greaterThanOrEqualTo(44.0),
      );

      await tester.tap(find.byKey(const ValueKey<String>('onboarding_paste_clipboard_key')));
      await pumpFrames(tester);
      expect(clipboardReads, 1);
      final keyField = tester.widget<TextField>(find.byKey(const ValueKey<String>('live_api_key')));
      expect(keyField.controller!.text, 'AIzaSyExplicitPasteKey1234567890');
      final probe = find.byKey(const ValueKey<String>('onboarding_test_key_btn'));
      await tester.ensureVisible(probe);
      await tester.tap(probe);
      await pumpFrames(tester);
      expect(find.textContaining('未生成有效文字'), findsOneWidget);
      expect(find.textContaining('文字生成正常'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      // 2. Landscape 844x390: mic_pre_prompt_sheet and showSeedClearPromptIfNeeded stay overflow-free.
      tester.view.physicalSize = const Size(844, 390);
      await c.updateSettings(c.settings.copyWith(apiKey: 'synthetic-test', preferDemoMode: false));
      await tester.pumpWidget(MaterialApp(
        theme: VelaTheme.dark(),
        home: Scaffold(body: TalkScreen(controller: c, offerMicPrePrompt: true)),
      ));
      await pumpFrames(tester);
      await tester.tap(find.byKey(const ValueKey<String>('talk_primary_cta')));
      await pumpFrames(tester);
      expect(find.byKey(const ValueKey<String>('mic_pre_prompt_sheet')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      await tester.pumpWidget(MaterialApp(
        theme: VelaTheme.dark(),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showSeedClearPromptIfNeeded(ctx, c),
              child: const Text('OpenSeedPrompt'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('OpenSeedPrompt'));
      await pumpFrames(tester);
      expect(find.byKey(const ValueKey<String>('seed_clear_confirm_btn')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      // 3. Demo starter tray hides when keyboard is open and updates badge when seed vocab is cleared.
      final cDemo = VelaController(
        storage: InMemoryVelaStorage(),
        audioEngine: VelaAudioEngine(player: _SilentPlayer()),
      );
      addTearDown(cDemo.dispose);
      await cDemo.initialize();
      await cDemo.clearSeedDataOnly();
      await cDemo.setTextInputMode(true);

      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpWidget(VelaApp(controller: cDemo));
      await pumpFrames(tester);
      expect(find.byKey(const ValueKey<String>('demo_guided_starter_tray')), findsOneWidget);
      expect(find.text('试着说一句，看看 Vela 怎么接话'), findsOneWidget);
      expect(find.text('触发 put off'), findsNothing);
      expect(find.text('命中词单'), findsNothing);
      expect(find.text('自然接话'), findsNothing);

      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await pumpFrames(tester);
      expect(find.byKey(const ValueKey<String>('demo_guided_starter_tray')), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
