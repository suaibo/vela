import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:vela/services/gemini_live_service.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

const toolName = 'clarify_memory_name';
typedef ProbeUtterance = ({String text, Uint8List audio});

String words(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'[\s.!?,，。！？、]+'), '');

// Observe the same frames on the loopback and Google connections. Only the
// synthetic cue phase is scored. The URI, PCM and captions are never logged.
class CueTrace {
  bool active = false;
  int turns = 0;
  int calls = 0;
  final _pending = <String>{};
  final _answered = <String>{};
  bool nonSilent = false;
  bool audioAfterReply = false;
  String textAfterReply = '';
  bool get paired => _answered.isNotEmpty;
  List<String> anchors = const ['Marta', 'Nina'];

  void begin(List<String> expected) {
    active = true;
    anchors = expected;
    calls = 0;
    nonSilent = audioAfterReply = false;
    textAfterReply = '';
    _pending.clear();
    _answered.clear();
  }

  void received(dynamic frame) {
    for (final event in GeminiLiveService.parseServerMessage(frame)) {
      if (event is GeminiLiveTurnCompleteEvent) turns++;
      if (!active) continue;
      if (event is GeminiLiveToolEvent) {
        for (final id in event.cancelled) {
          _pending.remove(id);
          _answered.remove(id);
        }
        for (final call in event.calls) {
          final id = call['id'];
          if (call['name'] == toolName && id is String && id.isNotEmpty) {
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
      final message = reply['response']?['message'];
      if (reply['name'] == toolName &&
          _pending.remove(reply['id']) &&
          message is String &&
          anchors.every(message.contains)) {
        _answered.add(reply['id'] as String);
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
        for (final chunk in frame['realtimeInput']['mediaChunks']) {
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
