import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/vela_models.dart';

class MemoryBackend {
  MemoryBackend({
    this.baseUrl = const String.fromEnvironment('VELA_MEMORY_URL'),
    this.token = const String.fromEnvironment('VELA_MEMORY_TOKEN'),
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String baseUrl;
  final String token;
  final http.Client _client;
  bool get enabled => baseUrl.isNotEmpty && token.isNotEmpty;

  Future<Map<String, dynamic>> _request(
    String method,
    String path,
    Map<String, dynamic> data,
    Duration timeout,
  ) async {
    final uri = Uri.parse(baseUrl).resolve(path);
    if (uri.scheme != 'https' &&
        !(uri.scheme == 'http' &&
            {'127.0.0.1', 'localhost', '::1'}.contains(uri.host))) {
      throw StateError('Use loopback HTTP or an HTTPS memory backend.');
    }
    final request = http.Request(method, uri)
      ..followRedirects = false
      ..headers.addAll({
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      })
      ..bodyBytes = utf8.encode(jsonEncode(data));
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(timeout);
    if (response.statusCode != 200) {
      throw StateError('Memory request failed (HTTP ${response.statusCode})');
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> recall(String question) async {
    final result = await _request('POST', '/v1/recall', {
      'question': question,
    }, const Duration(seconds: 4));
    if (utf8.encode(jsonEncode(result)).length <= 4096) return result;
    // Never split a two-hop proof or truncate a value into a different fact.
    return {'status': 'unavailable', 'evidence': <dynamic>[]};
  }

  String _timestamp(DateTime time) {
    if (time.isUtc) return time.toIso8601String();
    final offset = time.timeZoneOffset.inMinutes;
    final hours = (offset.abs() ~/ 60).toString().padLeft(2, '0');
    final minutes = (offset.abs() % 60).toString().padLeft(2, '0');
    return '${time.toIso8601String()}${offset < 0 ? '-' : '+'}$hours:$minutes';
  }

  Future<int> finish(
    String session,
    List<TranscriptTurn> turns,
    Iterable<String> terms,
  ) async {
    final body = <String, dynamic>{
      'turns': [
        for (final turn in turns)
          if (turn.text.trim().isNotEmpty)
            {
              'role': turn.isUser ? 'user' : 'assistant',
              'text': turn.text,
              'at': _timestamp(turn.timestamp),
            },
      ],
      'practice_terms': terms
          .where((s) => s.isNotEmpty && s.length <= 100)
          .take(200)
          .toList(),
    };
    for (var attempt = 0; ; attempt++) {
      try {
        final result = await _request(
          'PUT',
          '/v1/sessions/$session',
          body,
          const Duration(minutes: 10),
        );
        return result['saved'] as int;
      } on http.ClientException {
        if (attempt > 0) rethrow;
      }
    }
  }

  void close() => _client.close();
}
