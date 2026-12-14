import 'package:flutter/foundation.dart';

export 'personal_service_models.dart';
export 'shared_logbook.dart';

/// Long-term memory taxonomy for Vela's persistent companion brain.
enum MemoryCategory {
  lifeAndStudy(
    labelEn: 'Life & Study',
    labelZh: '生活与学业',
    iconKey: 'bookOpenText',
  ),
  preferences(
    labelEn: 'Preferences',
    labelZh: '聊天偏好',
    iconKey: 'slidersHorizontal',
  ),
  peopleAndStories(
    labelEn: 'People & Stories',
    labelZh: '人物与经历',
    iconKey: 'usersThree',
  ),
  goalsAndHabits(
    labelEn: 'Goals & Habits',
    labelZh: '目标与习惯',
    iconKey: 'target',
  ),
  englishStyle(
    labelEn: 'English Style',
    labelZh: '口语风格',
    iconKey: 'chatCircleDots',
  );

  const MemoryCategory({
    required this.labelEn,
    required this.labelZh,
    required this.iconKey,
  });

  final String labelEn;
  final String labelZh;

  /// Phosphor linear icon semantic key for UI mapping without emoji clutter.
  final String iconKey;

  static MemoryCategory fromName(String? raw) {
    if (raw == null || raw.isEmpty) return MemoryCategory.lifeAndStudy;
    final normalized = raw.trim().toLowerCase();
    for (final value in MemoryCategory.values) {
      if (value.name.toLowerCase() == normalized) {
        return value;
      }
    }
    if (normalized.contains('prefer') || normalized.contains('taste')) {
      return MemoryCategory.preferences;
    }
    if (normalized.contains('people') || normalized.contains('story')) {
      return MemoryCategory.peopleAndStories;
    }
    if (normalized.contains('goal') || normalized.contains('habit')) {
      return MemoryCategory.goalsAndHabits;
    }
    if (normalized.contains('english') || normalized.contains('style')) {
      return MemoryCategory.englishStyle;
    }
    return MemoryCategory.lifeAndStudy;
  }
}

/// A single editable, transparent persistent memory record.
@immutable
class MemoryItem {
  const MemoryItem({
    required this.id,
    required this.title,
    required this.content,
    required this.category,
    required this.pinned,
    required this.createdAt,
    required this.updatedAt,
    this.sourceEpisodeId,
  });

  final String id;
  final String title;
  final String content;
  final MemoryCategory category;

  /// Pinned memories are always injected at the top of Vela's System Instruction.
  final bool pinned;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? sourceEpisodeId;

  MemoryItem copyWith({
    String? id,
    String? title,
    String? content,
    MemoryCategory? category,
    bool? pinned,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? sourceEpisodeId,
    bool clearSourceEpisodeId = false,
  }) {
    return MemoryItem(
      id: id ?? this.id,
      title: title ?? this.title,
      content: content ?? this.content,
      category: category ?? this.category,
      pinned: pinned ?? this.pinned,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      sourceEpisodeId: clearSourceEpisodeId
          ? null
          : (sourceEpisodeId ?? this.sourceEpisodeId),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'title': title,
      'content': content,
      'category': category.name,
      'pinned': pinned,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'sourceEpisodeId': sourceEpisodeId,
    };
  }

  factory MemoryItem.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    final created = _parseDateTime(json['createdAt']) ?? now;
    final updated = _parseDateTime(json['updatedAt']) ?? created;
    return MemoryItem(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      category: MemoryCategory.fromName(json['category']?.toString()),
      pinned: _parseBool(json['pinned']),
      createdAt: created,
      updatedAt: updated,
      sourceEpisodeId: json['sourceEpisodeId']?.toString(),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is MemoryItem &&
        other.id == id &&
        other.title == title &&
        other.content == content &&
        other.category == category &&
        other.pinned == pinned &&
        other.createdAt == createdAt &&
        other.updatedAt == updatedAt &&
        other.sourceEpisodeId == sourceEpisodeId;
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    content,
    category,
    pinned,
    createdAt,
    updatedAt,
    sourceEpisodeId,
  );
}

