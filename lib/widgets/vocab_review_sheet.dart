import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/vela_models.dart';
import '../services/memory_backend.dart';
import '../state/vela_controller.dart';
import '../theme/vela_theme.dart';
import 'specular_glass.dart';
import 'tactile_button.dart';
import 'vela_lottie_orb.dart';

/// Opens the owner-driven spaced-repetition review sheet backed by
/// `GET /v1/vocab/review` and `PUT /v1/vocab/targets/{word}/reviews/{review_id}`.
Future<void> showVocabReviewSheet(
  BuildContext context, {
  required VelaController controller,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _VocabReviewSheet(controller: controller),
  );
}

class _PendingReviewAttempt {
  const _PendingReviewAttempt({
    required this.word,
    required this.reviewId,
    required this.rating,
    required this.previousReview,
  });

  final String word;
  final String reviewId;
  final String rating;
  final String? previousReview;
}

class _VocabReviewSheet extends StatefulWidget {
  const _VocabReviewSheet({required this.controller});

  final VelaController controller;

  @override
  State<_VocabReviewSheet> createState() => _VocabReviewSheetState();
}

class _VocabReviewSheetState extends State<_VocabReviewSheet> {
  final Uuid _uuid = const Uuid();

  List<VocabReviewEntry> _queue = const [];
  int _index = 0;
  int _completedCount = 0;
  bool _loading = true;
  bool _revealed = false;
  bool _submitting = false;
  String? _error;
  String? _lastScheduledNote;

  List<VocabExample> _currentExamples = const [];
  bool _loadingExamples = false;

  /// Retained across network failures so a retry reuses the exact same
  /// `review_id` UUID and `previous_review` per backend idempotency contract.
  _PendingReviewAttempt? _pendingAttempt;

  VocabReviewEntry? get _current =>
      _index < _queue.length ? _queue[_index] : null;

  @override
  void initState() {
    super.initState();
    _loadQueue();
  }

  Future<void> _loadQueue({String? notice}) async {
    setState(() {
      _loading = true;
      _error = notice;
      _pendingAttempt = null;
      _revealed = false;
      _currentExamples = const [];
    });
    try {
      final items = await widget.controller.loadVocabReviewQueue(limit: 12);
      if (!mounted) return;
      setState(() {
        _queue = items;
        _index = 0;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = MemoryHttpException.describeError(
          error,
          fallback: '无法获取复习队列，请检查个人记忆服务。',
        );
      });
    }
  }

