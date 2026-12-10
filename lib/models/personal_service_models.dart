import 'package:flutter/foundation.dart';

import 'vela_models.dart';

/// A single auditable, versioned personal memory fact served by `/v1/facts`.
@immutable
class PersonalFact {
  const PersonalFact({
    required this.version,
    required this.key,
    required this.value,
    required this.effectiveAt,
    this.sourceSession,
    this.source,
    this.revises,
    this.etag,
  });

  final String version;
  final String key;
  final String? value;
  final DateTime effectiveAt;
  final String? sourceSession;
  final String? source;
  final String? revises;

  /// Exact quoted HTTP ETag returned by `GET /v1/facts/{ref}` or `PATCH`.
  final String? etag;

  bool get isWithdrawn => value == null;
  bool get isOwnerEdited => source == 'owner';

  List<String> get _segments => key.split('/');
  String get subject => _segments.isNotEmpty ? _segments[0] : '';
  String get field => _segments.length > 1 ? _segments[1] : '';
  String? get expressionSuffix =>
      _segments.length > 2 ? _segments.sublist(2).join('/') : null;

  /// Human-readable Chinese label derived from the canonical `subject/field` key.
  String get displayLabelZh {
    final subj = subject.trim();
    final isSelf = subj.toLowerCase() == 'user';
    final ownerPrefix = isSelf ? '' : '${_capitalize(subj)} 的';
    return switch (field) {
      'home_city' => isSelf ? '我的居住城市' : '$ownerPrefix居住城市',
      'practice_partner' => '口语搭档',
      'practice_date' => '下次口语练习',
      'feedback_timing' => '纠错时机偏好',
      'database_exam' => '数据库考试状态',
      'speaking_goal' => '英语口语目标',
      'preferred_topic' => '偏好聊天话题',
      'used_expression' => '用过的英语表达',
      _ => key,
    };
  }

  /// Human-readable display of [value], translating known enum values.
  String get displayValueZh {
    final v = value;
    if (v == null) return '已撤回';
    if (field == 'feedback_timing') {
      return switch (v) {
        'after_chat' => '聊完再纠错',
        'during_chat' => '边聊边纠错',
        _ => v,
      };
    }
    if (field == 'database_exam') {
      return switch (v) {
        'finished' => '已考完',
        'upcoming' => '待考试',
        _ => v,
      };
    }
    return v;
  }

  String get provenanceLabelZh {
    if (isOwnerEdited) return '本人修订';
    if (sourceSession != null && sourceSession!.isNotEmpty) {
      final shortId = sourceSession!.length >= 8
          ? sourceSession!.substring(0, 8)
          : sourceSession!;
      return '通话 $shortId';
    }
    return '个人记忆服务';
  }

  static String _capitalize(String raw) {
    if (raw.isEmpty) return raw;
    return raw[0].toUpperCase() + raw.substring(1);
  }

  PersonalFact copyWith({
    String? version,
    String? key,
    String? value,
    bool clearValue = false,
    DateTime? effectiveAt,
    String? sourceSession,
    String? source,
    String? revises,
    String? etag,
  }) {
    return PersonalFact(
      version: version ?? this.version,
      key: key ?? this.key,
      value: clearValue ? null : (value ?? this.value),
      effectiveAt: effectiveAt ?? this.effectiveAt,
      sourceSession: sourceSession ?? this.sourceSession,
      source: source ?? this.source,
      revises: revises ?? this.revises,
      etag: etag ?? this.etag,
    );
  }

  factory PersonalFact.fromJson(Map<String, dynamic> json, {String? etag}) {
    return PersonalFact(
      version: json['version'] as String,
      key: json['key'] as String,
      value: json['value'] as String?,
      effectiveAt: DateTime.parse(json['effective_at'] as String),
      sourceSession: json['source_session'] as String?,
      source: json['source'] as String?,
      revises: json['revises'] as String?,
      etag: etag,
    );
  }
}

/// Paginated response for `/v1/facts` and `/v1/facts/{ref}/history`.
@immutable
class PersonalFactPage {
  const PersonalFactPage({required this.items, this.next});

