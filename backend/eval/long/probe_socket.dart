import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:vela/services/audio_engine.dart';
import 'package:vela/services/gemini_live_service.dart';
import 'package:vela/services/prompt_builder.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

const toolName = 'clarify_memory_name';
typedef ProbeUtterance = ({String text, Uint8List audio});

class ProbePlayer implements VelaPcmPlayer {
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

String words(String text) => PromptBuilder.normalizeZh(text)
    .toLowerCase()
    .replaceAll(RegExp(r'[\s.!?,，。！？、]+'), '');

// Observe the same frames on the loopback and Google connections. Only the
// synthetic cue phase is scored. The URI, PCM and captions are never logged.
class CueTrace {
  CueTrace({this.functionName = toolName, this.valueField = 'message'});
  final String functionName;
  final String valueField;
  bool active = false;
  int turns = 0;
  int calls = 0;
  final _pending = <String>{};
  String? _replyId;
  String? returnedValue;
  bool nonSilent = false;
  bool audioAfterReply = false;
  String textAfterReply = '';
  bool get paired => _replyId != null;
  List<String> anchors = const ['Marta', 'Nina'];

  void begin(List<String> expected) {
    active = true;
    anchors = expected;
    calls = 0;
    nonSilent = false;
    _pending.clear();
    _trackReply(null, null);
  }

  void _trackReply(String? id, String? value) {
    _replyId = id;
    returnedValue = value;
    audioAfterReply = false;
    textAfterReply = '';
  }

  void received(dynamic frame) {
    for (final event in GeminiLiveService.parseServerMessage(frame)) {
      if (event is GeminiLiveTurnCompleteEvent) turns++;
      if (!active) continue;
      if (event is GeminiLiveToolEvent) {
        for (final id in event.cancelled) {
          _pending.remove(id);
          if (id == _replyId) _trackReply(null, null);
        }
        for (final call in event.calls) {
          final id = call['id'];
          if (call['name'] == functionName && id is String && id.isNotEmpty) {
            _pending.add(id);
            calls++;
          }
        }
      } else if (event is GeminiLiveAudioChunkEvent &&
          event.pcmBytes.any((byte) => byte != 0)) {
        nonSilent = true;
        audioAfterReply |= paired;
      } else if (paired && event is GeminiLiveOutputTranscriptEvent) {
        textAfterReply = event.text.startsWith(textAfterReply)
            ? event.text
            : textAfterReply + event.text;
      }
    }
  }

  void sent(dynamic frame) {
    if (!active) return;
    final value = jsonDecode(frame as String);
    for (final reply
        in value['toolResponse']?['functionResponses'] ?? const []) {
      final message = reply['response']?[valueField];
      if (reply['name'] == functionName &&
          _pending.remove(reply['id']) &&
          message is String &&
          message.trim().isNotEmpty &&
          anchors.every(message.contains)) {
        _trackReply(reply['id'] as String, message);
      }
    }
  }
}

class ObservedSocket implements WebSocketChannel {
  ObservedSocket(this.inner, this.trace);
  final WebSocketChannel inner;
  final CueTrace trace;
  @override
  Future<void> get ready => inner.ready;
  @override
  int? get closeCode => inner.closeCode;
  @override
  String? get closeReason => inner.closeReason;
  @override
  late final Stream<dynamic> stream = inner.stream.map((frame) {
    trace.received(frame);
    return frame;
  });
  @override
  late final WebSocketSink sink = _ObservedSink(inner.sink, trace);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ObservedSink implements WebSocketSink {
  _ObservedSink(this.inner, this.trace);
  final WebSocketSink inner;
  final CueTrace trace;
  @override
  void add(dynamic frame) {
    inner.add(frame);
    trace.sent(frame);
  }

  @override
  Future<dynamic> close([int? closeCode, String? reason]) =>
      inner.close(closeCode, reason);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// The replay peer checks the actual outgoing bytes before producing any
// transcription or tool call. It supplies no evidence for Google's own behavior.
Future<HttpServer> replayPeer(
  String scenario,
  List<ProbeUtterance> utterances, {
  required String nameQuestion,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.transform(WebSocketTransformer()).listen((socket) {
    final audio = BytesBuilder();
    var step = 0;
    void send(Map<String, dynamic> frame) => socket.add(jsonEncode(frame));
    void answer(String text) {
      send({
        'serverContent': {
          'modelTurn': {
            'parts': [
              {
                'inlineData': {
                  'mimeType': 'audio/pcm;rate=24000',
                  'data': base64Encode(scenario == 'silent' ? [0, 0] : [16, 0]),
                },
              },
            ],
          },
          'outputTranscription': {'text': text},
          'turnComplete': true,
        },
      });
    }

    socket.listen((raw) {
      final frame = jsonDecode(raw as String);
      if (frame.containsKey('setup')) {
        send({'setupComplete': {}});
      } else if (frame.containsKey('clientContent')) {
        answer('Tell me more.');
      } else if (frame.containsKey('realtimeInput')) {
        final input = frame['realtimeInput'] as Map;
        final chunks = input['audio'] != null
            ? [input['audio']]
            : (input['mediaChunks'] as List? ?? const []);
        for (final chunk in chunks) {
          if (chunk['mimeType'] != 'audio/pcm;rate=16000') {
            throw StateError('Unexpected cue format');
          }
          audio.add(base64Decode(chunk['data'] as String));
        }
        final utterance = utterances[step];
        if (audio.length < utterance.audio.length) return;
        if (!listEquals(audio.takeBytes(), utterance.audio)) {
          throw StateError('PCM differs from the fixture');
        }
        step++;
        send({
          'serverContent': {
            'inputTranscription': {'text': utterance.text, 'finished': true},
          },
        });
        if (scenario == 'guess') {
          answer('Did you mean Marta or Nina?');
        } else {
          send({
            'toolCall': {
              'functionCalls': [
                {'id': 'name-$step', 'name': toolName, 'args': {}},
              ],
            },
          });
        }
      } else if (frame.containsKey('toolResponse')) {
        final reply = frame['toolResponse']['functionResponses'].single;
        if (reply['id'] != 'name-$step' || reply['name'] != toolName) {
          throw StateError('Unexpected tool response');
        }
        if (scenario == 'other-question') {
          answer('Do Marta and Nina speak French?');
        } else if (step == 2 && utterances.length == 3) {
          answer(nameQuestion);
        } else {
          answer(reply['response']['message'] ?? '');
        }
      }
    });
  });
  return server;
}