/// Lifecycle progression of an active spoken vocabulary target.
enum VocabStatus {
  queued(labelEn: 'Queued', labelZh: '待开口'),
  spokenInChat(labelEn: 'Spoken', labelZh: '已用出'),
  naturalized(labelEn: 'Naturalized', labelZh: '已内化');

  const VocabStatus({required this.labelEn, required this.labelZh});

  final String labelEn;
  final String labelZh;

  static VocabStatus fromName(String? raw) {
    if (raw == null || raw.isEmpty) return VocabStatus.queued;
    for (final value in VocabStatus.values) {
      if (value.name.toLowerCase() == raw.trim().toLowerCase()) {
        return value;
      }
    }
    return VocabStatus.queued;
  }
}

/// A cross-over oral & exam vocabulary item woven naturally into conversation.
@immutable
class VocabItem {
  const VocabItem({
    required this.id,
    required this.word,
    required this.phonetic,
    required this.meaningZh,
    this.chatGlossZh,
    required this.exampleEn,
    required this.activeToday,
    required this.status,
    required this.spokenCount,
    required this.createdAt,
    this.source,
    this.plannedSessions = 0,
    this.assistantSessions = 0,
    this.askedSessions = 0,
    this.repeatedSessions = 0,
    this.assistantContextSessions = 0,
    this.assistantTeachingSessions = 0,
    this.lastPracticedAt,
  });

  final String id;
  final String word;
  final String phonetic;
  final String meaningZh;

  /// The personal service returns an empty string for a stock dictionary entry.
  /// Older/local cards fall back to their saved meaning.
  final String? chatGlossZh;
  String get conversationMeaning => chatGlossZh ?? meaningZh;
  final String exampleEn;

  /// When true, injected into Today's Active Vocabulary section of the prompt.
  final bool activeToday;
  final VocabStatus status;
  final int spokenCount;
  final DateTime createdAt;

  /// Server-reported origin (`kaoyan` | `custom`) and per-session evidence counts.
  final String? source;
  final int plannedSessions;
  final int assistantSessions;
  final int askedSessions;
  final int repeatedSessions;
  final int assistantContextSessions;
  final int assistantTeachingSessions;
  final DateTime? lastPracticedAt;

  bool get isSharedTarget => id.startsWith('shared_');

