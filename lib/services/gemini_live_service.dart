import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/vela_models.dart';

/// Factory signature allowing tests to inject mock WebSocket channels.
typedef WebSocketChannelFactory = WebSocketChannel Function(Uri uri);

/// Connection lifecycle states of [GeminiLiveService].
enum GeminiLiveConnectionState {
  disconnected,
  connecting,
  connected,
  reconnecting,
  failed,
}

/// Base class for all strongly typed events emitted by [GeminiLiveService].
sealed class GeminiLiveEvent {
  const GeminiLiveEvent();
}

final class GeminiLiveToolEvent extends GeminiLiveEvent {
  const GeminiLiveToolEvent(this.calls, this.cancelled);
  final List<Map<String, dynamic>> calls;
  final List<String> cancelled;
}

final class GeminiLiveConnectionEvent extends GeminiLiveEvent {
  const GeminiLiveConnectionEvent({
    required this.state,
    required this.reconnectCount,
    this.detail,
  });

  final GeminiLiveConnectionState state;
  final int reconnectCount;
  final String? detail;
}

final class GeminiLiveSetupCompleteEvent extends GeminiLiveEvent {
  const GeminiLiveSetupCompleteEvent();
}

final class GeminiLiveAudioChunkEvent extends GeminiLiveEvent {
  const GeminiLiveAudioChunkEvent({
    required this.pcmBytes,
    required this.mimeType,
  });

  final Uint8List pcmBytes;
  final String mimeType;
}

final class GeminiLiveTextPartEvent extends GeminiLiveEvent {
  const GeminiLiveTextPartEvent(this.text);

  final String text;
}

final class GeminiLiveInputTranscriptEvent extends GeminiLiveEvent {
  const GeminiLiveInputTranscriptEvent(this.text, {this.finished = false});

  final String text;
  final bool finished;
}

final class GeminiLiveOutputTranscriptEvent extends GeminiLiveEvent {
  const GeminiLiveOutputTranscriptEvent(this.text);

  final String text;
}

final class GeminiLiveTurnCompleteEvent extends GeminiLiveEvent {
  const GeminiLiveTurnCompleteEvent();
}

final class GeminiLiveInterruptedEvent extends GeminiLiveEvent {
  const GeminiLiveInterruptedEvent();
}

final class GeminiLiveSessionResumptionEvent extends GeminiLiveEvent {
  const GeminiLiveSessionResumptionEvent({
    required this.resumable,
    this.newHandle,
  });

  final String? newHandle;
  final bool resumable;
}

final class GeminiLiveGoAwayEvent extends GeminiLiveEvent {
  const GeminiLiveGoAwayEvent({this.timeLeft});

  final String? timeLeft;
}

final class GeminiLiveErrorEvent extends GeminiLiveEvent {
  const GeminiLiveErrorEvent(this.message);

  final String message;
}

/// Full-duplex Gemini Live API (`BidiGenerateContent`) WebSocket engine with:
/// - Top-level `contextWindowCompression.slidingWindow` for long sessions
/// - Top-level `sessionResumption` handle persistence & tracking
/// - Proactive seamless reconnect on `goAway` and exponential-backoff recovery
/// - Custom proxy host & TLS configuration support
class GeminiLiveService {
  GeminiLiveService({
    WebSocketChannelFactory? channelFactory,
    int maxReconnectAttempts = 5,
    this.connectionTimeout = const Duration(seconds: 15),
  }) : _channelFactory = channelFactory ?? WebSocketChannel.connect,
       _maxReconnectAttempts = maxReconnectAttempts;

  static const String _wsPath =
      '/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent';

  final WebSocketChannelFactory _channelFactory;
  final int _maxReconnectAttempts;
  final Duration connectionTimeout;

  final StreamController<GeminiLiveEvent> _eventController =
      StreamController<GeminiLiveEvent>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnectTimer;
  Timer? _setupTimer;

  AppSettings? _activeSettings;
  String? _activeSystemInstruction;
  String? _resumptionHandle;

