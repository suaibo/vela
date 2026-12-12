import 'dart:async';
import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../models/vela_models.dart';

/// Chunk emitted during simulated real-time voice/text streaming.
class DemoStreamChunk {
  const DemoStreamChunk({
    required this.accumulatedText,
    required this.amplitude,
    required this.isFinal,
  });

  final String accumulatedText;
  final double amplitude;
  final bool isFinal;
}

/// Scripted replies and a limited local phrasebook for the text demo.
class DemoCompanionEngine {
  DemoCompanionEngine({
    Duration chunkDelay = const Duration(milliseconds: 22),
  }) : _chunkDelay = chunkDelay;

  final Duration _chunkDelay;
  final Uuid _uuid = const Uuid();

  String buildOpeningGreeting() => "What's on your mind?";

  /// Local examples only. Live uses the user's own topics and selected words.
  String craftReply({
    required String userText,
    required List<String> matchedVocab,
    required int turnIndex,
  }) {
    final lower = userText.toLowerCase();
    if (lower.contains('拖延') || lower.contains('拖到') || lower.contains('一直没去')) {
      return 'What made you put it off?';
    }
    if (lower.contains('coffee') || lower.contains('咖啡')) {
      return 'What did you order?';
    }
    if (lower.contains('trip') || lower.contains('旅行')) {
      return 'Where are you headed?';
    }
    if (lower.contains('tired') || lower.contains('好累')) {
      return 'Long day?';
    }
    if (lower.contains('exam') || lower.contains('考试')) {
      return 'How did it go?';
    }
    if (matchedVocab.isNotEmpty) {
      switch (matchedVocab.first.toLowerCase()) {
        case 'procrastinate':
          return 'What have you been putting off?';
        case 'overwhelmed':
          return "What's taking up most of your time?";
        case 'articulate':
          return 'What were you trying to say?';
      }
    }
    const followUps = [
      'What happened next?',
      'How did that turn out?',
      'What do you want to do about it?',
    ];
    return followUps[turnIndex % followUps.length];
  }

  /// Streams a companion reply character-by-character with natural punctuation
  /// prosody pauses and an organic vocal amplitude envelope.
  Stream<DemoStreamChunk> streamReply(String fullReply) async* {
    final trimmed = fullReply.trim();
    if (trimmed.isEmpty) {
      yield const DemoStreamChunk(
        accumulatedText: '',
        amplitude: 0.0,
        isFinal: true,
      );
      return;
    }

    final chars = trimmed.runes.map(String.fromCharCode).toList(growable: false);
    final buffer = StringBuffer();

    for (var i = 0; i < chars.length; i++) {
      final ch = chars[i];
      buffer.write(ch);

      final isLast = i == chars.length - 1;
      final isStrongPunct =
          ch == '.' || ch == '?' || ch == '!' || ch == '—';
      final isSoftPunct = ch == ',' || ch == ';' || ch == ':';
      final isWhitespace = ch.trim().isEmpty;

      double amp;
      if (isLast) {
        amp = 0.0;
      } else if (isStrongPunct || isSoftPunct) {
        amp = 0.14;
      } else if (isWhitespace) {
        amp = 0.28;
      } else {
        final phase = i * 0.24;
        final wave =
            0.54 + 0.22 * math.sin(phase) + 0.12 * math.cos(phase * 1.73);
        amp = wave.clamp(0.28, 0.86);
      }

      yield DemoStreamChunk(
        accumulatedText: buffer.toString(),
        amplitude: amp,
        isFinal: isLast,
      );

      if (!isLast && _chunkDelay > Duration.zero) {
        final baseUs = _chunkDelay.inMicroseconds;
        final delayUs = isStrongPunct
            ? (baseUs * 6.0).round()
            : (isSoftPunct
                  ? (baseUs * 3.5).round()
                  : (isWhitespace ? (baseUs * 0.65).round() : baseUs));
        await Future<void>.delayed(Duration(microseconds: delayUs));
      }
    }
  }

  // Approximate vocab_practice.observe locally. Matches remain mentions.
  static final _quoted = RegExp(r'“[^”]*(?:”|$)|"[^"]*(?:"|$)|「[^」]*(?:」|$)');
  static final _reading = RegExp(
    r'(?:例句|原句|课文|短信|消息)(?:上|里)?(?:写着|写道|是)?\s*[:：]'
    r'|\b(?:message|text|email|book|example|sentence)\b[^.!?：:\n]{0,60}\b(?:reads?|says?)\s*[:：]',
  );
  static final _question = RegExp(
    r'什么意思|什么叫|怎么(?:说|读|拼)|啥意思|这个词|这个短语'
    r'|\b(?:meaning|pronounce|spell|translate|definition|the word|the phrase)\b'
    r'|\bwhat\b.*\bmeans?\b',
  );
  static final _putOff = RegExp(
    r'\b(?:put|puts|putting)\s+(?:(?:it|them|(?:the|my|our|that|this)\s+'
    r'(?:(?:follow[- ]up|annual|medical|next|weekly|final)\s+){0,2}'
    r'(?:appointment|checkup|meeting|decision|registration|exam|trip))\s+)?off\b',
  );
  static final _personalPassive = RegExp(
    r'\b(?:i|we|you|they|he|she)\s+(?:was|were|is|are|am|got|felt|have been|had been)'
    r'\s+(?:(?:really|quite|rather|so|very)\s+)?put off by\b',
  );

