import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/vela_models.dart';

class _MemoryHttpError extends StateError {
  _MemoryHttpError(this.status) : super('Memory request failed (HTTP $status)');
  final int status;
}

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
      throw _MemoryHttpError(response.statusCode);
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  static final _namedCity = RegExp(
    r"^(?:[Ww]here does [A-Z][\w'’-]*(?: [A-Z][\w'’-]*)* (?:currently )?live|(?:[A-Z][\w'’-]*(?: [A-Z][\w'’-]*)*|(?![我你他她咱它])[\u3400-\u9fff]{2,4}?)(?:现在)?住(?:在哪儿|在哪里|在哪座城市|哪儿|哪里))[?？.。]?$",
  );
  // Send bounded current-call evidence. The backend resolves the subject.
  static final _partner = RegExp(
    r'\b(?:speaking|practice|conversation)\s+partner\b|搭档|语伴',
    caseSensitive: false,
  );
  static final _place = RegExp(
    r'\b(?:where|which city|what city)\b|哪|什么(?:城市|地方)|居住地',
    caseSensitive: false,
  );
  static final _residence = RegExp(
    r'\b(?:live[sd]?|living|home city|based)\b|住|家在哪',
    caseSensitive: false,
  );
  static bool isResidenceLookup(String question) =>
      _namedCity.hasMatch(question.trim()) ||
      (_partner.hasMatch(question) &&
          _place.hasMatch(question) &&
          _residence.hasMatch(question));

  static final _nameRepair = RegExp(
    r'名字.{0,4}(?:错|反)|人名.{0,4}(?:错|反)|names?.{0,8}wrong|mixed up (?:a name|the names)',
    caseSensitive: false,
  );
  static final _location = RegExp(
    r'住|定居|搭档|语伴|\b(?:live|lives|living|partner)\b',
    caseSensitive: false,
  );

  List<Map<String, String>>? _evidence(
    List<TranscriptTurn> history, {
    String? omitQuestion,
  }) {
    final rows = <Map<String, String>>[];
    var through = -1;
    for (var i = 0; i < history.length; i++) {
      final turn = history[i];
      if (turn.isUser && _nameRepair.hasMatch(turn.text)) through = i + 8;
      if (i > through && (!turn.isUser || !_location.hasMatch(turn.text))) {
        continue;
      }
      if (turn.text.trim() == omitQuestion || turn.text.trim().isEmpty) {
        continue;
      }
      rows.add({
        'role': turn.isUser ? 'user' : 'assistant',
        'at': _timestamp(turn.timestamp),
        'text': turn.text,
      });
      if (turn.isStreaming ||
          rows.length > 32 ||
          utf8.encode(jsonEncode(rows)).length > 6400) {
        return null;
      }
    }
    return rows;
  }

  Future<String?> clarification(List<TranscriptTurn> history) async {
    if (history.isEmpty ||
        !history.last.isUser ||
        !history.reversed
            .take(9)
            .any((t) => t.isUser && _nameRepair.hasMatch(t.text))) {
      return null;
    }
    final evidence = _evidence(history);
    if (evidence == null) {
      return 'Could you say the original name, the corrected name, and the city together?';
    }
    final result = await _request('POST', '/v1/clarification', {
      'turns': evidence,
    }, const Duration(seconds: 4));
    return result['message'] as String?;
  }

  Future<Map<String, dynamic>> recall(
    String question, {
    List<TranscriptTurn>? history,
  }) async {
    List<Map<String, String>>? active;
    if (history != null && isResidenceLookup(question)) {
      active = _evidence(history, omitQuestion: question.trim());
      if (active == null) {
        return {
          'status': 'unavailable',
          'scope': 'residence_lookup',
          'evidence': [],
        };
      }
    }
    final result = await _request('POST', '/v1/recall', {
      'question': question,
      'current_residences': ?active,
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
  ) async => (await finishWithReceipt(session, turns, terms)).saved;

  Future<({int saved, int limitedTurns})> finishWithReceipt(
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
        return (
          saved: result['saved'] as int,
          limitedTurns: result['limited_turns'] as int? ?? 0,
        );
      } catch (error) {
        final transient =
            error is TimeoutException ||
            error is http.ClientException ||
            (error is _MemoryHttpError &&
                {502, 503, 504}.contains(error.status));
        if (attempt > 0 || !transient) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
  }

  void close() => _client.close();
}
