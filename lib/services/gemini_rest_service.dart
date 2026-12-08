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
        : (selectedModel.isEmpty ? AppSettings.defaultRestModel : selectedModel);

    return Uri(
      scheme: scheme,
      host: settings.hostName,
      port: settings.hostPort,
      path: '/v1beta/models/$cleanModel:generateContent',
      queryParameters: <String, String>{'key': settings.apiKey.trim()},
    );
  }

  /// Probes live connectivity & API key validity and returns measured latency.
  Future<ConnectionTestResult> testConnection(AppSettings settings) async {
    final sanitizedEndpoint =
        '${settings.useTls ? 'https' : 'http'}://${settings.normalizedHost}/v1beta/models/${settings.restModel}:generateContent';

    if (settings.apiKey.trim().isEmpty) {
      return ConnectionTestResult(
        ok: false,
        latencyMs: 0,
        message: '尚未填写 Gemini API Key。当前可先在 Studio Demo 模式体验完整功能。',
        endpoint: sanitizedEndpoint,
      );
    }

    final uri = buildGenerateContentUri(settings);
    final stopwatch = Stopwatch()..start();

    try {
      final response = await _client
          .post(
            uri,
            headers: const <String, String>{
              'Content-Type': 'application/json',
            },
            body: jsonEncode(<String, dynamic>{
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
            }),
          )
          .timeout(const Duration(seconds: 12));

      stopwatch.stop();
      final latency = stopwatch.elapsedMilliseconds;

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return ConnectionTestResult(
          ok: true,
          latencyMs: latency,
          statusCode: response.statusCode,
          message: '连接成功 · 模型 ${settings.restModel} 响应正常 (${latency}ms)',
          endpoint: sanitizedEndpoint,
        );
      }

      final apiError = _extractErrorMessage(response.body);
      final diagnostic = switch (response.statusCode) {
        400 => '请求参数被拒绝 (400): $apiError',
        401 || 403 => 'API Key 无效或无权限 (${response.statusCode}): $apiError',
        404 => '模型名称或反代路径未找到 (404): $apiError',
        429 => '触发速率限制 (429)，请稍后再试: $apiError',
        _ => '服务端返回 HTTP ${response.statusCode}: $apiError',
      };

      return ConnectionTestResult(
        ok: false,
        latencyMs: latency,
        statusCode: response.statusCode,
        message: diagnostic,
        endpoint: sanitizedEndpoint,
      );
    } on TimeoutException {
      stopwatch.stop();
      return ConnectionTestResult(
        ok: false,
        latencyMs: stopwatch.elapsedMilliseconds,
        message: '连接超时（>12s）。若在国内网络环境，请在上方配置自定义反代域名或开启代理。',
        endpoint: sanitizedEndpoint,
      );
    } catch (e) {
      stopwatch.stop();
      return ConnectionTestResult(
        ok: false,
        latencyMs: stopwatch.elapsedMilliseconds,
        message: '网络请求失败：$e（请检查域名、TLS 开关或网络代理）',
        endpoint: sanitizedEndpoint,
      );
    }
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
            <String, dynamic>{'text': systemInstruction},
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
    final response = await _client
        .post(
          uri,
          headers: const <String, String>{'Content-Type': 'application/json'},
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 25));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = _extractErrorMessage(response.body);
      throw GeminiRestException(
        'Gemini REST error (${response.statusCode}): $detail',
        statusCode: response.statusCode,
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const GeminiRestException('Unexpected empty response from Gemini.');
    }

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

  static String _extractErrorMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is Map<String, dynamic> && err['message'] != null) {
          return err['message'].toString();
        }
      }
    } catch (_) {
      // Fall back to truncated raw body.
    }
    return body.length > 160 ? '${body.substring(0, 160)}...' : body;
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
