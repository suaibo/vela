import 'dart:convert';
import 'dart:math' as math;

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
    final deferredCue = _resumeDeferred.hasMatch(cue);
    final matches = <({int index, Set<String> terms, bool deferred})>[];
    final frequency = <String, int>{};
    for (var i = index; i >= 0; i--) {
      final item = _excerpt(history[i]);
      if (item == null) continue;
      final hits = _terms(item['text']!).intersection(keys);
      final deferred =
          deferredCue && history[i].isUser && _defer.hasMatch(item['text']!);
      if (hits.isEmpty && !deferred) continue;
      for (final term in hits) {
        frequency.update(term, (n) => n + 1, ifAbsent: () => 1);
      }
      matches.add((index: i, terms: hits, deferred: deferred));
    }
    final ranked = [
      for (final m in matches)
        (
          index: m.index,
          deferred: m.deferred,
          score: m.terms.fold<double>(
            0,
            (s, term) => s + math.log(1 + (index + 1) / frequency[term]!),
          ),
        ),
    ];
    ranked.sort((a, b) {
      if (a.deferred != b.deferred) return a.deferred ? -1 : 1;
      final order = b.score.compareTo(a.score);
      return order == 0 ? b.index.compareTo(a.index) : order;
    });
    final chosen = <int>{};
    var windows = 0;
    for (final match in ranked) {
      if (chosen.contains(match.index)) continue;
      // Keep weak, unrelated anchors from displacing the selected exchange.
      if (ranked.first.deferred && !match.deferred) break;
      if (!match.deferred && match.score < ranked.first.score * .65) break;
      final i = match.index;
      final span = <int>[i];
      if (_question(history[i]) &&
          i < index &&
          history[i + 1].isUser != history[i].isUser) {
        span.add(i + 1);
      } else if (i > 0 &&
          history[i - 1].isUser != history[i].isUser &&
          _question(history[i - 1])) {
        span.add(i - 1);
      }
      final additions = span.where(
        (j) => !chosen.contains(j) && _excerpt(history[j]) != null,
      );
      final cost = additions.fold<int>(
        0,
        (s, j) => s + _size(_excerpt(history[j])!) + 1,
      );
      if (used + cost > maxBytes) continue;
      chosen.addAll(additions);
      used += cost;
      if (++windows == 2) break;
    }
    for (final i in chosen.toList()..sort()) {
      earlier.add(_excerpt(history[i])!);
    }
    return packet;
  }

  static bool _question(TranscriptTurn turn) =>
      RegExp(r'[?？]').hasMatch(turn.text);

  static final _defer = RegExp(
    r"\b(?:park (?:that|this|it)|set .{0,20}aside|come back to .{0,40}later)\b|先.{0,5}(?:搁|放一放|放在一边)|稍后再聊",
    caseSensitive: false,
  );
  static final _resumeDeferred = RegExp(
    r"\b(?:set aside|parked|put (?:off|aside)|left unfinished)\b|放在一边|没聊完|搁置|先放一放|搁下",
    caseSensitive: false,
  );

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