  GeminiLiveConnectionState _state = GeminiLiveConnectionState.disconnected;
  bool _manualDisconnect = false;
  bool _setupComplete = false;
  bool _reconnectingFromGoAway = false;
  bool _checkpointReady = false;
  int _socketGeneration = 0;
  Future<Map<String, dynamic>> Function(String)? _recall;
  FutureOr<Map<String, dynamic>> Function(String)? _workingContext;
  Future<String?> Function()? _clarifyName;
  Future<Map<String, dynamic>> Function()? _wordingHint;
  final _pendingTools = <String, Object>{};
  int _reconnectAttempt = 0;
  int _reconnectCount = 0;
  int _resumptionFailures = 0;
  bool _attemptedWithResumptionHandle = false;

  Stream<GeminiLiveEvent> get events => _eventController.stream;
  GeminiLiveConnectionState get state => _state;
  bool get isSetupComplete => _setupComplete;
  int get reconnectCount => _reconnectCount;
  String? get resumptionHandle => _resumptionHandle;

  /// Builds the exact WebSocket URI honoring custom proxy host, port, and TLS.
  static Uri buildWebSocketUri(AppSettings settings) {
    return settings.geminiOrigin(webSocket: true).replace(
      path: _wsPath,
      queryParameters: <String, String>{'key': settings.apiKey.trim()},
    );
  }

  /// Builds the Gemini Live `BidiGenerateContent` first-frame setup JSON.
  ///
  /// Both `contextWindowCompression` and `sessionResumption` are placed at the
  /// top level of `setup` (strictly sibling to `model` and `generationConfig`).
  static Map<String, dynamic> buildSetupPayload({
    required AppSettings settings,
    required String systemInstruction,
    String? sessionResumptionHandle,
    bool memoryTools = false,
    bool workingMemoryTool = false,
    bool wordingTool = false,
  }) {
    final rawModel = settings.liveModel.trim().isEmpty
        ? AppSettings.defaultLiveModel
        : settings.liveModel.trim();
    final modelPath = rawModel.startsWith('models/')
        ? rawModel
        : 'models/$rawModel';

    final setup = <String, dynamic>{
      'model': modelPath,
      'generationConfig': <String, dynamic>{
        'responseModalities': <String>['AUDIO'],
        'speechConfig': <String, dynamic>{
          'voiceConfig': <String, dynamic>{
            'prebuiltVoiceConfig': <String, dynamic>{
              'voiceName': settings.voiceName,
            },
          },
        },
      },
      'systemInstruction': <String, dynamic>{
        'parts': <Map<String, dynamic>>[
          <String, dynamic>{'text': systemInstruction},
        ],
      },
      'inputAudioTranscription': <String, dynamic>{},
      'outputAudioTranscription': <String, dynamic>{},
    };

    if (memoryTools || workingMemoryTool || wordingTool) {
      setup['tools'] = [
        {'functionDeclarations': [
          if (wordingTool)
          {'name': 'borrow_english_phrase', 'description': 'Suggest a short English expression when the learner asks for wording in this turn, including a request made entirely in Chinese.',
           'parameters': {'type': 'OBJECT', 'properties': <String, dynamic>{}}},
          if (memoryTools)
          {'name': 'clarify_memory_name', 'description': 'Ask the speaker to resolve an ambiguous name correction, or continue the current clarification after their reply. Return the message verbatim.',
           'parameters': {'type':'OBJECT','properties':<String,dynamic>{}}},
          if (memoryTools)
          {'name': 'recall_memory', 'description': 'Look up personal facts or a recap of the last completed session.',
           'parameters': {'type': 'OBJECT', 'properties': {'question': {'type': 'STRING'}}, 'required': ['question']}},
          if (workingMemoryTool)
          {'name': 'recall_session_context', 'description': 'Look up recent turns and relevant earlier excerpts from this same ongoing call.',
           'parameters': {'type': 'OBJECT', 'properties': {'question': {'type': 'STRING'}}, 'required': ['question']}}
        ]}
      ];
    }
    if (settings.enableContextCompression) {
      setup['contextWindowCompression'] = <String, dynamic>{
        'slidingWindow': <String, dynamic>{},
      };
    }

    if (settings.enableSessionResumption) {
      final handle = sessionResumptionHandle?.trim();
      setup['sessionResumption'] = (handle != null && handle.isNotEmpty)
          ? <String, dynamic>{'handle': handle}
          : <String, dynamic>{};
    }

    return <String, dynamic>{'setup': setup};
  }

