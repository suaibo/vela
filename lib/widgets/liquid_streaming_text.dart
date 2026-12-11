import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme/vela_theme.dart';

/// 60fps Liquid Luminous Ink streaming typography widget.
///
/// Turns both character-by-character Demo streams and multi-character Gemini
/// Live WebSocket deltas into fluid, zero-jitter optical typography:
/// - Incoming bursts are automatically micro-staggered at 18ms intervals.
/// - Each newly arrived glyph settles over 280ms (`Curves.easeOutCubic`) from
///   translucent Glacial Cyan ink into crisp primary body ink.
/// - Fully settled prefixes coalesce into minimal `TextSpan`s to preserve
///   100% native font kerning, ligatures, and line wrapping.
/// - Runs on a single lightweight [Ticker] that stops automatically (0% CPU)
///   as soon as streaming ends and every glyph has settled.
class LiquidStreamingText extends StatefulWidget {
  const LiquidStreamingText({
    super.key,
    required this.text,
    required this.turnId,
    required this.isStreaming,
    required this.style,
    this.accentColor,
    this.highlightedWords = const <String>[],
    this.highlightBackgroundColor,
    this.onHighlightTap,
    this.maxLines,
    this.overflow = TextOverflow.clip,
  });

  final String text;
  final String turnId;
  final bool isStreaming;
  final TextStyle style;
  final Color? accentColor;
  final List<String> highlightedWords;
  final Color? highlightBackgroundColor;
  final ValueChanged<String>? onHighlightTap;
  final int? maxLines;
  final TextOverflow overflow;

  @override
  State<LiquidStreamingText> createState() => LiquidStreamingTextState();
}