  List<VocabItem> detectUsedVocabulary(
    String userText,
    List<VocabItem> vocabList,
  ) {
    final visible = userText.toLowerCase().replaceAll(_quoted, ' ');
    final sentences = visible.split(_reading).first
        .split(RegExp(r'[.!?。！？；;\n]+'))
        .where((s) => s.trim().isNotEmpty && !_question.hasMatch(s))
        .toList();
    if (sentences.isEmpty) return [];
    final hits = <VocabItem>[];
    for (final item in vocabList) {
      final word = item.word.trim().toLowerCase();
      if (word.length < 3) continue;
      final stem = word.endsWith('e') && word.length > 4
          ? word.substring(0, word.length - 1)
          : word;
      final pattern = word == 'put off' ? _putOff : RegExp(
        '\\b(${RegExp.escape(word)}|${RegExp.escape(stem)}(?:s|es|ed|ing|ly|ce|cy|tion)?)\\b',
        caseSensitive: false,
      );
      final postpone = word == 'put off' &&
          RegExp(r'推迟|推延|延期|延迟|拖延|暂缓|postpone|delay').hasMatch(item.meaningZh) &&
          !RegExp(r'反感|厌恶|却步|劝退').hasMatch(item.meaningZh);
      if (sentences.any((s) => pattern.hasMatch(
          postpone ? s.replaceAll(_personalPassive, ' ') : s))) {
        hits.add(item);
      }
    }
    return hits;
  }

  /// A topic alone does not establish a preference, habit or exam schedule.
  List<MemoryItem> extractDemoMemories({
    required List<TranscriptTurn> transcript,
    required List<MemoryItem> existingMemories,
    required String sourceEpisodeId,
  }) {
    final userTurns = transcript
        .where((t) => t.isUser && t.text.trim().isNotEmpty)
        .toList();
    if (userTurns.isEmpty) return const <MemoryItem>[];

    final combined = userTurns.map((t) => t.text).join(' ').toLowerCase();
    final now = DateTime.now();
    final topics = <String>[
      if (combined.contains('procrastinat') || combined.contains('拖延')) '拖延',
      if (combined.contains('coffee') || combined.contains('咖啡')) '咖啡',
      if (combined.contains('trip') || combined.contains('旅行')) '旅行',
    ];
    final existingTitles = existingMemories.map((m) => m.title).toSet();
    return [
      for (final topic in topics.take(2))
        if (!existingTitles.contains('聊过的话题 · $topic'))
          MemoryItem(
            id: 'mem_${_uuid.v4()}',
            title: '聊过的话题 · $topic',
            content: '在文字演示中提到了$topic。',
            category: MemoryCategory.lifeAndStudy,
            pinned: false,
            createdAt: now,
            updatedAt: now,
            sourceEpisodeId: sourceEpisodeId,
          ),
    ];
  }

  /// Skip turns for which the local demo has no related suggestion.
  List<NativePolishCard> generateDemoPolishCards({
    required List<TranscriptTurn> transcript,
  }) {
    final userTurns = transcript
        .where((t) => t.isUser && t.text.trim().isNotEmpty)
        .toList();
    if (userTurns.isEmpty) return const <NativePolishCard>[];

    final now = DateTime.now();
    final cards = <NativePolishCard>[];

    for (final turn in userTurns) {
      final text = turn.text.trim();
      final lower = text.toLowerCase();

      if (lower.contains('cannot articulate') || lower.contains("can't articulate")) {
        cards.add(
          NativePolishCard(
            id: 'polish_${_uuid.v4()}',
            youSaid: text,
            nativeWay:
                "I can't quite put it into words.",
            whyBetter:
                'put it into words 表示把想法说出来。',
            saved: false,
            createdAt: now,
          ),
        );
      } else if (lower.contains('very tired') || lower.contains('foggy')) {
        cards.add(
          NativePolishCard(
            id: 'polish_${_uuid.v4()}',
            youSaid: text,
            nativeWay:
                lower.contains('foggy') ? "My head's a bit foggy." : "I'm worn out.",
            whyBetter:
                'foggy 指脑子不清醒，worn out 指很累。',
            saved: false,
            createdAt: now,
          ),
        );
      } else if (lower.contains('procrastinat')) {
        cards.add(
          NativePolishCard(
            id: 'polish_${_uuid.v4()}',
            youSaid: text,
            nativeWay:
                "I keep putting it off.",
            whyBetter:
                'put it off 指把一件事往后拖。',
            saved: false,
            createdAt: now,
          ),
        );
      }

      if (cards.length >= 2) break;
    }

    return cards;
  }

