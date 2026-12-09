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
    final hiddenPrefixes = <int, int>{};
    var used = _size(packet);
    var index = history.length - 1;
    for (; index >= 0 && recent.length < 16; index--) {
      final item = _excerpt(history[index]);
      if (item == null) continue;
      final cost = _size(item) + 1;
      if (used + cost > 4600) break;
      recent.insert(0, item);
      final source = history[index].text.trim();
      if (source != item['text']) {
        // The recent tail starts with one ellipsis, which is not in the source.
        hiddenPrefixes[index] = source.length - item['text']!.length + 1;
      }
      used += cost;
    }

    final keys = _terms(cue);
    if (keys.isEmpty || (index < 0 && hiddenPrefixes.isEmpty)) return packet;
    final deferredCue = _resumeDeferred.hasMatch(cue);
    final matches =
        <({int index, String text, Set<String> terms, bool deferred})>[];
    final frequency = <String, int>{};
    for (var i = history.length - 1; i >= 0; i--) {
      final prefixEnd = hiddenPrefixes[i];
      if (i > index && prefixEnd == null) continue;
      final text = history[i].text.trim();
      if (text.isEmpty) continue;
      final seen = <String>{};
      for (final passage in _passages(text)) {
        if (prefixEnd != null && passage.start >= prefixEnd) break;
        final searchable = prefixEnd != null && passage.end > prefixEnd
            ? text.substring(passage.start, prefixEnd)
            : passage.text;
        final hits = _terms(searchable).intersection(keys);
        final deferred =
            deferredCue && history[i].isUser && _defer.hasMatch(searchable);
        // A parked answer such as "Waxed linen" gets its topic from the
        // preceding question. Use that evidence to distinguish parked topics.
        if (deferred && i > 0 && !history[i - 1].isUser) {
          final previous = history[i - 1].text.trim();
          if (_question.hasMatch(previous)) {
            hits.addAll(_terms(previous).intersection(keys));
          }
        }
        if (deferred) hits.removeAll(_genericResumeTerms);
        if (hits.isEmpty && !deferred) continue;
        matches.add((
          index: i,
          text: passage.text,
          terms: hits,
          deferred: deferred,
        ));
        seen.addAll(hits);
      }
      // A long speaker turn still counts once toward the frequency of a term.
      for (final term in seen) {
        frequency.update(term, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    final ranked = [
      for (final m in matches)
        (
          index: m.index,
          text: m.text,
          deferred: m.deferred,
          margin: _margin(m.text, m.terms),
          score: m.terms.fold<double>(
            0,
            (s, term) =>
                s +
                math.log(
                  1 + (index + 1 + hiddenPrefixes.length) / frequency[term]!,
                ),
          ),
        ),
    ];
    ranked.sort((a, b) {
      if (a.deferred != b.deferred) return a.deferred ? -1 : 1;
      final order = b.score.compareTo(a.score);
      if (order != 0) return order;
      if (a.index != b.index) return b.index.compareTo(a.index);
      return b.margin.compareTo(a.margin);
    });
    final bestAt = <int, String>{};
    for (final match in ranked) {
      bestAt.putIfAbsent(match.index, () => match.text);
    }
    final chosen = <int, Map<String, String>>{};
    var windows = 0;
    for (final match in ranked) {
      if (chosen.containsKey(match.index)) continue;
      // Keep weak, unrelated anchors from displacing the selected exchange.
      if (ranked.first.deferred && !match.deferred) break;
      if (match.score < ranked.first.score * .65) break;
      final i = match.index;
      final span = <int, Map<String, String>>{
        i: {'role': history[i].isUser ? 'user' : 'model', 'text': match.text},
      };
      if (_question.hasMatch(match.text) &&
          i < index &&
          history[i + 1].isUser != history[i].isUser) {
        final answer = history[i + 1].text.trim();
        if (answer.isNotEmpty) {
          span[i + 1] = {
            'role': history[i + 1].isUser ? 'user' : 'model',
            'text': bestAt[i + 1] ?? _passages(answer).first.text,
          };
        }
      } else if (i <= index &&
          i > 0 &&
          history[i - 1].isUser != history[i].isUser &&
          _question.hasMatch(history[i - 1].text)) {
        final question = history[i - 1];
        span[i - 1] = bestAt.containsKey(i - 1)
            ? {
                'role': question.isUser ? 'user' : 'model',
                'text': bestAt[i - 1]!,
              }
            : _excerpt(question)!;
      }
      span.removeWhere((j, _) => chosen.containsKey(j));
      final cost = span.values.fold<int>(0, (s, item) => s + _size(item) + 1);
      if (used + cost > maxBytes) continue;
      chosen.addAll(span);
      used += cost;
      if (++windows == 2) break;
    }
    for (final i in chosen.keys.toList()..sort()) {
      earlier.add(chosen[i]!);
    }
    return packet;
  }

  static final _question = RegExp(r'[?？]');

  // These words can request an earlier exchange without identifying which one.
  static const _genericResumeTerms = {
    'which',
    'how',
    'why',
    'where',
    'when',
    'topic',
    'subject',
    'back',
    'parked',
    'aside',
    'put',
    'off',
    '话题',
    '没聊',
    '聊完',
  };

  static final _defer = RegExp(
    r"\b(?:park (?:that|this|it)(?=[.!?,;]|$|\s+(?:until|for|and|while|topic)\b)|set (?:that|this|it|the (?:topic|question)) aside|come back to .{0,40}later)\b|先.{0,5}(?:搁一下|搁一搁|放一放|放在一边)|稍后再聊",
    caseSensitive: false,
  );
  static final _resumeDeferred = RegExp(
    r"\b(?:topic|subject|question|discussion|conversation|story|episode)\s+(?:(?:that|which|did)\s+)?(?:we|you|I)\s+(?:park(?:ed)?|set aside|put (?:off|aside)|left unfinished)\b"
    r"|\b(?:back|return) to (?:what|the one) we (?:parked|set aside|left unfinished)\b"
    r"|没聊完|(?:放在一边|放一放|搁置|搁下)的(?:那个|那件|那条)?(?:话题|问题|故事|讨论|[^，。！？]{0,4}项目)",
    caseSensitive: false,
  );

  static int _size(Object data) => utf8.encode(jsonEncode(data)).length;

  // Overlapping passages allow a query to find a detail anywhere in a long
  // turn. Bound them by serialized width while retaining contiguous original text.
  static Iterable<({int start, int end, String text})> _passages(
    String text,
  ) sync* {
    if (_size(text) <= 950) {
      yield (start: 0, end: text.length, text: text);
      return;
    }
    final widths = <int, int>{};
    var previous = 0;
    var start = 0;
    var offset = 0;
    var bytes = 0;
    for (final rune in text.runes) {
      offset += rune > 0xffff ? 2 : 1;
      bytes += widths.putIfAbsent(
        rune,
        () => _size(String.fromCharCode(rune)) - 2,
      );
      if (offset == text.length) break;
      if (bytes < 350 && !(bytes >= 260 && _boundary.contains(rune))) continue;
      if (start > 0) {
        yield (
          start: previous,
          end: offset,
          text:
              '${previous == 0 ? '' : '…'}${text.substring(previous, offset)}…',
        );
      }
      previous = start;
      start = offset;
      bytes = 0;
    }
    yield (
      start: previous,
      end: text.length,
      text: '${previous == 0 ? '' : '…'}${text.substring(previous)}',
    );
  }

  static final _boundary = ' \t\r\n.,!?;，。！？；'.runes.toSet();

  // When overlapping passages have the same evidence, prefer the one that
  // leaves room around the match for the speaker's explanation.
  static int _margin(String text, Set<String> hits) {
    if (hits.isEmpty) return 0;
    final lower = text.toLowerCase();
    var margin = lower.length;
    for (final term in hits) {
      final offset = lower.indexOf(term);
      if (offset < 0) continue;
      if (text.startsWith('…')) margin = math.min(margin, offset);
      if (text.endsWith('…')) {
        margin = math.min(margin, lower.length - offset - term.length);
      }
    }
    return margin;
  }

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
