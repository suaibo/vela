import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../models/vela_models.dart';
import 'prompt_builder.dart';
import 'working_context.dart';

/// REST client for Gemini `generateContent` supporting custom proxy hosts,
/// TLS toggle, real latency diagnostics, quiet text chat, structured memory
/// extraction, Native Polish generation, and instant "How do you say…?" lookup.
class GeminiRestService {
  GeminiRestService({http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;
  final Uuid _uuid = const Uuid();

  /// Builds the REST `generateContent` endpoint honoring custom host/port/TLS.
  static Uri buildGenerateContentUri(AppSettings settings, {String? model}) {
    final scheme = settings.useTls ? 'https' : 'http';
    final selectedModel = (model ?? settings.restModel).trim();
    final cleanModel = selectedModel.startsWith('models/')
        ? selectedModel.substring('models/'.length)
        : (selectedModel.isEmpty
              ? AppSettings.defaultRestModel
              : selectedModel);

    const invalidEndpoint = GeminiRestException('请检查反代域名、端口和模型名称。');
    if (settings.normalizedHost.contains(RegExp(r'[@?#%\s\\]')) ||
        !RegExp(r'^[A-Za-z0-9._/-]+$').hasMatch(cleanModel)) {
      throw invalidEndpoint;
    }
    try {
      return Uri(
        scheme: scheme,
        host: settings.hostName,
        port: settings.hostPort,
        path: '/v1beta/models/$cleanModel:generateContent',
        queryParameters: <String, String>{'key': settings.apiKey.trim()},
      );
    } on FormatException {
      throw invalidEndpoint;
    }
  }

  /// Probes live connectivity & API key validity and returns measured latency.
  Future<ConnectionTestResult> testConnection(AppSettings settings) async {
    final Uri uri;
    try {
      uri = buildGenerateContentUri(settings);
    } on GeminiRestException catch (error) {
      return ConnectionTestResult(
        ok: false,
        latencyMs: 0,
        message: error.message,
        endpoint: '',
      );
    }
    final sanitizedEndpoint = uri.toString().split('?').first;
    if (settings.apiKey.trim().isEmpty) {
      return ConnectionTestResult(
        ok: false,
        latencyMs: 0,
        message: '尚未填写 Gemini API Key。当前可先在 Studio Demo 模式体验完整功能。',
        endpoint: sanitizedEndpoint,
      );
    }

    final stopwatch = Stopwatch()..start();

    try {
      final (status, _) = await _request(uri, <String, dynamic>{
        'contents': <Map<String, dynamic>>[
          <String, dynamic>{
            'role': 'user',
            'parts': <Map<String, dynamic>>[
              <String, dynamic>{'text': 'Reply with OK.'},
            ],
          },
        ],
        'generationConfig': <String, dynamic>{
          'maxOutputTokens': 8,
          'temperature': 0.0,
        },
      }, const Duration(seconds: 12));

      stopwatch.stop();
      final latency = stopwatch.elapsedMilliseconds;

      return ConnectionTestResult(
        ok: true,
        latencyMs: latency,
        statusCode: status,
        message: '连接成功 · 模型 ${settings.restModel} 响应正常 (${latency}ms)',
        endpoint: sanitizedEndpoint,
      );
    } on GeminiRestException catch (error) {
      stopwatch.stop();
      return ConnectionTestResult(
        ok: false,
        latencyMs: stopwatch.elapsedMilliseconds,
        message: error.message,
        statusCode: error.statusCode,
        endpoint: sanitizedEndpoint,
      );
    }
  }

  /// Add a one-turn completion example only when the speaker explicitly asks
  /// for a missing fragment. It must not prime the next ordinary chat turn.
  static String policyForTextTurn(String policy, String text) {
    final gap = RegExp(r'…|\.\.\.|借(?:我)?半句|\b(?:I|we) (?:kept|need to|had to|should)\s*[\u3400-\u9fff]', caseSensitive: false);
    if (!gap.hasMatch(text)) return policy;
    final request = RegExp(
      r"怎么(?:说|接)|how (?:do|can) I say|what['’]s the English for|借(?:我)?半句",
      caseSensitive: false,
    );
    final reported = RegExp(
      r'问(?:过|我|了)|不用|不需要|别人问|他问|她问|\b(?:asked|asks|said|says|no need)\b',
      caseSensitive: false,
    );
    final ownWords = text.replaceAll(RegExp(r'''“[^”]*”|"[^"]*"|「[^」]*」'''), ' ');
    for (final clause in ownWords.split(RegExp(r'[。！？!?;；]|\bbut\b|但是|不过', caseSensitive: false))) {
      final cue = request.firstMatch(clause);
      if (cue == null || !gap.hasMatch(clause) ||
          reported.hasMatch(clause.substring(0, cue.start))) {
        continue;
      }
      return '$policy\nThe speaker is borrowing just enough English to finish their thought. '
          'Reply in their place with the missing fragment ONLY. No lead-in or explanation.\n'
          'User: I kept… 拖着没去，怎么说？\nVela: Putting it off?\n'
          'User: I need to… 权衡利弊，用英语怎么说？\nVela: Weigh the pros and cons?\n'
          'User: I had to… 等一等，用英语怎么接？\nVela: Wait a moment?';
    }
    return policy;
  }

  /// Sends a multi-turn text chat request for quiet environments.
  Future<String> sendTextChat({
    required AppSettings settings,
    required String systemInstruction,
    required List<TranscriptTurn> history,
    required String userMessage,
    Map<String, dynamic>? personalMemory,
  }) async {
    final window = WorkingContext.select(history, userMessage);
    final contents = <Map<String, dynamic>>[];
    for (final turn in window['recent'] as List<Map<String, String>>) {
      contents.add(<String, dynamic>{
        'role': turn['role'],
        'parts': <Map<String, dynamic>>[
          <String, dynamic>{'text': turn['text']},
        ],
      });
    }
    contents.add(<String, dynamic>{
      'role': 'user',
      'parts': <Map<String, dynamic>>[
        if ((window['earlier'] as List).isNotEmpty || personalMemory != null)
          {'text': jsonEncode({'earlier_excerpts': window['earlier'], 'personal_memory': personalMemory})},
        <String, dynamic>{'text': userMessage.trim()},
      ],
    });

    final text = await _generateText(
      settings: settings,
      payload: <String, dynamic>{
        'system_instruction': <String, dynamic>{
          'parts': <Map<String, dynamic>>[
            <String, dynamic>{'text': policyForTextTurn(systemInstruction, userMessage)},
          ],
        },
        'contents': contents,
        'generationConfig': <String, dynamic>{
          'temperature': 0.85,
          'maxOutputTokens': 260,
        },
      },
    );
    return text.trim();
  }

  /// Extracts structured durable long-term [MemoryItem]s from a transcript.
  Future<List<MemoryItem>> extractMemories({
    required AppSettings settings,
    required List<TranscriptTurn> transcript,
    List<MemoryItem> existingMemories = const <MemoryItem>[],
    String? sourceEpisodeId,
  }) async {
    if (transcript.isEmpty) return const <MemoryItem>[];

    final prompt = PromptBuilder.buildMemoryExtractionPrompt(
      transcript,
      existingMemories: existingMemories,
    );

    final rawText = await _generateText(
      settings: settings,
      payload: <String, dynamic>{
        'contents': <Map<String, dynamic>>[
          <String, dynamic>{
            'role': 'user',
            'parts': <Map<String, dynamic>>[
              <String, dynamic>{'text': prompt},
            ],
          },
        ],
        'generationConfig': <String, dynamic>{
          'temperature': 0.2,
          'responseMimeType': 'application/json',
        },
      },
    );

    final decoded = _decodeJsonPayload(rawText);
    if (decoded is! List) return const <MemoryItem>[];

    final now = DateTime.now();
    final extracted = <MemoryItem>[];
    for (final entry in decoded) {
      if (entry is! Map) continue;
      final map = Map<String, dynamic>.from(entry);
      final title = (map['title'] ?? '').toString().trim();
      final content = (map['content'] ?? '').toString().trim();
      if (title.isEmpty || content.isEmpty) continue;

      extracted.add(
        MemoryItem(
          id: 'mem_${_uuid.v4()}',
          title: title,
          content: content,
          category: MemoryCategory.fromName(map['category']?.toString()),
          pinned: map['pinned'] == true,
          createdAt: now,
          updatedAt: now,
          sourceEpisodeId: sourceEpisodeId,
        ),
      );
    }
    return extracted;
  }

  /// Distills 1–3 [NativePolishCard] upgrades from user turns in a session.
  Future<List<NativePolishCard>> generateNativePolish({
    required AppSettings settings,
    required List<TranscriptTurn> transcript,
  }) async {
    final eligible = transcript.where((turn) => turn.isUser &&
        turn.text.trim().isNotEmpty && utf8.encode(turn.text).length <= 512).toList();
    if (eligible.isEmpty) return const <NativePolishCard>[];
    // Spread the eight complete quotes over the call, including its endpoints.
    final examples = eligible.length <= 8 ? eligible : [
      for (var i = 0; i < 8; i++) eligible[i * (eligible.length - 1) ~/ 7],
    ];

    final prompt = PromptBuilder.buildNativePolishPrompt(examples);
    final rawText = await _generateText(
      settings: settings,
      payload: <String, dynamic>{
        'contents': <Map<String, dynamic>>[
          <String, dynamic>{
            'role': 'user',
            'parts': <Map<String, dynamic>>[
              <String, dynamic>{'text': prompt},
            ],
          },
        ],
        'generationConfig': <String, dynamic>{
          'temperature': 0.35,
          'responseMimeType': 'application/json',
        },
      },
    );

    final decoded = _decodeJsonPayload(rawText);
    if (decoded is! List) return const <NativePolishCard>[];

    final now = DateTime.now();
    final cards = <NativePolishCard>[];
    for (final entry in decoded.take(3)) {
      if (entry is! Map) continue;
      final map = Map<String, dynamic>.from(entry);
      final youSaid = (map['youSaid'] ?? '').toString().trim();
      final nativeWay = (map['nativeWay'] ?? '').toString().trim();
      final whyBetter = (map['whyBetter'] ?? '').toString().trim();
      if (youSaid.isEmpty || nativeWay.isEmpty ||
          !examples.any((e) => e.text.contains(youSaid))) {
        continue;
      }

      cards.add(
        NativePolishCard(
          id: 'polish_${_uuid.v4()}',
          youSaid: youSaid,
          nativeWay: nativeWay,
          whyBetter: whyBetter.isEmpty ? '更符合母语者日常口语节奏与搭配。' : whyBetter,
          saved: false,
          createdAt: now,
        ),
      );
    }
    return cards;
  }

  /// Instant bilingual bridge: "这句地道英文怎么说？"
  Future<HowDoYouSayResult> howDoYouSay({
    required String chinesePhrase,
    required AppSettings settings,
  }) async {
    final trimmed = chinesePhrase.trim();
    final prompt = PromptBuilder.buildHowDoYouSayPrompt(trimmed);

    final rawText = await _generateText(
      settings: settings,
      payload: <String, dynamic>{
        'contents': <Map<String, dynamic>>[
          <String, dynamic>{
            'role': 'user',
            'parts': <Map<String, dynamic>>[
              <String, dynamic>{'text': prompt},
            ],
          },
        ],
        'generationConfig': <String, dynamic>{
          'temperature': 0.4,
          'responseMimeType': 'application/json',
        },
      },
    );

    final decoded = _decodeJsonPayload(rawText);
    if (decoded is Map) {
      final map = Map<String, dynamic>.from(decoded);
      final casual = (map['casualOption'] ?? '').toString().trim();
      final polished = (map['polishedOption'] ?? '').toString().trim();
      final tip = (map['nuanceTip'] ?? '').toString().trim();
      if (casual.isNotEmpty) {
        return HowDoYouSayResult(
          chineseInput: trimmed,
          casualOption: casual,
          polishedOption: polished.isEmpty ? casual : polished,
          nuanceTip: tip.isEmpty ? '前者更适合轻松日常聊天，后者表达更有画面感。' : tip,
          sourceIsDemo: false,
        );
      }
    }

    return HowDoYouSayResult(
      chineseInput: trimmed,
      casualOption: rawText.trim(),
      polishedOption: rawText.trim(),
      nuanceTip: '由 Gemini 实时生成，可直接脱口而出。',
      sourceIsDemo: false,
    );
  }

  Future<String> _generateText({
    required AppSettings settings,
    required Map<String, dynamic> payload,
  }) async {
    final uri = buildGenerateContentUri(settings);
    final (_, decoded) = await _request(
      uri,
      payload,
      const Duration(seconds: 25),
    );

    final candidates = decoded['candidates'];
    if (candidates is List && candidates.isNotEmpty) {
      final first = candidates.first;
      if (first is Map<String, dynamic>) {
        final content = first['content'];
        if (content is Map<String, dynamic>) {
          final parts = content['parts'];
          if (parts is List) {
            final buffer = StringBuffer();
            for (final part in parts) {
              if (part is Map<String, dynamic>) {
                final text = part['text']?.toString();
                if (text != null) buffer.write(text);
              }
            }
            return buffer.toString();
          }
        }
      }
    }

    return '';
  }

  static dynamic _decodeJsonPayload(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned.replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '');
      cleaned = cleaned.replaceFirst(RegExp(r'\s*```$'), '');
    }
    cleaned = cleaned.trim();
    if (cleaned.isEmpty) return null;

    try {
      return jsonDecode(cleaned);
    } catch (_) {
      final arrayStart = cleaned.indexOf('[');
      final arrayEnd = cleaned.lastIndexOf(']');
      if (arrayStart >= 0 && arrayEnd > arrayStart) {
        try {
          return jsonDecode(cleaned.substring(arrayStart, arrayEnd + 1));
        } catch (_) {}
      }
      final objStart = cleaned.indexOf('{');
      final objEnd = cleaned.lastIndexOf('}');
      if (objStart >= 0 && objEnd > objStart) {
        try {
          return jsonDecode(cleaned.substring(objStart, objEnd + 1));
        } catch (_) {}
      }
      return null;
    }
  }