  Future<void> _revealAnswer() async {
    final entry = _current;
    if (entry == null) return;
    setState(() => _revealed = true);
    if (_loadingExamples || _currentExamples.isNotEmpty) return;
    setState(() => _loadingExamples = true);
    try {
      final page = await widget.controller.loadVocabExamples(
        entry.vocab.word,
        limit: 3,
      );
      if (!mounted || _current?.vocab.word != entry.vocab.word) return;
      setState(() {
        _currentExamples = page.items;
        _loadingExamples = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingExamples = false);
    }
  }

  Future<void> _submitRating(String rating) async {
    final entry = _current;
    if (entry == null || _submitting) return;
    final existing = _pendingAttempt;
    final attempt = (existing != null &&
            existing.word == entry.vocab.word &&
            existing.rating == rating)
        ? existing
        : _PendingReviewAttempt(
            word: entry.vocab.word,
            reviewId: _uuid.v4(),
            rating: rating,
            previousReview: entry.lastReviewId,
          );
    setState(() {
      _pendingAttempt = attempt;
      _submitting = true;
      _error = null;
    });
    try {
      final receipt = await widget.controller.submitVocabReview(
        attempt.word,
        attempt.reviewId,
        rating: attempt.rating,
        previousReview: attempt.previousReview,
      );
      if (!mounted) return;
      final nextDue = DateFormat('MM-dd HH:mm').format(receipt.dueAt.toLocal());
      setState(() {
        _pendingAttempt = null;
        _submitting = false;
        _completedCount++;
        _index++;
        _revealed = false;
        _currentExamples = const [];
        _lastScheduledNote = '${receipt.term} 下次复习：$nextDue';
      });
    } on MemoryHttpException catch (err) {
      if (!mounted) return;
      if (err.status == 409) {
        setState(() => _submitting = false);
        await _loadQueue(notice: '该词已在其他设备完成复习，已刷新队列。');
        return;
      }
      setState(() {
        _submitting = false;
        _error = MemoryHttpException.describeError(err);
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = MemoryHttpException.describeError(err);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final maxH = MediaQuery.sizeOf(context).height * 0.86;
    final current = _current;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 24, 12, 12),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: maxH),
          child: SpecularGlass(
            borderRadius: VelaRadius.card,
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: p.borderHighlight,
                        borderRadius: BorderRadius.circular(VelaRadius.pill),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '词汇复习',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      if (!_loading && _queue.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: Text(
                            '${(_index + 1).clamp(1, _queue.length)}/${_queue.length}',
                            style: VelaTheme.mono(
                              color: p.cyan,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      VelaIconButton(
                        icon: PhosphorIconsRegular.x,
                        tooltip: '关闭',
                        size: 34,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  if (!_loading && _queue.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Semantics(
                      label: '复习进度',
                      value: '${((_index / _queue.length) * 100).round()}%',
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(VelaRadius.pill),
                        child: Container(
                          height: 5,
                          color: p.surface2,
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: ((_index / _queue.length).clamp(
                              0.05,
                              1.0,
                            )),
                            child: AnimatedContainer(
                              duration: VelaMotion.resolve(
                                context,
                                VelaMotion.normal,
                              ),
                              curve: Curves.easeOutCubic,
                              decoration: BoxDecoration(
                                color: p.cyan,
                                borderRadius: BorderRadius.circular(
                                  VelaRadius.pill,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (_lastScheduledNote != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _lastScheduledNote!,
                      style: VelaTheme.mono(color: p.jade, fontSize: 10.5),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.vermilion.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(VelaRadius.module),
                        border: Border.all(
                          color: p.vermilion.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _error!,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: p.inkPrimary),
                            ),
                          ),
                          if (_pendingAttempt != null) ...[
                            const SizedBox(width: 8),
                            VelaButton(
                              label: '重试提交',
                              variant: VelaButtonVariant.secondary,
                              compact: true,
                              onPressed: _submitting
                                  ? null
                                  : () => _submitRating(_pendingAttempt!.rating),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (_loading)
                    VelaSurfaceCard(
                      key: const ValueKey<String>('review_loading_skeleton'),
                      padding: const EdgeInsets.all(20),
                      borderRadius: VelaRadius.module,
                      color: p.surface2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 72,
                            height: 20,
                            decoration: BoxDecoration(
                              color: p.surfaceElevated,
                              borderRadius: BorderRadius.circular(
                                VelaRadius.pill,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Container(
                            width: 180,
                            height: 28,
                            decoration: BoxDecoration(
                              color: p.surfaceElevated,
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            width: 120,
                            height: 14,
                            decoration: BoxDecoration(
                              color: p.surfaceElevated.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const SizedBox(height: 20),
                          Container(
                            width: 140,
                            height: 36,
                            decoration: BoxDecoration(
                              color: p.surfaceElevated,
                              borderRadius: BorderRadius.circular(
                                VelaRadius.pill,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (current == null)
                    VelaSurfaceCard(
                      padding: const EdgeInsets.all(22),
                      borderRadius: VelaRadius.module,
                      color: p.surface2,
                      borderColor: _completedCount > 0
                          ? p.jade.withValues(alpha: 0.42)
                          : p.borderSubtle,
                      child: Column(
                        children: [
                          if (_completedCount > 0)
                            Container(
                              key: const ValueKey<String>(
                                'review_complete_ae_badge',
                              ),
                              width: 84,
                              height: 84,
                              decoration: BoxDecoration(
                                color: const Color(0xFF0B0E17),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: p.jade.withValues(alpha: 0.45),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: const VelaSafeLottie(
                                assetPath: VelaAnimations.streakSpark,
                                width: 72,
                                height: 72,
                              ),
                            )
                          else
                            const VelaSafeLottie(
                              key: ValueKey<String>('review_empty_ae_orbit'),
                              assetPath: VelaAnimations.emptyOrbit,
                              width: 96,
                              height: 96,
                            ),
                          const SizedBox(height: 12),
                          Text(
                            _completedCount > 0 ? '本轮复习已完成' : '当前没有待复习的词条',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _completedCount > 0
                                ? '已提交 $_completedCount 条复习反馈'
                                : '继续在通话中使用词单词汇，到期后会自动排入复习队列',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 14),
                          VelaButton(
                            label: '完成',
                            compact: true,
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    AnimatedSwitcher(
                      duration: VelaMotion.resolve(context, VelaMotion.normal),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) {
                        final slide = Tween<Offset>(
                          begin: const Offset(0.06, 0),
                          end: Offset.zero,
                        ).animate(animation);
                        return FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: slide,
                            child: child,
                          ),
                        );
                      },
                      child: VelaSurfaceCard(
                        key: ValueKey<String>(
                          'review_card_${current.vocab.word}_$_index',
                        ),
                        padding: const EdgeInsets.all(20),
                        borderRadius: VelaRadius.module,
                        color: p.surface2,
                        borderColor: p.borderHighlight,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3.5,
                              ),
                              decoration: BoxDecoration(
                                color: p.accentSoft,
                                borderRadius: BorderRadius.circular(
                                  VelaRadius.pill,
                                ),
                              ),
                              child: Text(
                                current.reasonLabelZh,
                                style: VelaTheme.mono(
                                  color: p.cyan,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              current.vocab.word,
                              style: Theme.of(context).textTheme.headlineMedium,
                            ),
                            if (current.vocab.phonetic.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                current.vocab.phonetic,
                                style: VelaTheme.mono(
                                  color: p.inkMuted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                            const SizedBox(height: 16),
                            if (!_revealed)
                              VelaButton(
                                label: '查看释义与原句',
                                icon: PhosphorIconsRegular.eye,
                                variant: VelaButtonVariant.secondary,
                                compact: true,
                                onPressed: _revealAnswer,
                              )
                            else ...[
                              Text(
                                current.vocab.meaningZh.isEmpty
                                    ? '暂无中文释义'
                                    : current.vocab.meaningZh,
                                style: Theme.of(context).textTheme.bodyLarge
                                    ?.copyWith(fontWeight: FontWeight.w500),
                              ),
                              if (_loadingExamples)
                                const Padding(
                                  padding: EdgeInsets.only(top: 10),
                                  child: SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                )
                              else if (_currentExamples.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                ..._currentExamples.map((ex) {
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: _HighlightedReviewSentence(
                                      sentence: '“${ex.sentence}”',
                                      targetTerm: current.vocab.word,
                                    ),
                                  );
                                }),
                              ] else if (current.vocab.exampleEn.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                _HighlightedReviewSentence(
                                  sentence: current.vocab.exampleEn,
                                  targetTerm: current.vocab.word,
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: VelaButton(
                            label: '还想不起来',
                            icon: PhosphorIconsRegular.arrowCounterClockwise,
                            variant: VelaButtonVariant.secondary,
                            expand: true,
                            loading: _submitting &&
                                _pendingAttempt?.rating == 'again',
                            onPressed: _submitting
                                ? null
                                : () => _submitRating('again'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: VelaButton(
                            label: '想起来了',
                            icon: PhosphorIconsRegular.check,
                            variant: VelaButtonVariant.primary,
                            expand: true,
                            loading: _submitting &&
                                _pendingAttempt?.rating == 'recalled',
                            onPressed: _submitting
                                ? null
                                : () => _submitRating('recalled'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Renders a review context sentence with inline highlighted occurrences of
/// [targetTerm] (Headway flashcard pattern), keeping plain-text semantics intact.
class _HighlightedReviewSentence extends StatelessWidget {
  const _HighlightedReviewSentence({
    required this.sentence,
    required this.targetTerm,
  });

  final String sentence;
  final String targetTerm;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final baseStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: p.inkSecondary,
      height: 1.5,
    );
    final term = targetTerm.trim();
    if (term.isEmpty) {
      return Text(sentence, style: baseStyle);
    }

    final pattern = RegExp(
      RegExp.escape(term),
      caseSensitive: false,
    );
    final matches = pattern.allMatches(sentence).toList();
    if (matches.isEmpty) {
      return Text(sentence, style: baseStyle);
    }

    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in matches) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: sentence.substring(cursor, m.start)));
      }
      spans.add(
        TextSpan(
          text: sentence.substring(m.start, m.end),
          style: baseStyle?.copyWith(
            color: p.inkPrimary,
            fontWeight: FontWeight.w700,
            backgroundColor: p.cyan.withValues(alpha: p.isDark ? 0.22 : 0.18),
          ),
        ),
      );
      cursor = m.end;
    }
    if (cursor < sentence.length) {
      spans.add(TextSpan(text: sentence.substring(cursor)));
    }

    return Text.rich(TextSpan(style: baseStyle, children: spans));
  }
}