  /// Parses an incoming raw WebSocket frame (String or UTF-8 bytes) into
  /// zero or more strongly typed [GeminiLiveEvent]s.
  static List<GeminiLiveEvent> parseServerMessage(dynamic raw) {
    final results = <GeminiLiveEvent>[];
    String jsonText;
    if (raw is String) {
      jsonText = raw;
    } else if (raw is List<int>) {
      jsonText = utf8.decode(raw, allowMalformed: true);
    } else {
      return results;
    }

    if (jsonText.trim().isEmpty) return results;

    final dynamic decoded;
    try {
      decoded = jsonDecode(jsonText);
    } on FormatException {
      results.add(const GeminiLiveErrorEvent('Invalid JSON in Live API frame.'));
      return results;
    }

    if (decoded is! Map<String, dynamic>) {
      return results;
    }

    if (decoded.containsKey('setupComplete')) {
      results.add(const GeminiLiveSetupCompleteEvent());
    }
    final tool = decoded['toolCall'];
    final cancel = decoded['toolCallCancellation'];
    if (tool is Map || cancel is Map) {
      final calls = tool is Map ? tool['functionCalls'] : null;
      final ids = cancel is Map ? cancel['ids'] : null;
      results.add(GeminiLiveToolEvent(
        calls is List ? calls.whereType<Map<String, dynamic>>().toList() : [],
        ids is List ? ids.whereType<String>().toList() : [],
      ));
    }

    final resumption = decoded['sessionResumptionUpdate'];
    if (resumption is Map<String, dynamic>) {
      final newHandle = resumption['newHandle']?.toString();
      final resumable = resumption['resumable'] == true;
      results.add(
        GeminiLiveSessionResumptionEvent(
          newHandle: (newHandle != null && newHandle.isNotEmpty)
              ? newHandle
              : null,
          resumable: resumable,
        ),
      );
    }

    final goAway = decoded['goAway'];
    if (goAway is Map<String, dynamic>) {
      results.add(
        GeminiLiveGoAwayEvent(timeLeft: goAway['timeLeft']?.toString()),
      );
    }

    final serverContent = decoded['serverContent'];
    if (serverContent is Map<String, dynamic>) {
      if (serverContent['interrupted'] == true) {
        results.add(const GeminiLiveInterruptedEvent());
      }

      final inputTranscript = serverContent['inputTranscription'];
      if (inputTranscript is Map<String, dynamic>) {
        final text = inputTranscript['text']?.toString() ?? '';
        final finished = inputTranscript['finished'] == true;
        if (text.isNotEmpty || finished) {
          results.add(GeminiLiveInputTranscriptEvent(text, finished: finished));
        }
      }

      final outputTranscript = serverContent['outputTranscription'];
      if (outputTranscript is Map<String, dynamic>) {
        final rawText = outputTranscript['text']?.toString() ?? '';
        final text = rawText
            .replaceAll(
              RegExp(r'</?(?:b|i|em|strong|u|mark|span)\b[^>]*>', caseSensitive: false),
              '',
            )
            .replaceAllMapped(RegExp(r'\*\*([^*\n]+)\*\*'), (m) => m[1]!)
            .replaceAllMapped(RegExp(r'`([^`\n]+)`'), (m) => m[1]!);
        if (text.isNotEmpty) {
          results.add(GeminiLiveOutputTranscriptEvent(text));
        }
      }

      final modelTurn = serverContent['modelTurn'];
      if (modelTurn is Map<String, dynamic>) {
        final parts = modelTurn['parts'];
        if (parts is List) {
          for (final rawPart in parts) {
            if (rawPart is! Map<String, dynamic>) continue;
            if (rawPart['thought'] == true) continue;

            final inlineData = rawPart['inlineData'];
            if (inlineData is Map<String, dynamic>) {
              final mimeType = inlineData['mimeType']?.toString() ?? '';
              final b64 = inlineData['data']?.toString() ?? '';
              if (b64.isNotEmpty && mimeType.startsWith('audio/')) {
                try {
                  final bytes = base64Decode(b64);
                  results.add(
                    GeminiLiveAudioChunkEvent(
                      pcmBytes: Uint8List.fromList(bytes),
                      mimeType: mimeType,
                    ),
                  );
                } catch (_) {
                  // Ignore malformed audio chunk cleanly.
                }
              }
            }

            final text = rawPart['text']?.toString() ?? '';
            if (text.isNotEmpty) {
              results.add(GeminiLiveTextPartEvent(text));
            }
          }
        }
      }

      if (serverContent['turnComplete'] == true) {
        results.add(const GeminiLiveTurnCompleteEvent());
      }
    }

    final errorObj = decoded['error'];
    if (errorObj is Map<String, dynamic>) {
      // Provider messages can quote the request. Only expose the status code.
      final code = errorObj['code'];
      final detail = switch (code) {
        401 || 403 => ' Check the API key and project access.',
        404 => ' Check the configured Live model.',
        429 => ' Check the project quota.',
        _ => '',
      };
      results.add(GeminiLiveErrorEvent(
        code is int && code >= 100 && code <= 599
            ? 'Gemini Live request failed ($code).$detail'
            : 'Gemini Live request failed.',
      ));
    }

    return results;
  }

