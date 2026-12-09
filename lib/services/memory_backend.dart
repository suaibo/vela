import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:http/http.dart' as http;

import '../models/vela_models.dart';

class _MemoryHttpError extends StateError {
  _MemoryHttpError(this.status) : super('Memory request failed (HTTP $status)');
  final int status;
}

class _InvalidReceipt extends FormatException {
  const _InvalidReceipt() : super('Invalid memory save receipt');
}

class MemoryBackend {
  MemoryBackend({
    this.baseUrl = kDebugMode ? const String.fromEnvironment('VELA_MEMORY_URL') : '',
    this.token = kDebugMode ? const String.fromEnvironment('VELA_MEMORY_TOKEN') : '',
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String baseUrl;
  final String token;
  final http.Client _client;
  bool get enabled => baseUrl.isNotEmpty && token.isNotEmpty;

  static String serviceOrigin(String input) {
    final uri = Uri.tryParse(input.trim());
    if (uri == null || uri.host.isEmpty || uri.authority.contains('@') ||
        uri.hasQuery || uri.hasFragment || (uri.path.isNotEmpty && uri.path != '/') ||
        !(uri.scheme == 'https' || (uri.scheme == 'http' &&
            {'127.0.0.1', 'localhost', '::1'}.contains(uri.host)))) {
      throw const FormatException('请输入个人服务的 HTTPS 地址，本机调试可用回环地址。');
    }
    return uri.origin;
  }

  Future<void> checkConnection() async {
    final response = _json(await _send('GET', '/v1/ready', const Duration(seconds: 12)));
    if (response['database'] != true || response['extraction'] != true ||
        response['embedding'] != true) {
      throw StateError('个人服务尚未就绪。');
    }
  }

  static VocabItem _vocabularyItem(Map<String, dynamic> row) => VocabItem(
        id: 'shared_${row['term']}', word: row['term'] as String,
        meaningZh: row['meaning_zh'] as String, phonetic: row['phonetic'] as String,
        chatGlossZh: row['chat_gloss_zh'] as String?,
        exampleEn: row['example_en'] as String, activeToday: row['selected'] as bool,
        createdAt: DateTime.parse(row['created_at'] as String),
        status: VocabStatus.fromName(row['self_status'] as String?), spokenCount: row['used_sessions'] as int? ?? 0,
      );

  Future<List<VocabItem>> vocabularyPlan() async {
    final response = _json(await _send('GET', '/v1/vocab/plan', const Duration(seconds: 2)));
    return (response['items'] as List).take(3).cast<Map<String, dynamic>>().map(_vocabularyItem).toList();
  }

  Future<Map<String, dynamic>> wordingHint(String utterance, {String? context}) async {
    const unavailable = {'status': 'unavailable'};
    if (utterance.trim().isEmpty || utterance.runes.length > 800) return unavailable;
    final result = await _request('POST', '/v1/vocab/wording', {
      'utterance': utterance,
      if (context != null && context.trim().isNotEmpty && context.runes.length <= 240) 'context': context,
    }, const Duration(seconds: 4));
    if (result['status'] == 'no_request') return {'status': 'no_request'};
    final fragment = result['fragment'];
    if (result['status'] != 'fragment' || fragment is! String || fragment.length > 100 ||
        !RegExp(r"^[a-zA-Z]+(?:['’-][a-zA-Z]+)*(?: [a-zA-Z]+(?:['’-][a-zA-Z]+)*){0,5}$").hasMatch(fragment)) {
      return unavailable;
    }
    return {'status': 'fragment', 'fragment': fragment};
  }

  Future<List<VocabItem>> vocabularyTargets() async {
    final items = <VocabItem>[];
    String? after;
    do {
      final path = Uri(path: '/v1/vocab/targets', queryParameters: {'limit': '100', 'after': ?after});
      final page = _json(await _send('GET', path.toString(), const Duration(seconds: 2)));
      items.addAll((page['items'] as List).cast<Map<String, dynamic>>().map(_vocabularyItem));
      final next = page['next'] as String?;
      if (next != null && (next.isEmpty || (after != null && next.compareTo(after) <= 0))) {
        throw const FormatException('Invalid vocabulary page cursor');
      }
      after = next;
    } while (after != null);
    return items;
  }

  Future<VocabItem> putVocabulary(VocabItem item) async {
    final row = await _request('PUT', '/v1/vocab/targets/${Uri.encodeComponent(item.word)}', {
      'meaning_zh': item.meaningZh, 'phonetic': item.phonetic, 'example_en': item.exampleEn,
      'selected': item.activeToday, 'self_status': item.status.name,
    }, const Duration(seconds: 4));
    return _vocabularyItem(row);
  }

  Future<void> deleteVocabulary(String word) async {
    await _send('DELETE', '/v1/vocab/targets/${Uri.encodeComponent(word)}', const Duration(seconds: 4));
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path,
    Map<String, dynamic> data,
    Duration timeout,
  ) async => _json(await _send(method, path, timeout, utf8.encode(jsonEncode(data))));

  Map<String, dynamic> _json(http.Response response) =>
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;

  Future<http.Response> _send(
    String method,
    String path,
    Duration timeout, [
    List<int>? body,
  ]) async {
    final uri = Uri.parse(baseUrl).resolve(path);
    if (uri.scheme != 'https' &&
        !(uri.scheme == 'http' &&
            {'127.0.0.1', 'localhost', '::1'}.contains(uri.host))) {
      throw StateError('Use loopback HTTP or an HTTPS memory backend.');
    }
    final request = http.Request(method, uri)
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.bodyBytes = body;
    }
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(timeout);
    if (response.statusCode != 200) {
      throw _MemoryHttpError(response.statusCode);
    }
    return response;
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

  Future<String?> clarification(List<TranscriptTurn> history, {bool inputComplete = true}) async {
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
      'input_complete': inputComplete,
    }, const Duration(seconds: 4));
    final message = result['message'] as String?;
    if (inputComplete || message == null) return message;
    // Earlier servers returned only their own fixed prompts and acknowledgements.
    final isQuestion = result['is_question'] ?? (message.endsWith('？') || message.endsWith('?'));
    return isQuestion == true ? message : null;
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

  ({int saved, int limitedTurns}) _receipt(http.Response response, int userTurns) {
    final Object? result;
    try {
      result = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      // A proxy's response body may quote the original conversation.
      throw const _InvalidReceipt();
    }
    if (result is! Map<String, dynamic>) throw const _InvalidReceipt();
    return _receiptCounts(result, userTurns);
  }

  ({int saved, int limitedTurns}) _receiptCounts(Map<String, dynamic> result, int userTurns) {
    final saved = result['saved'];
    final limited = result.containsKey('limited_turns') ? result['limited_turns'] : 0;
    if (saved is! int || saved < 0 || limited is! int || limited < 0 || limited > userTurns) {
      throw const _InvalidReceipt();
    }
    return (saved: saved, limitedTurns: limited);
  }

  Future<({int saved, int limitedTurns})?> _committedReceipt(String path, String digest, int userTurns) async {
    try {
      final response = await _send('GET', '$path/receipt', const Duration(seconds: 4));
      final matches = response.headers.entries.any(
        (header) => header.key.toLowerCase() == 'vela-submission-sha256' && header.value == digest,
      );
      if (matches) return _receipt(response, userTurns);
    } on _InvalidReceipt {
      return null;
    } on _MemoryHttpError catch (error) {
      if (error.status == 401 || error.status == 403) rethrow;
    } on TimeoutException {
      return null;
    } on http.ClientException {
      return null;
    }
    return null;
  }

  Future<({int saved, int limitedTurns})> finishWithReceipt(
    String session,
    List<TranscriptTurn> turns,
    Iterable<String> terms, {
    Future<void> Function(String digest)? beforeSend,
  }) async {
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
    final path = '/v1/sessions/$session';
    final bytes = utf8.encode(jsonEncode(body));
    final userTurns = turns.where((t) => t.isUser && t.text.trim().isNotEmpty).length;
    final digest = sha256.convert(bytes).toString();
    if (beforeSend != null) await beforeSend(digest);
    for (var attempt = 0; ; attempt++) {
      try {
        return _receipt(await _send('PUT', path, const Duration(minutes: 10), bytes), userTurns);
      } catch (error) {
        final transient =
            error is TimeoutException ||
            error is _InvalidReceipt ||
            error is http.ClientException ||
            (error is _MemoryHttpError &&
                {502, 503, 504}.contains(error.status));
        if (!transient) rethrow;
        if (attempt == 0) await Future<void>.delayed(const Duration(milliseconds: 500));
        final receipt = await _committedReceipt(path, digest, userTurns);
        if (receipt != null) return receipt;
        if (attempt > 0) rethrow;
      }
    }
  }

  Stream<({ConversationEpisode episode, int saved, int limitedTurns})> pendingReceipts(
    Iterable<ConversationEpisode> episodes,
  ) async* {
    final pending = episodes.where((e) => e.id.startsWith('ep_') &&
        RegExp(r'^[0-9a-f]{64}$').hasMatch(e.pendingMemoryDigest)).toList();
    for (var offset = 0; offset < pending.length; offset += 64) {
      final batch = {for (final e in pending.skip(offset).take(64)) e.id.substring(3): e};
      final response = await _request('POST', '/v1/sessions/receipts',
          {'sessions': batch.keys.toList()}, const Duration(seconds: 4));
      for (final row in response['items'] as List) {
        if (row is! Map<String, dynamic> || !row.containsKey('limited_turns')) continue;
        final episode = batch[row['session']];
        if (episode == null || row['digest'] != episode.pendingMemoryDigest) continue;
        try {
          final counts = _receiptCounts(row, episode.turnCount);
          yield (episode: episode, saved: counts.saved, limitedTurns: counts.limitedTurns);
        } on _InvalidReceipt {
          continue;
        }
      }
    }
  }

  void close() => _client.close();
}