@visibleForTesting
class LiquidStreamingTextState extends State<LiquidStreamingText>
    with SingleTickerProviderStateMixin {
  static const double _fadeDurationMs = 280.0;
  static const double _staggerStepMs = 18.0;
  static const double _maxStaggerHorizonMs = 340.0;

  late final Ticker _ticker;
  Duration _lastTickElapsed = Duration.zero;
  double _elapsedMs = 0.0;

  List<String> _chars = const <String>[];
  final List<double> _arrivalTimesMs = <double>[];
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];

  void _clearRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  /// Exposed for unit/widget tests to assert 0% idle CPU after settlement.
  @visibleForTesting
  bool get isTickerActive => _ticker.isActive;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _resetForText(widget.text, animateInitial: widget.isStreaming);
    if (_shouldRunTicker) {
      _ensureTickerRunning();
    }
  }

  @override
  void didUpdateWidget(covariant LiquidStreamingText oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.turnId != widget.turnId) {
      _resetForText(widget.text, animateInitial: widget.isStreaming);
    } else if (oldWidget.text != widget.text) {
      if (widget.text.startsWith(oldWidget.text)) {
        _appendDelta(widget.text);
      } else {
        _resetForText(widget.text, animateInitial: widget.isStreaming);
      }
    }

    if (_shouldRunTicker) {
      _ensureTickerRunning();
    } else if (_ticker.isActive) {
      _ticker.stop();
    }
  }

  bool get _hasAnimatingChars =>
      _arrivalTimesMs.isNotEmpty &&
      (_elapsedMs - _arrivalTimesMs.last) < _fadeDurationMs;

  bool get _shouldRunTicker => widget.isStreaming || _hasAnimatingChars;

  void _ensureTickerRunning() {
    if (_ticker.isActive) return;
    _lastTickElapsed = Duration.zero;
    _ticker.start();
  }

  void _resetForText(String nextText, {required bool animateInitial}) {
    _elapsedMs = 0.0;
    _lastTickElapsed = Duration.zero;
    _chars = _splitRunes(nextText);
    _arrivalTimesMs.clear();

    if (animateInitial) {
      for (var i = 0; i < _chars.length; i++) {
        _arrivalTimesMs.add(
          math.min(i * _staggerStepMs, _maxStaggerHorizonMs),
        );
      }
    } else {
      for (var i = 0; i < _chars.length; i++) {
        _arrivalTimesMs.add(-_fadeDurationMs - 1.0);
      }
    }
  }

  void _appendDelta(String nextText) {
    final nextChars = _splitRunes(nextText);
    if (nextChars.length <= _chars.length) {
      _chars = nextChars;
      if (_arrivalTimesMs.length > _chars.length) {
        _arrivalTimesMs.removeRange(_chars.length, _arrivalTimesMs.length);
      }
      return;
    }

    final previousLen = _chars.length;
    final addedCount = nextChars.length - previousLen;
    _chars = nextChars;

    final prevTail = _arrivalTimesMs.isEmpty
        ? _elapsedMs
        : _arrivalTimesMs.last + _staggerStepMs;
    final startBase = math.min(
      math.max(_elapsedMs, prevTail),
      _elapsedMs + _maxStaggerHorizonMs,
    );

    // If a large burst arrives at once, softly compress stagger so it stays
    // silk-smooth without lagging behind live audio.
    final step = addedCount > 18
        ? (_maxStaggerHorizonMs / addedCount).clamp(6.0, _staggerStepMs)
        : _staggerStepMs;

    for (var offset = 0; offset < addedCount; offset++) {
      _arrivalTimesMs.add(startBase + offset * step);
    }
  }

  void _onTick(Duration elapsed) {
    final deltaMs = (elapsed - _lastTickElapsed).inMicroseconds / 1000.0;
    _lastTickElapsed = elapsed;
    if (deltaMs > 0) {
      _elapsedMs += deltaMs;
    }

    if (!_shouldRunTicker) {
      _ticker.stop();
    }
    if (mounted) {
      setState(() {});
    }
  }

  List<String> _splitRunes(String input) {
    if (input.isEmpty) return const <String>[];
    return input.runes.map(String.fromCharCode).toList(growable: false);
  }

  @override
  void dispose() {
    _clearRecognizers();
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _clearRecognizers();
    final p = context.vela;
    final accent = widget.accentColor ?? p.cyan;
    final baseColor = widget.style.color ?? p.inkPrimary;
    final spans = <InlineSpan>[];

    if (_chars.isEmpty) {
      if (widget.isStreaming) {
        spans.add(_buildCaretSpan(accent));
      } else {
        return Text(
          '…',
          style: widget.style,
          maxLines: widget.maxLines,
          overflow: widget.overflow,
        );
      }
    } else {
      var settledEnd = _chars.length;
      for (var i = 0; i < _chars.length; i++) {
        if ((_elapsedMs - _arrivalTimesMs[i]) < _fadeDurationMs) {
          settledEnd = i;
          break;
        }
      }

      if (settledEnd > 0) {
        final settledText = _chars.sublist(0, settledEnd).join();
        _appendHighlightedSpans(
          spans: spans,
          text: settledText,
          baseStyle: widget.style.copyWith(color: baseColor),
          accent: accent,
        );
      }

      for (var i = settledEnd; i < _chars.length; i++) {
        final ageMs = _elapsedMs - _arrivalTimesMs[i];
        final rawT = (ageMs / _fadeDurationMs).clamp(0.0, 1.0);
        final curved = Curves.easeOutCubic.transform(rawT);

        // Luminous Glacial Cyan ink settling gracefully into primary body ink.
        final inkColor = Color.lerp(accent, baseColor, curved)!;
        final alpha = (inkColor.a * curved).clamp(0.0, 1.0);

        spans.add(
          TextSpan(
            text: _chars[i],
            style: widget.style.copyWith(
              color: inkColor.withValues(alpha: alpha),
            ),
          ),
        );
      }

      if (widget.isStreaming) {
        spans.add(_buildCaretSpan(accent));
      }
    }

    return Text.rich(
      TextSpan(style: widget.style, children: spans),
      maxLines: widget.maxLines,
      overflow: widget.overflow,
    );
  }

  WidgetSpan _buildCaretSpan(Color accent) {
    final pulse = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(_elapsedMs / 240.0));
    final barHeight = ((widget.style.fontSize ?? 15.0) * 0.94).clamp(12.0, 18.0);

    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Container(
        width: 2,
        height: barHeight,
        margin: const EdgeInsets.only(left: 2.5),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: pulse.clamp(0.25, 1.0)),
          borderRadius: BorderRadius.circular(VelaRadius.pill),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: (pulse * 0.55).clamp(0.0, 0.6)),
              blurRadius: 6,
            ),
          ],
        ),
      ),
    );
  }

  void _appendHighlightedSpans({
    required List<InlineSpan> spans,
    required String text,
    required TextStyle baseStyle,
    required Color accent,
  }) {
    if (widget.highlightedWords.isEmpty) {
      spans.add(TextSpan(text: text, style: baseStyle));
      return;
    }

    final escaped = widget.highlightedWords
        .where((w) => w.trim().isNotEmpty)
        .map((w) {
          final lower = w.trim().toLowerCase();
          final stem = lower.endsWith('e') && lower.length > 4
              ? lower.substring(0, lower.length - 1)
              : lower;
          return '${RegExp.escape(lower)}|${RegExp.escape(stem)}(?:s|es|ed|ing|ly|ce|cy)?';
        })
        .join('|');
    if (escaped.isEmpty) {
      spans.add(TextSpan(text: text, style: baseStyle));
      return;
    }

    final regex = RegExp('\\b($escaped)\\b', caseSensitive: false);
    var start = 0;
    for (final match in regex.allMatches(text)) {
      if (match.start > start) {
        spans.add(
          TextSpan(text: text.substring(start, match.start), style: baseStyle),
        );
      }
      final matched = text.substring(match.start, match.end);
      final onTap = widget.onHighlightTap;
      TapGestureRecognizer? recognizer;
      if (onTap != null) {
        recognizer = TapGestureRecognizer()..onTap = () => onTap(matched);
        _recognizers.add(recognizer);
      }
      final markerBg = widget.highlightBackgroundColor;
      spans.add(
        TextSpan(
          text: matched,
          recognizer: recognizer,
          style: markerBg != null
              ? baseStyle.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w600,
                  background: Paint()
                    ..color = markerBg
                    ..style = PaintingStyle.fill,
                )
              : baseStyle.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.underline,
                  decorationColor: accent.withValues(alpha: 0.6),
                ),
        ),
      );
      start = match.end;
    }
    if (start < text.length) {
      spans.add(TextSpan(text: text.substring(start), style: baseStyle));
    }
  }
}