  /// Opens a Gemini Live WebSocket session and sends the initial setup frame.
  Future<void> connect({
    required AppSettings settings,
    required String systemInstruction,
    String? initialResumptionHandle,
    Future<Map<String, dynamic>> Function(String)? recall,
    FutureOr<Map<String, dynamic>> Function(String)? workingContext,
    Future<String?> Function()? clarifyName,
    Future<Map<String, dynamic>> Function()? wordingHint,
  }) async {
    _recall = recall;
    _workingContext = workingContext;
    _clarifyName = clarifyName;
    _wordingHint = wordingHint;
    _manualDisconnect = false;
    _reconnectTimer?.cancel();
    _reconnectAttempt = 0;
    _reconnectCount = 0;
    _resumptionFailures = 0;
    _attemptedWithResumptionHandle = false;
    _activeSettings = settings;
    _activeSystemInstruction = systemInstruction;
    _resumptionHandle = initialResumptionHandle;

    await _openSocket(isReconnect: false);
  }

  /// Manually retries the Live WebSocket after automatic reconnects hit [GeminiLiveConnectionState.failed].
  Future<void> reconnect({bool dropResumptionHandle = false}) async {
    if (_activeSettings == null || _activeSystemInstruction == null) return;
    _manualDisconnect = false;
    _reconnectTimer?.cancel();
    _reconnectAttempt = 0;
    _resumptionFailures = 0;
    if (dropResumptionHandle ||
        (_state == GeminiLiveConnectionState.failed && !_setupComplete)) {
      _resumptionHandle = null;
    }
    _reconnectCount += 1;
    await _openSocket(isReconnect: true);
  }

  /// Maps deterministic server close frames to safe, actionable non-retryable
  /// messages without echoing raw provider text.
  static String? terminalCloseMessage(
    int? closeCode,
    String? closeReason, {
    required bool setupComplete,
  }) {
    final lower = (closeReason ?? '').toLowerCase();
    if (lower.contains('prepayment') ||
        lower.contains('credits are depleted') ||
        lower.contains('billing') ||
        lower.contains('quota')) {
      return 'Gemini Live 额度或预付余额不足，请前往 AI Studio 检查账单或切换免费项目。';
    }
    if (!setupComplete && closeCode == 1007) {
      return 'Gemini Live 初始化参数被服务端拒绝（1007），请检查模型与语音配置。';
    }
    if (!setupComplete &&
        (closeCode == 1008 ||
            lower.contains('api key') ||
            lower.contains('permission') ||
            lower.contains('not found') ||
            lower.contains('not supported'))) {
      final codeLabel = closeCode != null ? '（$closeCode）' : '';
      return 'Gemini Live 鉴权或模型不可用$codeLabel，请检查 API Key、项目权限与模型名称。';
    }
    return null;
  }