  /// Summarizes a completed Demo session into a [ConversationEpisode].
  ConversationEpisode buildDemoEpisode({
    bool live = false,
    required String episodeId,
    required List<TranscriptTurn> transcript,
    required DateTime startedAt,
    required int durationSeconds,
    required int memoriesCount,
    required int polishCount,
  }) {
    final userTurns = transcript.where((t) => t.isUser).length;
    final usedVocab = transcript
        .expand((t) => t.highlightedVocab)
        .toSet()
        .toList();
    final vocabNote = usedVocab.isNotEmpty
        ? ' Naturally wove in: ${usedVocab.join(', ')}.'
        : '';

    return ConversationEpisode(
      id: episodeId,
      title: live ? 'English conversation' : '文字演示',
      summary: live
          ? 'Completed a $userTurns-turn conversation.$vocabNote'
          : '共 $userTurns 轮${usedVocab.isEmpty ? '' : ' · ${usedVocab.join(', ')}'}',
      moodTag: live ? 'Conversation' : 'Demo',
      startedAt: startedAt,
      durationSeconds: durationSeconds,
      turnCount: userTurns,
      memoriesExtractedCount: memoriesCount,
      polishCardsCount: polishCount,
    );
  }

  /// Instant offline "How do you say…?" phrasebook for Demo Mode or fallback.
  HowDoYouSayResult howDoYouSayOffline(String chinesePhrase) {
    final trimmed = chinesePhrase.trim();
    for (final entry in _offlinePhrasebook) {
      if (entry.keywords.any((k) => trimmed.contains(k))) {
        return HowDoYouSayResult(
          chineseInput: trimmed,
          casualOption: entry.casual,
          polishedOption: entry.polished,
          nuanceTip: entry.tip,
          sourceIsDemo: true,
        );
      }
    }

    return HowDoYouSayResult(
      chineseInput: trimmed,
      casualOption: '',
      polishedOption: '',
      nuanceTip: '本地词库没有这句话。连接 Gemini 后再试。',
      sourceIsDemo: true,
    );
  }

  static const List<_OfflinePhraseEntry> _offlinePhrasebook =
      <_OfflinePhraseEntry>[
        _OfflinePhraseEntry(
          keywords: <String>['摆烂', '躺平'],
          casual: "I'm honestly just coasting today.",
          polished:
              "I've decided to take my foot off the gas and recharge today.",
          tip: 'coasting 指暂时不太费力。',
        ),
        _OfflinePhraseEntry(
          keywords: <String>['拖延', '不想动'],
          casual: "I've been putting this off all afternoon.",
          polished: "My procrastination really kicked in before I got started.",
          tip: '口语常用 "put it off"，书面或强调习惯时用 "procrastination"。',
        ),
        _OfflinePhraseEntry(
          keywords: <String>['空白', '忘词', '卡壳', '想不起'],
          casual: "Sorry, my mind just went blank for a second.",
          polished: "The exact word is right on the tip of my tongue.",
          tip: 'on the tip of my tongue 指话到嘴边却想不起那个词。',
        ),
        _OfflinePhraseEntry(
          keywords: <String>['松了一口气', '解脱'],
          casual: "Such a huge weight off my shoulders!",
          polished: "It's a relief to have that behind me.",
          tip: 'a weight off my shoulders 指卸下了负担。',
        ),
        _OfflinePhraseEntry(
          keywords: <String>['找回状态', '进入状态', '清醒'],
          casual: "I finally got back into the groove.",
          polished: "Everything clicked and I slipped right into flow.",
          tip: '"get back into the groove" 形容找回节奏感非常自然。',
        ),
        _OfflinePhraseEntry(
          keywords: <String>['社恐', '紧张'],
          casual: "My social battery is completely drained.",
          polished: "I get a little awkward when I have to make small talk.",
          tip: '年轻人表达“社恐/没电了”最爱说 "social battery is drained"。',
        ),
        _OfflinePhraseEntry(
          keywords: <String>['太卷', '内卷', '压力大'],
          casual: "Everything feels insanely competitive lately.",
          polished:
              "The pace has been relentless—everyone's grinding nonstop.",
          tip: '用 "insanely competitive" 或 "relentless" 自然传达“太卷”。',
        ),
        _OfflinePhraseEntry(
          keywords: <String>['共情', '懂你', '有同感'],
          casual: "I feel that on a whole different level.",
          polished: "That resonates with me so much.",
          tip: '朋友聊天用 "I feel that"，深度聊天用 "resonates with me"。',
        ),
        _OfflinePhraseEntry(
          keywords: <String>['靠窗', '座位'],
          casual: "Could we grab a table by the window?",
          polished: "Do you happen to have a window seat open?",
          tip: 'a table by the window 指靠窗的桌子。',
        ),
        _OfflinePhraseEntry(
          keywords: <String>['凑合', '将就', '还行'],
          casual: "It's nothing fancy, but it gets the job done.",
          polished: "It's decent enough for what I need right now.",
          tip: 'gets the job done 表示够用。',
        ),
      ];
}

class _OfflinePhraseEntry {
  const _OfflinePhraseEntry({
    required this.keywords,
    required this.casual,
    required this.polished,
    required this.tip,
  });

  final List<String> keywords;
  final String casual;
  final String polished;
  final String tip;
}
