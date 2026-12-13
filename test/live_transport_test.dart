import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/services/gemini_live_service.dart';

void main() {
  for (final stall in ['upgrade', 'setup']) {
    for (final cancel in [false, true]) {
      test('Live $stall stall during recovery, manual stop = $cancel', () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        const deadline = Duration(milliseconds: 400);
        final service = GeminiLiveService(connectionTimeout: deadline);
        final setupEvents = <GeminiLiveSetupCompleteEvent>[];
        final lateCaptions = <String>[];
        final events = service.events.listen((event) {
          if (event is GeminiLiveSetupCompleteEvent) setupEvents.add(event);
          if (event is GeminiLiveOutputTranscriptEvent) {
            lateCaptions.add(event.text);
          }
        });
        final connections = <WebSocket>[];
        final setups = <Map>[];
        final blocked = Completer<void>();
        final release = Completer<void>();
        final continued = Completer<String>();
        var requests = 0;
        server.listen((request) async {
          final index = requests++;
          try {
            if (index == 1 && stall == 'upgrade') {
              blocked.complete();
              await release.future;
            }
            final socket = await WebSocketTransformer.upgrade(request);
            connections.add(socket);
            await for (final frame in socket) {
              final value = jsonDecode(frame as String) as Map;
              if (value['setup'] case final Map setup) {
                setups.add(setup);
                if (index == 1 && stall == 'setup') {
                  blocked.complete();
                  await release.future;
                }
                socket.add('{"setupComplete":{}}');
                if (index == 1) {
                  socket.add(
                    '{"serverContent":{"outputTranscription":{"text":"retired peer"}}}',
                  );
                }
                if (index == 0) {
                  socket.add(
                    '{"sessionResumptionUpdate":{"resumable":true,"newHandle":"after-lantern"}}',
                  );
                }
              } else if (index == 2 &&
                  value['clientContent'] != null &&
                  !continued.isCompleted) {
                continued.complete(
                  value['clientContent']['turns'][0]['parts'][0]['text']
                      as String,
                );
              }
            }
          } on IOException {
            // The retired connection may already be closed when the peer is released.
          } on StateError {
            // Closing a socket while the peer waits is part of the scenario.
          }
        });
        addTearDown(() async {
          if (!release.isCompleted) release.complete();
          await server.close(force: true);
          for (final socket in connections) {
            await socket.close();
          }
          await service.dispose();
          await events.cancel();
        });
        final settings = AppSettings(
          apiKey: 'local-test',
          customHost: '127.0.0.1:${server.port}',
          useTls: false,
        );
        final checkpoint = service.events.firstWhere(
          (e) => e is GeminiLiveSessionResumptionEvent,
        );
        await service.connect(settings: settings, systemInstruction: 'Test');
        await checkpoint.timeout(const Duration(seconds: 4));
        await connections.first.close();
        await blocked.future.timeout(const Duration(seconds: 4));
        if (cancel) {
          // Let a timeout and its backoff elapse after a real user hang-up.
          final stopped = service.disconnect();
          release.complete();
          await stopped.timeout(const Duration(seconds: 3));
          await Future<void>.delayed(const Duration(milliseconds: 1550));
          expect(service.state, GeminiLiveConnectionState.disconnected);
          expect(requests, 2);
        } else {
          await service.events
              .firstWhere((e) => e is GeminiLiveSetupCompleteEvent)
              .timeout(const Duration(seconds: 5));
          expect(requests, 3);
          expect(setups.last['sessionResumption']['handle'], 'after-lantern');
          release.complete();
          service.sendTextTurn('继续聊灯塔。');
          expect(
            await continued.future.timeout(const Duration(seconds: 2)),
            '继续聊灯塔。',
          );
          await Future<void>.delayed(deadline * 2);
          expect(service.state, GeminiLiveConnectionState.connected);
          expect(requests, 3);
        }
        expect(setupEvents.length, cancel ? 1 : 2);
        expect(lateCaptions, isEmpty);
      });
    }
  }

  test('Live fails immediately on prepayment-depleted close without retry loop or raw echo', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final service = GeminiLiveService(maxReconnectAttempts: 3);
    final errors = <String>[];
    final states = <GeminiLiveConnectionEvent>[];
    final sub = service.events.listen((event) {
      if (event is GeminiLiveErrorEvent) errors.add(event.message);
      if (event is GeminiLiveConnectionEvent) states.add(event);
    });
    var connections = 0;
    server.listen((request) async {
      connections++;
      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((_) {
        socket.close(
          1011,
          'Your prepayment credits are depleted. secret-marker-xyz',
        );
      });
    });
    addTearDown(() async {
      await sub.cancel();
      await service.dispose();
      await server.close(force: true);
    });
    final settings = AppSettings(
      apiKey: 'local-test',
      customHost: '127.0.0.1:${server.port}',
      useTls: false,
    );
    await service.connect(settings: settings, systemInstruction: 'Test');
    final failed = await service.events
        .firstWhere(
          (e) =>
              e is GeminiLiveConnectionEvent &&
              e.state == GeminiLiveConnectionState.failed,
        )
        .timeout(const Duration(seconds: 3)) as GeminiLiveConnectionEvent;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(connections, 1);
    expect(failed.detail, contains('预付余额'));
    expect(failed.detail, isNot(contains('secret-marker-xyz')));
    expect(errors, isNotEmpty);
    expect(errors.first, contains('预付余额'));
    expect(errors.first, isNot(contains('secret-marker-xyz')));
    expect(
      states.where((s) => s.state == GeminiLiveConnectionState.reconnecting),
      isEmpty,
    );
  });

  test('Live still retries on generic 1011 close without billing keywords', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final service = GeminiLiveService(maxReconnectAttempts: 2);
    var connections = 0;
    server.listen((request) async {
      final index = connections++;
      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((_) {
        if (index == 0) {
          socket.close(1011, 'Internal error encountered.');
        } else {
          socket.add('{"setupComplete":{}}');
        }
      });
    });
    addTearDown(() async {
      await service.dispose();
      await server.close(force: true);
    });
    final settings = AppSettings(
      apiKey: 'local-test',
      customHost: '127.0.0.1:${server.port}',
      useTls: false,
    );
    await service.connect(settings: settings, systemInstruction: 'Test');
    await service.events
        .firstWhere((e) => e is GeminiLiveSetupCompleteEvent)
        .timeout(const Duration(seconds: 4));
    expect(connections, 2);
  });

  test('sendAudioChunk emits realtimeInput.audio payload compatible with 2.5/3.x/4 Live', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final service = GeminiLiveService(maxReconnectAttempts: 0);
    final received = Completer<Map<String, dynamic>>();
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((raw) {
        final frame = jsonDecode(raw as String) as Map<String, dynamic>;
        if (frame.containsKey('setup')) {
          socket.add('{"setupComplete":{}}');
        } else if (frame.containsKey('realtimeInput') && !received.isCompleted) {
          received.complete(frame);
        }
      });
    });
    addTearDown(() async {
      await service.dispose();
      await server.close(force: true);
    });
    await service.connect(
      settings: AppSettings(
        apiKey: 'local-test',
        customHost: '127.0.0.1:${server.port}',
        useTls: false,
      ),
      systemInstruction: 'Test',
    );
    await service.events
        .firstWhere((e) => e is GeminiLiveSetupCompleteEvent)
        .timeout(const Duration(seconds: 3));
    service.sendAudioChunk(Uint8List.fromList([1, 2, 3, 4]));
    final frame = await received.future.timeout(const Duration(seconds: 3));
    final audio = frame['realtimeInput']['audio'] as Map<String, dynamic>;
    expect(audio['mimeType'], 'audio/pcm;rate=16000');
    expect(base64Decode(audio['data'] as String), [1, 2, 3, 4]);
    expect(frame['realtimeInput'].containsKey('mediaChunks'), isFalse);
  });
}