  Future<void> _openSocket({required bool isReconnect}) async {
    final generation = ++_socketGeneration;
    final settings = _activeSettings;
    final systemInstruction = _activeSystemInstruction;
    if (settings == null || systemInstruction == null) return;

    await _closeSocketOnly();
    if (_manualDisconnect || generation != _socketGeneration) return;
    _setupComplete = false;
    _reconnectingFromGoAway = false;
    _checkpointReady = false;

    _setState(
      isReconnect
          ? GeminiLiveConnectionState.reconnecting
          : GeminiLiveConnectionState.connecting,
      detail: isReconnect
          ? 'Resuming continuous session (#$_reconnectCount)...'
          : 'Opening Gemini Live WebSocket...',
    );

    try {
      final uri = buildWebSocketUri(settings);
      final channel = _channelFactory(uri);
      _channel = channel;

      // Wait for socket handshake readiness if supported by platform channel.
      await channel.ready.timeout(connectionTimeout);
      if (_manualDisconnect || generation != _socketGeneration) return;

      _subscription = channel.stream.listen(
        (frame) {
          if (generation == _socketGeneration) _handleIncomingFrame(frame);
        },
        onError: (Object _) {
          if (generation != _socketGeneration) return;
          _emit(const GeminiLiveErrorEvent('Live WebSocket transport failed.'));
          _transportEnded('WebSocket transport error');
        },
        onDone: () {
          if (generation != _socketGeneration) return;
          final terminal = terminalCloseMessage(
            channel.closeCode,
            channel.closeReason,
            setupComplete: _setupComplete,
          );
          if (terminal != null) {
            _failImmediately(terminal);
            return;
          }
          _transportEnded('Connection closed by remote server');
        },
        cancelOnError: false,
      );

      final activeHandle = settings.enableSessionResumption
          ? _resumptionHandle
          : null;
      _attemptedWithResumptionHandle =
          activeHandle != null && activeHandle.trim().isNotEmpty;
      final setupPayload = buildSetupPayload(
        settings: settings,
        systemInstruction: systemInstruction,
        memoryTools: _recall != null,
        workingMemoryTool: _workingContext != null,
        wordingTool: _wordingHint != null,
        sessionResumptionHandle: activeHandle,
      );
      _setupTimer = Timer(connectionTimeout, () {
        if (generation == _socketGeneration) _transportEnded('Live setup timed out');
      });
      channel.sink.add(jsonEncode(setupPayload));
    } on TimeoutException {
      if (generation == _socketGeneration) _transportEnded('WebSocket handshake timed out');
    } catch (_) {
      if (_manualDisconnect || generation != _socketGeneration) return;
      _emit(const GeminiLiveErrorEvent('Failed to connect to Gemini Live.'));
      _transportEnded('Handshake failed');
    }
  }

  void _handleIncomingFrame(dynamic raw) {
    final parsedEvents = parseServerMessage(raw);
    // A checkpoint only covers the turn known when it was issued. Retain its
    // handle for a forced reconnect, but wait for a newer one on a graceful
    // handoff. A resumption update in this same frame can mark it ready again.
    if (_checkpointReady && parsedEvents.any((event) =>
        event is GeminiLiveInputTranscriptEvent ||
        event is GeminiLiveOutputTranscriptEvent ||
        event is GeminiLiveAudioChunkEvent ||
        event is GeminiLiveTextPartEvent ||
        event is GeminiLiveToolEvent ||
        event is GeminiLiveInterruptedEvent)) {
      _checkpointReady = false;
    }
    for (final event in parsedEvents) {
      if (event is GeminiLiveToolEvent) {
        for (final id in event.cancelled) {
          _pendingTools.remove(id);
        }
        for (final call in event.calls) {
          unawaited(_answerTool(call));
        }
        continue;
      }
      if (event is GeminiLiveSetupCompleteEvent) {
        _setupTimer?.cancel();
        _setupComplete = true;
        _reconnectAttempt = 0;
        _resumptionFailures = 0;
        _attemptedWithResumptionHandle = false;
        _setState(
          GeminiLiveConnectionState.connected,
          detail: _reconnectCount > 0
              ? 'Live connection ready after reconnect'
              : 'Live audio session ready',
        );
      } else if (event is GeminiLiveSessionResumptionEvent) {
        _checkpointReady = event.resumable && event.newHandle != null;
        if (_checkpointReady) {
          _resumptionHandle = event.newHandle;
          _resumptionFailures = 0;
          if (_reconnectingFromGoAway) _handoffWhenReady();
        }
      } else if (event is GeminiLiveGoAwayEvent) {
        _emit(event);
        _triggerGoAwayReconnect(event.timeLeft);
        continue;
      }
      _emit(event);
    }
  }

