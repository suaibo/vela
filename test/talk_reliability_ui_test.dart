import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/screens/talk_screen.dart';
import 'package:vela/services/audio_engine.dart';
import 'package:vela/services/gemini_live_service.dart';
import 'package:vela/services/speech_synthesizer.dart';
import 'package:vela/state/vela_controller.dart';
import 'package:vela/theme/vela_theme.dart';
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
}