  final List<PersonalFact> items;
  final String? next;
}

/// An entry in the offline ECDICT kaoyan catalog served by `/v1/vocab/catalog`.
@immutable
class CatalogWord {
  const CatalogWord({
    required this.word,
    required this.phonetic,
    required this.meaningZh,
    required this.forms,
  });

  final String word;
  final String phonetic;
  final String meaningZh;
  final String forms;

  factory CatalogWord.fromJson(Map<String, dynamic> json) {
    return CatalogWord(
      word: (json['word'] ?? '').toString(),
      phonetic: (json['phonetic'] ?? '').toString(),
      meaningZh: (json['meaning_zh'] ?? '').toString(),
      forms: (json['forms'] ?? '').toString(),
    );
  }
}

/// Paginated search result from `GET /v1/vocab/catalog`.
@immutable
class CatalogPage {
  const CatalogPage({
    required this.source,
    required this.total,
    required this.items,
    this.nextOffset,
  });

  final String source;
  final int total;
  final List<CatalogWord> items;
  final int? nextOffset;
}

/// A single bounded conversational sentence retained for a vocabulary target.
@immutable
class VocabExample {
  const VocabExample({
    required this.id,
    required this.term,
    required this.sessionId,
    required this.spokenAt,
    required this.role,
    required this.kind,
    required this.sentence,
    this.topic,
    required this.revision,
    this.assistantFirst,
  });

  final String id;
  final String term;
  final String sessionId;
  final DateTime spokenAt;
  final String role;
  final String kind;
  final String sentence;
  final String? topic;
  final int revision;
  final bool? assistantFirst;

  bool get isUser => role == 'user';
  bool get isAssistant => role == 'assistant';

  /// Returns the accurate attribution label following backend provenance rules.
  ///
  /// [earliestAssistantSessionAt] should be the earliest timestamp of an
  /// assistant usage/mention in a *different* earlier session, if any.
  String attributionLabelZh({DateTime? earliestAssistantSessionAt}) {
    if (kind == 'assistant_use') {
      return assistantFirst == true ? '搭子先用' : '搭子语境用过';
    }
    if (kind == 'user_followup') return '本人跟说';
    if (kind == 'user_after_cue') return '本通稍后用出';
    if (kind == 'user_order_unknown') return '先后未确定';
    if (kind == 'user_first') {
      if (earliestAssistantSessionAt != null &&
          earliestAssistantSessionAt.isBefore(spokenAt)) {
        final gap = spokenAt.difference(earliestAssistantSessionAt);
        if (gap.inHours >= 12 ||
            earliestAssistantSessionAt.toLocal().day != spokenAt.toLocal().day ||
            earliestAssistantSessionAt.toLocal().month != spokenAt.toLocal().month ||
            earliestAssistantSessionAt.toLocal().year != spokenAt.toLocal().year) {
          return '隔天自己用出';
        }
        return '另一场自己先用';
      }
      return '本通本人先用';
    }
    return kind;
  }

  factory VocabExample.fromJson(Map<String, dynamic> json) {
    return VocabExample(
      id: json['id'] as String,
      term: json['term'] as String,
      sessionId: json['session_id'] as String,
      spokenAt: DateTime.parse(json['spoken_at'] as String),
      role: json['role'] as String,
      kind: json['kind'] as String,
      sentence: json['sentence'] as String,
      topic: json['topic'] as String?,
      revision: json['revision'] as int,
      assistantFirst: json['assistant_first'] as bool?,
    );
  }
}

/// Paginated list of sentence examples from `GET /v1/vocab/targets/{word}/examples`.
@immutable
class VocabExamplesPage {
  const VocabExamplesPage({required this.items, this.nextOffset});

  final List<VocabExample> items;
  final int? nextOffset;
}