  Future<void> _answerTool(Map<String, dynamic> call) async {
    final id = call['id'];
    final name = call['name'];
    final channel = _channel;
    if (id is! String || name is! String || channel == null || _pendingTools.containsKey(id)) return;
    final marker = Object();
    _pendingTools[id] = marker;
    Map<String, dynamic> result = {'status': 'unavailable'};
    try {
      final args = call['args'];
      if (name == 'borrow_english_phrase' && _wordingHint != null) {
        result = await _wordingHint!();
      } else if (name == 'clarify_memory_name' && _clarifyName != null) {
        result = {'message':await _clarifyName!()};
      } else if (name == 'recall_memory' && args is Map && args['question'] is String && _recall != null) {
        result = await _recall!(args['question'] as String);
      } else if (name == 'recall_session_context' && args is Map && args['question'] is String && _workingContext != null) {
        result = await _workingContext!(args['question'] as String);
      }
    } catch (_) {
      // An unavailable personal backend must not interrupt the voice session.
    }
    if (!identical(_pendingTools[id], marker)) return;
    _pendingTools.remove(id);
    if (_channel != channel || _manualDisconnect) return;
    try {
      _checkpointReady = false;
      channel.sink.add(jsonEncode({'toolResponse': {'functionResponses': [
        {'id': id, 'name': name, 'response': result}
      ]}}));
    } catch (_) {
      // A closed socket is recovered by the regular reconnect path.
    }
  }

  void _triggerGoAwayReconnect(String? timeLeft) {
    if (_manualDisconnect || _reconnectingFromGoAway) return;
    _reconnectingFromGoAway = true;
    _reconnectCount += 1;
    _setState(
      GeminiLiveConnectionState.reconnecting,
      detail: 'GoAway received (${timeLeft ?? 'soon'}). Waiting for a resumable turn.',
    );
    _reconnectTimer?.cancel();
    final duration = RegExp(r'^(\d+(?:\.\d+)?)s$').firstMatch(timeLeft ?? '');
    final seconds = double.tryParse(duration?.group(1) ?? '') ?? 1;
    final waitMs = (seconds.clamp(0, 86400) * 1000 - 250).clamp(0, 86400000).toInt();
    _reconnectTimer = Timer(Duration(milliseconds: waitMs), _handoff);
    if (_checkpointReady) _handoffWhenReady();
  }

  void _handoffWhenReady() {
    scheduleMicrotask(() {
      if (_checkpointReady) _handoff();
    });
  }

  void _handoff() {
    if (_manualDisconnect || !_reconnectingFromGoAway) return;
    _reconnectingFromGoAway = false;
    _setupComplete = false;
    _reconnectTimer?.cancel();
    unawaited(_openSocket(isReconnect: true));
  }

  void _failImmediately(String message) {
    if (_manualDisconnect) return;
    _socketGeneration++;
    _setupComplete = false;
    _reconnectingFromGoAway = false;
    _attemptedWithResumptionHandle = false;
    _reconnectTimer?.cancel();
    unawaited(_closeSocketOnly());
    _emit(GeminiLiveErrorEvent(message));
    _setState(GeminiLiveConnectionState.failed, detail: message);
  }

  void _transportEnded(String reason) {
    if (_manualDisconnect) return;
    final failedBeforeSetup = !_setupComplete;
    _socketGeneration++;
    _setupComplete = false;
    if (failedBeforeSetup &&
        _attemptedWithResumptionHandle &&
        _resumptionHandle != null) {
      _resumptionFailures += 1;
      if (_resumptionFailures >= 2) {
        // Clear a repeatedly rejected/expired handle so subsequent reconnects can open a fresh session.
        _resumptionHandle = null;
        _resumptionFailures = 0;
      }
    }
    _attemptedWithResumptionHandle = false;
    unawaited(_closeSocketOnly());
    if (_reconnectingFromGoAway) {
      _handoff();
    } else if (_reconnectTimer?.isActive != true) {
      _scheduleReconnect(reason: reason);
    }
  }

