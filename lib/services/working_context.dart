import 'dart:convert';

import '../models/vela_models.dart';

/// Transient context for the current call. Budgets count serialized UTF-8 bytes.
abstract final class WorkingContext {
  static const maxBytes = 6400;

  static Map<String, dynamic> select(List<TranscriptTurn> history, String cue) {
    final recent = <Map<String, String>>[];
    final earlier = <Map<String, String>>[];
    final packet = {'recent': recent, 'earlier': earlier};
    var used = _size(packet);
    var index = history.length - 1;
    for (; index >= 0 && recent.length < 16; index--) {
      final item = _excerpt(history[index]);
      if (item == null) continue;
      final cost = _size(item) + 1;
      if (used + cost > 4600) break;
      recent.insert(0, item);
      used += cost;
    }

    final keys = _terms(cue);
    if (keys.isEmpty || index < 0) return packet;
    final matches = <({int index, int hits, Map<String, String> item})>[];
    for (var i = index; i >= 0; i--) {
      final item = _excerpt(history[i]);
      if (item == null) continue;
      final hits = _terms(item['text']!).intersection(keys).length;
      if (hits > 0) matches.add((index: i, hits: hits, item: item));
    }
    matches.sort((a, b) {
      final order = b.hits.compareTo(a.hits);
      return order == 0 ? b.index.compareTo(a.index) : order;
    });
    final chosen = <int>[];
    for (final match in matches) {
      final cost = _size(match.item) + 1;
      if (used + cost > maxBytes) continue;
      chosen.add(match.index);
      used += cost;
      if (chosen.length == 2) break;
    }
    for (final i in chosen..sort()) {
      earlier.add(_excerpt(history[i])!);
    }
    return packet;
  }

  static int _size(Object data) => utf8.encode(jsonEncode(data)).length;

  static Map<String, String>? _excerpt(TranscriptTurn turn) {
    var text = turn.text.trim();
    if (text.isEmpty) return null;
    // Keep the last clause of very long utterances, including full Unicode scalars.
    // Escape-heavy text also needs to fit after JSON encoding.
    if (_size(text) > 950) {
      final runes = text.runes.toList();
      var start = runes.length;
      var bytes = 0;
      while (start > 0) {
        final cost = _size(String.fromCharCode(runes[start - 1])) - 2;
        if (bytes + cost > 940) break;
        bytes += cost;
        start--;
      }
      text = '…${String.fromCharCodes(runes.skip(start))}';
    }
    return {'role': turn.isUser ? 'user' : 'model', 'text': text};
  }

  static Set<String> _terms(String input) {
    const stop = {
      'the',
      'and',
      'that',
      'what',
      'with',
      'this',
      'was',
      'you',
      'about',
      'our',
      'did',
    };
    final words = RegExp(r'[a-z0-9]{3,}')
        .allMatches(input.toLowerCase())
        .map((m) => m[0]!)
        .where((w) => !stop.contains(w))
        .toSet();
    for (final m in RegExp(r'[\u3400-\u9fff]+').allMatches(input)) {
      final span = m[0]!;
      for (var i = 1; i < span.length; i++) {
        words.add(span.substring(i - 1, i + 1));
      }
    }
    return words;
  }
}