/// Per-session vocabulary observation flags from `GET /v1/vocab/targets/{word}/practice`.
@immutable
class VocabPracticeRecord {
  const VocabPracticeRecord({
    required this.sessionId,
    required this.practicedAt,
    required this.assistantMentioned,
    required this.askedMeaning,
    required this.repeated,
    required this.usedInSentence,
    this.assistantContextualUse,
    this.assistantTeaching,
    required this.planned,
  });

  final String sessionId;
  final DateTime practicedAt;
  final bool assistantMentioned;
  final bool askedMeaning;
  final bool repeated;
  final bool usedInSentence;
  final bool? assistantContextualUse;
  final bool? assistantTeaching;
  final bool planned;

  factory VocabPracticeRecord.fromJson(Map<String, dynamic> json) {
    return VocabPracticeRecord(
      sessionId: json['session_id'] as String,
      practicedAt: DateTime.parse(json['practiced_at'] as String),
      assistantMentioned: json['assistant_mentioned'] as bool? ?? false,
      askedMeaning: json['asked_meaning'] as bool? ?? false,
      repeated: json['repeated'] as bool? ?? false,
      usedInSentence: json['used_in_sentence'] as bool? ?? false,
      assistantContextualUse: json['assistant_contextual_use'] as bool?,
      assistantTeaching: json['assistant_teaching'] as bool?,
      planned: json['planned'] as bool? ?? true,
    );
  }
}

/// A short English expression offered by Vela after an explicit user request.
@immutable
class BorrowedPhrase {
  const BorrowedPhrase({
    required this.id,
    required this.sessionId,
    required this.offeredAt,
    required this.fragment,
    required this.term,
    this.saved = false,
    this.role = 'assistant',
  });

  final String id;
  final String sessionId;
  final DateTime offeredAt;
  final String fragment;
  final String term;
  final bool saved;
  final String role;

  factory BorrowedPhrase.fromJson(Map<String, dynamic> json) {
    return BorrowedPhrase(
      id: json['id'] as String,
      sessionId: json['session_id'] as String,
      offeredAt: DateTime.parse(json['offered_at'] as String),
      fragment: json['fragment'] as String,
      term: json['term'] as String,
      saved: json['saved'] as bool? ?? true,
      role: json['role'] as String? ?? 'assistant',
    );
  }
}

/// Paginated list of saved borrowed phrase origins for a target word.
@immutable
class BorrowedPhrasePage {
  const BorrowedPhrasePage({required this.items, this.nextOffset});

  final List<BorrowedPhrase> items;
  final int? nextOffset;
}

/// A vocabulary item scheduled for spaced-repetition review (`GET /v1/vocab/review`).
@immutable
class VocabReviewEntry {
  const VocabReviewEntry({
    required this.vocab,
    required this.reason,
    this.lastReviewId,
    this.dueAt,
  });

  final VocabItem vocab;
  final String reason;
  final String? lastReviewId;
  final DateTime? dueAt;

  String get reasonLabelZh => switch (reason) {
    'due' => '到期复习',
    'asked_meaning' => '问过词义',
    'repeated' => '曾跟说过',
    'heard' => '听搭子用过',
    'used_in_chat' => '曾在聊中用过',
    'new' => '新加入词单',
    _ => reason,
  };
}

/// Confirmed review record returned by `PUT /v1/vocab/targets/{word}/reviews/{review_id}`.
@immutable
class VocabReviewReceipt {
  const VocabReviewReceipt({
    required this.term,
    required this.reviewId,
    this.previousReview,
    required this.rating,
    required this.step,
    required this.reviewedAt,
    required this.dueAt,
  });

  final String term;
  final String reviewId;
  final String? previousReview;
  final String rating;
  final int step;
  final DateTime reviewedAt;
  final DateTime dueAt;

  factory VocabReviewReceipt.fromJson(Map<String, dynamic> json) {
    return VocabReviewReceipt(
      term: json['term'] as String,
      reviewId: json['review_id'] as String,
      previousReview: json['previous_review'] as String?,
      rating: json['rating'] as String,
      step: json['step'] as int,
      reviewedAt: DateTime.parse(json['reviewed_at'] as String),
      dueAt: DateTime.parse(json['due_at'] as String),
    );
  }
}