  Future<(int, Map<String, dynamic>)> _request(
    Uri uri,
    Map<String, dynamic> payload,
    Duration timeout,
  ) async {
    final body = jsonEncode(payload);
    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const GeminiRestException('请求超时，请稍后重试。');
    } on Exception {
      throw const GeminiRestException('网络请求失败，请检查域名、TLS 开关或网络代理。');
    }
    final status = response.statusCode;
    if (status < 200 || status >= 300) {
      final hint = switch (status) {
        400 => '请检查模型及请求参数',
        401 || 403 => '请检查 API Key 与项目权限',
        404 => '请检查模型名称与反代路径',
        429 => '请检查配额或稍后重试',
        >= 500 => '服务暂时不可用，请稍后重试',
        _ => '请检查服务配置',
      };
      throw GeminiRestException('HTTP $status，$hint。', statusCode: status);
    }
    // A proxy error page can contain the original request even with HTTP 200.
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic> &&
          (decoded['candidates'] is List || decoded['promptFeedback'] is Map)) {
        return (status, decoded);
      }
    } on FormatException {
      // FormatException can quote the original response.
    }
    throw GeminiRestException('服务响应格式异常，请检查反代路径或稍后重试。', statusCode: status);
  }

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }
}

class GeminiRestException implements Exception {
  const GeminiRestException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}