  void _scheduleReconnect({required String reason}) {
    if (_manualDisconnect) return;
    final settings = _activeSettings;
    if (settings == null || !settings.enableSessionResumption) {
      _setState(GeminiLiveConnectionState.failed, detail: reason);
      return;
    }

    if (_reconnectAttempt >= _maxReconnectAttempts) {
      _setState(
        GeminiLiveConnectionState.failed,
        detail: 'Reconnect limit reached after $_maxReconnectAttempts attempts.',
      );
      return;
    }

    _reconnectAttempt += 1;
    _reconnectCount += 1;
    final delaySeconds = switch (_reconnectAttempt) {
      1 => 1,
      2 => 2,
      3 => 4,
      4 => 8,
      _ => 12,
    };

    _setState(
      GeminiLiveConnectionState.reconnecting,
      detail: '$reason — retrying in ${delaySeconds}s (#$_reconnectCount)',
    );

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: delaySeconds), () {
      if (!_manualDisconnect) {
        _openSocket(isReconnect: true);
      }
    });
  }

  /// Streams a 16kHz little-endian PCM16 microphone audio chunk to Gemini Live.
  void sendAudioChunk(Uint8List pcm16k) {
    if (pcm16k.isEmpty || _channel == null || !_setupComplete) return;
    if (_checkpointReady && pcm16k.any((byte) => byte != 0)) {
      _checkpointReady = false;
    }
    final frame = <String, dynamic>{
      'realtimeInput': <String, dynamic>{
        'audio': <String, dynamic>{
          'mimeType': 'audio/pcm;rate=16000',
          'data': base64Encode(pcm16k),
        },
      },
    };
    try {
      _channel!.sink.add(jsonEncode(frame));
    } catch (_) {
      _emit(const GeminiLiveErrorEvent('Failed to send audio to Gemini Live.'));
    }
  }

  /// Sends a text turn inside an active Live session (`clientContent`).
  void sendTextTurn(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _channel == null || !_setupComplete) return;
    _checkpointReady = false;
    final frame = <String, dynamic>{
      'clientContent': <String, dynamic>{
        'turns': <Map<String, dynamic>>[
          <String, dynamic>{
            'role': 'user',
            'parts': <Map<String, dynamic>>[
              <String, dynamic>{'text': trimmed},
            ],
          },
        ],
        'turnComplete': true,
      },
    };
    try {
      _channel!.sink.add(jsonEncode(frame));
    } catch (_) {
      _emit(const GeminiLiveErrorEvent('Failed to send text to Gemini Live.'));
    }
  }

  /// Gracefully closes the Live session without triggering auto-reconnect.
  Future<void> disconnect() async {
    _manualDisconnect = true;
    _setupComplete = false;
    final generation = ++_socketGeneration;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _closeSocketOnly();
    if (generation != _socketGeneration) return;
    _setState(GeminiLiveConnectionState.disconnected);
  }

  Future<void> _closeSocketOnly() async {
    _setupTimer?.cancel();
    _setupTimer = null;
    _pendingTools.clear();
    final sub = _subscription;
    _subscription = null;
    final ch = _channel;
    _channel = null;
    try {
      // An unresponsive peer must not keep a hang-up or a retry waiting for
      // the close handshake. Both operations only refer to the retired socket.
      await Future.wait<void>([
        if (sub != null) sub.cancel(),
        if (ch != null) ch.sink.close().then<void>((_) {}),
      ]).timeout(const Duration(seconds: 1));
    } catch (_) {
      // Ignore already-closed sink.
    }
  }

  void _setState(GeminiLiveConnectionState next, {String? detail}) {
    _state = next;
    _emit(
      GeminiLiveConnectionEvent(
        state: next,
        reconnectCount: _reconnectCount,
        detail: detail,
      ),
    );
  }

  void _emit(GeminiLiveEvent event) {
    if (!_eventController.isClosed) {
      _eventController.add(event);
    }
  }

  Future<void> dispose() async {
    await disconnect();
    await _eventController.close();
  }
}