  VocabItem copyWith({
    String? id,
    String? word,
    String? phonetic,
    String? meaningZh,
    String? exampleEn,
    bool? activeToday,
    VocabStatus? status,
    int? spokenCount,
    DateTime? createdAt,
    String? source,
    int? plannedSessions,
    int? assistantSessions,
    int? askedSessions,
    int? repeatedSessions,
    int? assistantContextSessions,
    int? assistantTeachingSessions,
    DateTime? lastPracticedAt,
  }) {
    return VocabItem(
      id: id ?? this.id,
      word: word ?? this.word,
      phonetic: phonetic ?? this.phonetic,
      meaningZh: meaningZh ?? this.meaningZh,
      chatGlossZh: (word == null || word == this.word) && (meaningZh == null || meaningZh == this.meaningZh)
          ? chatGlossZh : null,
      exampleEn: exampleEn ?? this.exampleEn,
      activeToday: activeToday ?? this.activeToday,
      status: status ?? this.status,
      spokenCount: spokenCount ?? this.spokenCount,
      createdAt: createdAt ?? this.createdAt,
      source: source ?? this.source,
      plannedSessions: plannedSessions ?? this.plannedSessions,
      assistantSessions: assistantSessions ?? this.assistantSessions,
      askedSessions: askedSessions ?? this.askedSessions,
      repeatedSessions: repeatedSessions ?? this.repeatedSessions,
      assistantContextSessions:
          assistantContextSessions ?? this.assistantContextSessions,
      assistantTeachingSessions:
          assistantTeachingSessions ?? this.assistantTeachingSessions,
      lastPracticedAt: lastPracticedAt ?? this.lastPracticedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'word': word,
      'phonetic': phonetic,
      'meaningZh': meaningZh,
      if (chatGlossZh != null) 'chatGlossZh': chatGlossZh,
      'exampleEn': exampleEn,
      'activeToday': activeToday,
      'status': status.name,
      'spokenCount': spokenCount,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory VocabItem.fromJson(Map<String, dynamic> json) {
    return VocabItem(
      id: (json['id'] ?? '').toString(),
      word: (json['word'] ?? '').toString(),
      phonetic: (json['phonetic'] ?? '').toString(),
      meaningZh: (json['meaningZh'] ?? '').toString(),
      chatGlossZh: json['chatGlossZh'] as String?,
      exampleEn: (json['exampleEn'] ?? '').toString(),
      activeToday: _parseBool(json['activeToday']),
      status: VocabStatus.fromName(json['status']?.toString()),
      spokenCount: _parseInt(json['spokenCount']),
      createdAt: _parseDateTime(json['createdAt']) ?? DateTime.now(),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is VocabItem &&
        other.id == id &&
        other.word == word &&
        other.phonetic == phonetic &&
        other.meaningZh == meaningZh &&
        other.chatGlossZh == chatGlossZh &&
        other.exampleEn == exampleEn &&
        other.activeToday == activeToday &&
        other.status == status &&
        other.spokenCount == spokenCount &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode => Object.hash(
    id,
    word,
    phonetic,
    meaningZh,
    chatGlossZh,
    exampleEn,
    activeToday,
    status,
    spokenCount,
    createdAt,
  );
}

/// Post-chat upgrade card showing how a user's spoken phrase sounds more native.
@immutable
class NativePolishCard {
  const NativePolishCard({
    required this.id,
    required this.youSaid,
    required this.nativeWay,
    required this.whyBetter,
    required this.saved,
    required this.createdAt,
  });

  final String id;
  final String youSaid;
  final String nativeWay;
  final String whyBetter;
  final bool saved;
  final DateTime createdAt;

  NativePolishCard copyWith({
    String? id,
    String? youSaid,
    String? nativeWay,
    String? whyBetter,
    bool? saved,
    DateTime? createdAt,
  }) {
    return NativePolishCard(
      id: id ?? this.id,
      youSaid: youSaid ?? this.youSaid,
      nativeWay: nativeWay ?? this.nativeWay,
      whyBetter: whyBetter ?? this.whyBetter,
      saved: saved ?? this.saved,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'youSaid': youSaid,
      'nativeWay': nativeWay,
      'whyBetter': whyBetter,
      'saved': saved,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory NativePolishCard.fromJson(Map<String, dynamic> json) {
    return NativePolishCard(
      id: (json['id'] ?? '').toString(),
      youSaid: (json['youSaid'] ?? '').toString(),
      nativeWay: (json['nativeWay'] ?? '').toString(),
      whyBetter: (json['whyBetter'] ?? '').toString(),
      saved: _parseBool(json['saved']),
      createdAt: _parseDateTime(json['createdAt']) ?? DateTime.now(),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is NativePolishCard &&
        other.id == id &&
        other.youSaid == youSaid &&
        other.nativeWay == nativeWay &&
        other.whyBetter == whyBetter &&
        other.saved == saved &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode =>
      Object.hash(id, youSaid, nativeWay, whyBetter, saved, createdAt);
}

/// Single real-time turn in the active conversation transcript.
@immutable
class TranscriptTurn {
  const TranscriptTurn({
    required this.id,
    required this.isUser,
    required this.text,
    required this.timestamp,
    this.highlightedVocab = const <String>[],
    this.isStreaming = false,
  });

  final String id;
  final bool isUser;
  final String text;
  final DateTime timestamp;
  final List<String> highlightedVocab;
  final bool isStreaming;

  TranscriptTurn copyWith({
    String? id,
    bool? isUser,
    String? text,
    DateTime? timestamp,
    List<String>? highlightedVocab,
    bool? isStreaming,
  }) {
    return TranscriptTurn(
      id: id ?? this.id,
      isUser: isUser ?? this.isUser,
      text: text ?? this.text,
      timestamp: timestamp ?? this.timestamp,
      highlightedVocab: highlightedVocab ?? this.highlightedVocab,
      isStreaming: isStreaming ?? this.isStreaming,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'isUser': isUser,
      'text': text,
      'timestamp': timestamp.toIso8601String(),
      'highlightedVocab': highlightedVocab,
      'isStreaming': isStreaming,
    };
  }

  factory TranscriptTurn.fromJson(Map<String, dynamic> json) {
    final rawVocab = json['highlightedVocab'];
    final vocabList = rawVocab is List
        ? rawVocab.map((e) => e.toString()).toList(growable: false)
        : const <String>[];
    return TranscriptTurn(
      id: (json['id'] ?? '').toString(),
      isUser: _parseBool(json['isUser']),
      text: (json['text'] ?? '').toString(),
      timestamp: _parseDateTime(json['timestamp']) ?? DateTime.now(),
      highlightedVocab: vocabList,
      isStreaming: _parseBool(json['isStreaming']),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is TranscriptTurn &&
        other.id == id &&
        other.isUser == isUser &&
        other.text == text &&
        other.timestamp == timestamp &&
        listEquals(other.highlightedVocab, highlightedVocab) &&
        other.isStreaming == isStreaming;
  }

  @override
  int get hashCode => Object.hash(
    id,
    isUser,
    text,
    timestamp,
    Object.hashAll(highlightedVocab),
    isStreaming,
  );
}

/// Condensed episodic record of a past voice/text session for continuity.
@immutable
class ConversationEpisode {
  const ConversationEpisode({
    required this.id,
    required this.title,
    required this.summary,
    required this.moodTag,
    required this.startedAt,
    required this.durationSeconds,
    required this.turnCount,
    required this.memoriesExtractedCount,
    required this.polishCardsCount,
    this.pendingMemoryDigest = '',
    this.limitedMemoryTurns = 0,
  });

  final String id;
  final String title;
  final String summary;
  final String moodTag;
  final DateTime startedAt;
  final int durationSeconds;
  final int turnCount;
  final int memoriesExtractedCount;
  final int polishCardsCount;
  final String pendingMemoryDigest;
  final int limitedMemoryTurns;

  String get memoryCountLabel =>
      pendingMemoryDigest.isNotEmpty ? '待确认' : '+$memoriesExtractedCount';

  String? get memoryReceiptDetail {
    if (pendingMemoryDigest.isNotEmpty) return '尚未收到保存回执，下次连接个人服务时核对。';
    if (limitedMemoryTurns > 0) return '部分提取，$limitedMemoryTurns 段发言未完整处理。';
    return null;
  }

  ConversationEpisode copyWith({
    String? id,
    String? title,
    String? summary,
    String? moodTag,
    DateTime? startedAt,
    int? durationSeconds,
    int? turnCount,
    int? memoriesExtractedCount,
    int? polishCardsCount,
    String? pendingMemoryDigest,
    int? limitedMemoryTurns,
  }) {
    return ConversationEpisode(
      id: id ?? this.id,
      title: title ?? this.title,
      summary: summary ?? this.summary,
      moodTag: moodTag ?? this.moodTag,
      startedAt: startedAt ?? this.startedAt,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      turnCount: turnCount ?? this.turnCount,
      memoriesExtractedCount:
          memoriesExtractedCount ?? this.memoriesExtractedCount,
      polishCardsCount: polishCardsCount ?? this.polishCardsCount,
      pendingMemoryDigest: pendingMemoryDigest ?? this.pendingMemoryDigest,
      limitedMemoryTurns: limitedMemoryTurns ?? this.limitedMemoryTurns,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'title': title,
      'summary': summary,
      'moodTag': moodTag,
      'startedAt': startedAt.toIso8601String(),
      'durationSeconds': durationSeconds,
      'turnCount': turnCount,
      'memoriesExtractedCount': memoriesExtractedCount,
      'polishCardsCount': polishCardsCount,
      if (pendingMemoryDigest.isNotEmpty) 'pendingMemoryDigest': pendingMemoryDigest,
      if (limitedMemoryTurns > 0) 'limitedMemoryTurns': limitedMemoryTurns,
    };
  }

  factory ConversationEpisode.fromJson(Map<String, dynamic> json) {
    return ConversationEpisode(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      summary: (json['summary'] ?? '').toString(),
      moodTag: (json['moodTag'] ?? 'Calm').toString(),
      startedAt: _parseDateTime(json['startedAt']) ?? DateTime.now(),
      durationSeconds: _parseInt(json['durationSeconds']),
      turnCount: _parseInt(json['turnCount']),
      memoriesExtractedCount: _parseInt(json['memoriesExtractedCount']),
      polishCardsCount: _parseInt(json['polishCardsCount']),
      pendingMemoryDigest: json['pendingMemoryDigest'] as String? ?? '',
      limitedMemoryTurns: _parseInt(json['limitedMemoryTurns']),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is ConversationEpisode &&
        other.id == id &&
        other.title == title &&
        other.summary == summary &&
        other.moodTag == moodTag &&
        other.startedAt == startedAt &&
        other.durationSeconds == durationSeconds &&
        other.turnCount == turnCount &&
        other.memoriesExtractedCount == memoriesExtractedCount &&
        other.polishCardsCount == polishCardsCount &&
        other.pendingMemoryDigest == pendingMemoryDigest &&
        other.limitedMemoryTurns == limitedMemoryTurns;
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    summary,
    moodTag,
    startedAt,
    durationSeconds,
    turnCount,
    memoriesExtractedCount,
    polishCardsCount,
    pendingMemoryDigest,
    limitedMemoryTurns,
  );
}

/// Daily spoken consistency record powering the anti-guilt floor streak.
@immutable
class DailyProgress {
  const DailyProgress({
    required this.dateKey,
    required this.spokenSeconds,
    required this.turnsCount,
    required this.floorMet,
    required this.fullFlowMet,
  });

  /// Canonical local calendar key formatted as `yyyy-MM-dd`.
  final String dateKey;
  final int spokenSeconds;
  final int turnsCount;

  /// Low-friction floor threshold: >= floorMinutes*60 (default 180s) or >= 3 turns.
  final bool floorMet;

  /// Deep flow threshold: >= 720s (12 min) or >= 12 turns.
  final bool fullFlowMet;

  static String formatDateKey(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  factory DailyProgress.emptyForDate(DateTime date) {
    return DailyProgress(
      dateKey: formatDateKey(date),
      spokenSeconds: 0,
      turnsCount: 0,
      floorMet: false,
      fullFlowMet: false,
    );
  }

  DailyProgress withAddedActivity({
    int addedSeconds = 0,
    int addedTurns = 0,
    int floorMinutes = 3,
  }) {
    final nextSeconds = (spokenSeconds + addedSeconds).clamp(0, 86400);
    final nextTurns = (turnsCount + addedTurns).clamp(0, 10000);
    final floorThresholdSeconds = (floorMinutes <= 0 ? 3 : floorMinutes) * 60;
    final nextFloorMet =
        floorMet || nextSeconds >= floorThresholdSeconds || nextTurns >= 3;
    final nextFullFlowMet =
        fullFlowMet || nextSeconds >= 720 || nextTurns >= 12;
    return copyWith(
      spokenSeconds: nextSeconds,
      turnsCount: nextTurns,
      floorMet: nextFloorMet,
      fullFlowMet: nextFullFlowMet,
    );
  }

  DailyProgress copyWith({
    String? dateKey,
    int? spokenSeconds,
    int? turnsCount,
    bool? floorMet,
    bool? fullFlowMet,
  }) {
    return DailyProgress(
      dateKey: dateKey ?? this.dateKey,
      spokenSeconds: spokenSeconds ?? this.spokenSeconds,
      turnsCount: turnsCount ?? this.turnsCount,
      floorMet: floorMet ?? this.floorMet,
      fullFlowMet: fullFlowMet ?? this.fullFlowMet,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'dateKey': dateKey,
      'spokenSeconds': spokenSeconds,
      'turnsCount': turnsCount,
      'floorMet': floorMet,
      'fullFlowMet': fullFlowMet,
    };
  }

  factory DailyProgress.fromJson(Map<String, dynamic> json) {
    final spokenSeconds = _parseInt(json['spokenSeconds']);
    final turnsCount = _parseInt(json['turnsCount']);
    final floorMet = json.containsKey('floorMet')
        ? _parseBool(json['floorMet'])
        : (spokenSeconds >= 180 || turnsCount >= 3);
    final fullFlowMet = json.containsKey('fullFlowMet')
        ? _parseBool(json['fullFlowMet'])
        : (spokenSeconds >= 720 || turnsCount >= 12);
    return DailyProgress(
      dateKey: (json['dateKey'] ?? formatDateKey(DateTime.now())).toString(),
      spokenSeconds: spokenSeconds,
      turnsCount: turnsCount,
      floorMet: floorMet,
      fullFlowMet: fullFlowMet,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is DailyProgress &&
        other.dateKey == dateKey &&
        other.spokenSeconds == spokenSeconds &&
        other.turnsCount == turnsCount &&
        other.floorMet == floorMet &&
        other.fullFlowMet == fullFlowMet;
  }

  @override
  int get hashCode =>
      Object.hash(dateKey, spokenSeconds, turnsCount, floorMet, fullFlowMet);
}

/// How Vela handles English phrasing feedback during a live session.
enum CorrectionStyle {
  postChatSummary(
    labelEn: 'Post-Chat Polish',
    labelZh: '聊完再润色',
    descriptionZh: '聊完再看表达建议。',
  ),
  gentleInline(
    labelEn: 'Gentle Echo',
    labelZh: '说不清时提醒',
    descriptionZh: '意思不清时，搭子会换个说法确认。',
  ),
  strictNative(
    labelEn: 'Native Coach',
    labelZh: '边聊边改',
    descriptionZh: '先接话，再给一句更自然的说法。',
  );

  const CorrectionStyle({
    required this.labelEn,
    required this.labelZh,
    required this.descriptionZh,
  });

  final String labelEn;
  final String labelZh;
  final String descriptionZh;

  static CorrectionStyle fromName(String? raw) {
    if (raw == null || raw.isEmpty) return CorrectionStyle.postChatSummary;
    for (final value in CorrectionStyle.values) {
      if (value.name.toLowerCase() == raw.trim().toLowerCase()) {
        return value;
      }
    }
    return CorrectionStyle.postChatSummary;
  }
}

/// Loopback hosts permitted for local cleartext HTTP/WS connections.
/// Kept in lockstep with `android/app/src/main/res/xml/vela_network_security_config.xml`.
const Set<String> kLoopbackHttpHosts = <String>{
  '127.0.0.1',
  'localhost',
  '::1',
};

/// Global user configuration for Gemini Live, proxy routing, persona, and theme.
@immutable
class AppSettings {
  const AppSettings({
    this.apiKey = '',
    this.customHost = defaultHost,
    this.useTls = true,
    this.liveModel = defaultLiveModel,
    this.restModel = defaultRestModel,
    this.companionName = 'Vela',
    this.voiceName = 'Aoede',
    this.warmthLevel = 0.78,
    this.correctionStyle = CorrectionStyle.postChatSummary,
    this.enableContextCompression = true,
    this.enableSessionResumption = true,
    this.preferDemoMode = true,
    this.darkMode = true,
    this.floorMinutes = 3,
  });

  static const String defaultHost = 'generativelanguage.googleapis.com';
  static const String defaultLiveModel =
      'gemini-2.5-flash-native-audio-preview-12-2025';
  static const String defaultRestModel = 'gemini-2.5-flash';

  static const List<String> availableVoices = <String>[
    'Aoede',
    'Zephyr',
    'Puck',
    'Kore',
    'Fenrir',
    'Charon',
  ];

  final String apiKey;
  final String customHost;
  final bool useTls;
  final String liveModel;
  final String restModel;
  final String companionName;
  final String voiceName;
  final double warmthLevel;
  final CorrectionStyle correctionStyle;
  final bool enableContextCompression;
  final bool enableSessionResumption;
  final bool preferDemoMode;
  final bool darkMode;
  final int floorMinutes;

  /// True whenever Demo Studio Mode is active (either explicitly chosen or no API key).
  bool get isDemoModeEffective => preferDemoMode || apiKey.trim().isEmpty;

  /// Strips accidental schemes (`https://`, `wss://`) and trailing slashes.
  String get normalizedHost {
    var host = customHost.trim();
    if (host.isEmpty) return defaultHost;
    host = host.replaceFirst(RegExp(r'^(https?|wss?)://', caseSensitive: false), '');
    final slashIndex = host.indexOf('/');
    if (slashIndex >= 0) {
      host = host.substring(0, slashIndex);
    }
    return host.isEmpty ? defaultHost : host;
  }

  Uri geminiOrigin({bool webSocket = false}) {
    final scheme = webSocket ? (useTls ? 'wss' : 'ws') : (useTls ? 'https' : 'http');
    const invalid = FormatException('请检查 API 主机、端口及 TLS 设置。');
    final raw = normalizedHost;
    if (raw.contains(RegExp(r'[@?#%\s\\]'))) throw invalid;
    final uri = Uri.tryParse('$scheme://$raw');
    if (uri == null || uri.host.isEmpty || uri.port > 65535) throw invalid;
    if (!useTls && !kLoopbackHttpHosts.contains(uri.host)) {
      throw const FormatException('远程 API 主机必须开启 TLS。');
    }
    return uri;
  }

  AppSettings copyWith({
    String? apiKey,
    String? customHost,
    bool? useTls,
    String? liveModel,
    String? restModel,
    String? companionName,
    String? voiceName,
    double? warmthLevel,
    CorrectionStyle? correctionStyle,
    bool? enableContextCompression,
    bool? enableSessionResumption,
    bool? preferDemoMode,
    bool? darkMode,
    int? floorMinutes,
  }) {
    return AppSettings(
      apiKey: apiKey ?? this.apiKey,
      customHost: customHost ?? this.customHost,
      useTls: useTls ?? this.useTls,
      liveModel: liveModel ?? this.liveModel,
      restModel: restModel ?? this.restModel,
      companionName: companionName ?? this.companionName,
      voiceName: voiceName ?? this.voiceName,
      warmthLevel: (warmthLevel ?? this.warmthLevel).clamp(0.0, 1.0),
      correctionStyle: correctionStyle ?? this.correctionStyle,
      enableContextCompression:
          enableContextCompression ?? this.enableContextCompression,
      enableSessionResumption:
          enableSessionResumption ?? this.enableSessionResumption,
      preferDemoMode: preferDemoMode ?? this.preferDemoMode,
      darkMode: darkMode ?? this.darkMode,
      floorMinutes: (floorMinutes ?? this.floorMinutes).clamp(1, 60),
    );
  }

  Map<String, dynamic> toJson({bool includeApiKey = false}) {
    return <String, dynamic>{
      if (includeApiKey) 'apiKey': apiKey,
      'customHost': customHost,
      'useTls': useTls,
      'liveModel': liveModel,
      'restModel': restModel,
      'companionName': companionName,
      'voiceName': voiceName,
      'warmthLevel': warmthLevel,
      'correctionStyle': correctionStyle.name,
      'enableContextCompression': enableContextCompression,
      'enableSessionResumption': enableSessionResumption,
      'preferDemoMode': preferDemoMode,
      'darkMode': darkMode,
      'floorMinutes': floorMinutes,
    };
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final parsedApiKey = (json['apiKey'] ?? '').toString();
    final hasExplicitDemo = json.containsKey('preferDemoMode');
    return AppSettings(
      apiKey: parsedApiKey,
      customHost: (json['customHost'] ?? defaultHost).toString(),
      useTls: json.containsKey('useTls') ? _parseBool(json['useTls']) : true,
      liveModel: (json['liveModel'] ?? defaultLiveModel).toString(),
      restModel: (json['restModel'] ?? defaultRestModel).toString(),
      companionName: (json['companionName'] ?? 'Vela').toString(),
      voiceName: (json['voiceName'] ?? 'Aoede').toString(),
      warmthLevel: _parseDouble(json['warmthLevel'], fallback: 0.78)
          .clamp(0.0, 1.0),
      correctionStyle: CorrectionStyle.fromName(
        json['correctionStyle']?.toString(),
      ),
      enableContextCompression: json.containsKey('enableContextCompression')
          ? _parseBool(json['enableContextCompression'])
          : true,
      enableSessionResumption: json.containsKey('enableSessionResumption')
          ? _parseBool(json['enableSessionResumption'])
          : true,
      preferDemoMode: hasExplicitDemo
          ? _parseBool(json['preferDemoMode'])
          : parsedApiKey.trim().isEmpty,
      darkMode: json.containsKey('darkMode')
          ? _parseBool(json['darkMode'])
          : true,
      floorMinutes: _parseInt(json['floorMinutes'], fallback: 3).clamp(1, 60),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AppSettings &&
        other.apiKey == apiKey &&
        other.customHost == customHost &&
        other.useTls == useTls &&
        other.liveModel == liveModel &&
        other.restModel == restModel &&
        other.companionName == companionName &&
        other.voiceName == voiceName &&
        other.warmthLevel == warmthLevel &&
        other.correctionStyle == correctionStyle &&
        other.enableContextCompression == enableContextCompression &&
        other.enableSessionResumption == enableSessionResumption &&
        other.preferDemoMode == preferDemoMode &&
        other.darkMode == darkMode &&
        other.floorMinutes == floorMinutes;
  }

  @override
  int get hashCode => Object.hash(
    apiKey,
    customHost,
    useTls,
    liveModel,
    restModel,
    companionName,
    voiceName,
    warmthLevel,
    correctionStyle,
    enableContextCompression,
    enableSessionResumption,
    preferDemoMode,
    darkMode,
    floorMinutes,
  );
}

/// Real-time animation & acoustic state driving the Vela Voice Orb.
enum OrbState {
  idle,
  connecting,
  listening,
  thinking,
  speaking,
  reconnecting,
}

/// Result of an instant "How do you say this naturally?" lookup.
@immutable
class HowDoYouSayResult {
  const HowDoYouSayResult({
    required this.chineseInput,
    required this.casualOption,
    required this.polishedOption,
    required this.nuanceTip,
    this.sourceIsDemo = false,
  });

  final String chineseInput;
  final String casualOption;
  final String polishedOption;
  final String nuanceTip;
  final bool sourceIsDemo;
}

/// Diagnostic payload returned by [GeminiRestService.testConnection].
@immutable
class ConnectionTestResult {
  const ConnectionTestResult({
    required this.ok,
    required this.latencyMs,
    required this.message,
    required this.endpoint,
    this.statusCode,
  });

  final bool ok;
  final int latencyMs;
  final String message;
  final String endpoint;
  final int? statusCode;
}

/// Categories of non-intrusive real-time companion micro-notifications.
enum MemoryPulseKind {
  memorySaved,
  vocabHit,
  polishReady,
  floorMet,
  sessionResumed,
}

/// Event emitted on [VelaController.pulseEvents] to drive kinetic micro-toasts.
@immutable
class MemoryPulseEvent {
  const MemoryPulseEvent({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.timestamp,
  });

  final String id;
  final MemoryPulseKind kind;
  final String title;
  final String subtitle;
  final DateTime timestamp;
}

DateTime? _parseDateTime(dynamic raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw;
  return DateTime.tryParse(raw.toString());
}

bool _parseBool(dynamic raw) {
  if (raw is bool) return raw;
  if (raw is int) return raw != 0;
  if (raw is String) {
    final lower = raw.trim().toLowerCase();
    return lower == 'true' || lower == '1';
  }
  return false;
}

int _parseInt(dynamic raw, {int fallback = 0}) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw) ?? fallback;
  return fallback;
}

double _parseDouble(dynamic raw, {double fallback = 0.0}) {
  if (raw is double) return raw;
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw) ?? fallback;
  return fallback;
}
