import 'dart:async';
import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../models/vela_models.dart';

/// Curated interactive conversation themes for Studio Demo Mode.
enum DemoScenario {
  postExamDebrief(
    titleEn: 'Post-Exam Debrief',
    titleZh: '考后复盘松弛聊',
    subtitleZh: '聊聊考完数据库后的清醒状态与节奏延续',
    moodTag: 'Lucid',
    suggestedPrompts: <String>[
      'The database exam felt super clear!',
      'Let us keep this study momentum going',
      'How do I stay resilient this month?',
    ],
  ),
  dailyVent(
    titleEn: 'Daily Vent',
    titleZh: '日常碎碎念吐槽',
    subtitleZh: '无压力倾诉今天的疲惫、拖延或小确幸',
    moodTag: 'Unwind',
    suggestedPrompts: <String>[
      'I keep procrastinating on grad prep',
      'Feeling foggy, keeping my streak light',
      'Hard to articulate my thoughts today',
    ],
  ),
  useTodaysWords(
    titleEn: "Use Today's Words",
    titleZh: '把今日词汇聊出口',
    subtitleZh: '自然穿插 procrastinate / resilient / articulate / overwhelmed',
    moodTag: 'Focused',
    suggestedPrompts: <String>[
      'I procrastinate when feeling overwhelmed',
      'Building a more resilient daily habit',
      'Helps me articulate way more smoothly',
    ],
  ),
  casualSmallTalk(
    titleEn: 'Casual Small Talk',
    titleZh: '深夜咖啡馆闲聊',
    subtitleZh: '像老朋友一样天马行空聊生活、音乐与周末',
    moodTag: 'Warm',
    suggestedPrompts: <String>[
      'A spontaneous weekend trip sounds great',
      'Had an iced Americano way too late',
      'I want my English to sound spontaneous',
    ],
  ),
  roleplayAbroad(
    titleEn: 'Roleplay Abroad',
    titleZh: '海外街角真实对话',
    subtitleZh: '伦敦独立书店 / 咖啡馆里自然和陌生人搭话',
    moodTag: 'Vibrant',
    suggestedPrompts: <String>[
      'One oat flat white, please!',
      'Any cozy cafes around this block?',
      'Could I sit near the 靠窗的座位?',
    ],
  );

  const DemoScenario({
    required this.titleEn,
    required this.titleZh,
    required this.subtitleZh,
    required this.moodTag,
    required this.suggestedPrompts,
  });

  final String titleEn;
  final String titleZh;
  final String subtitleZh;
  final String moodTag;
  final List<String> suggestedPrompts;
}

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

/// Interactive Studio Demo engine allowing full end-to-end conversation,
/// active vocabulary weaving, memory crystallization, Native Polish cards,
/// and bilingual "How do you say…?" assistance with zero API key required.
class DemoCompanionEngine {
  DemoCompanionEngine({
    Duration chunkDelay = const Duration(milliseconds: 22),
  }) : _chunkDelay = chunkDelay;

  final Duration _chunkDelay;
  final Uuid _uuid = const Uuid();

  /// Returns a warm, context-aware opening greeting for the selected scenario.
  String buildOpeningGreeting({
    required DemoScenario scenario,
    required AppSettings settings,
    required List<MemoryItem> memories,
    required List<VocabItem> activeVocab,
  }) {
    final name = settings.companionName.trim().isEmpty
        ? 'Vela'
        : settings.companionName.trim();
    final hasDbMemory = memories.any(
      (m) => m.title.contains('数据库') || m.content.contains('数据库'),
    );
    final activeWords = activeVocab.take(2).map((v) => v.word).join('" or "');

    switch (scenario) {
      case DemoScenario.postExamDebrief:
        return hasDbMemory
            ? "Hey, I'm $name. Still thinking about how clear-headed you sounded right after that database exam—how's your energy holding up today?"
            : "Hey, I'm $name. Sounds like you just came off a big study sprint—how's your head feeling now that the pressure lifted a bit?";
      case DemoScenario.dailyVent:
        return "Hey—no textbook questions, no grading tonight. What's been sitting on your mind today? Vent in English, or throw in Chinese whenever a word slips.";
      case DemoScenario.useTodaysWords:
        final cue = activeWords.isNotEmpty
            ? 'Whenever it fits, see if you can drop "$activeWords" into the mix.'
            : 'Let us weave a few expressive words into normal conversation.';
        return "Alright, quick warm-up chat. $cue What’s one thing in your week that felt unexpectedly tricky or surprisingly smooth?";
      case DemoScenario.casualSmallTalk:
        return "Late-night coffee mood activated. If you had zero deadlines for the next 24 hours, what's the very first thing you'd do?";
      case DemoScenario.roleplayAbroad:
        return "Morning! Welcome in—we just pulled a fresh batch of espresso beans from Ethiopia. What can I get started for you today, or are you still waking up?";
    }
  }

  /// Generates an intelligent, natural English reply tailored to user input,
  /// matched active vocabulary, mixed Chinese code-switching, and scenario.
  String craftReply({
    required String userText,
    required DemoScenario scenario,
    required List<String> matchedVocab,
    required int turnIndex,
    required CorrectionStyle correctionStyle,
  }) {
    final lower = userText.toLowerCase();
    final hasChinese = RegExp(r'[\u4e00-\u9fff]').hasMatch(userText);

    String baseReply;

    if (matchedVocab.isNotEmpty) {
      final hit = matchedVocab.first;
      baseReply = _replyForVocabHit(hit, lower, scenario);
    } else if (hasChinese) {
      baseReply = _replyForMixedChinese(userText);
    } else if (lower.contains('database') ||
        lower.contains('exam') ||
        lower.contains('review') ||
        lower.contains('study')) {
      baseReply =
          "That post-exam clarity is rare—it's like your brain finally stops fighting the noise and just runs clean. Are you giving yourself a real breather tonight, or gently rolling into grad prep?";
    } else if (lower.contains('coffee') ||
        lower.contains('flat white') ||
        lower.contains('cafe') ||
        lower.contains('window')) {
      baseReply =
          "One oat flat white coming right up—and yes, that corner seat by the window is all yours! If you're wandering afterward, there's a quiet second-hand bookshop two blocks down that locals love.";
    } else if (lower.contains('tired') ||
        lower.contains('foggy') ||
        lower.contains('streak') ||
        lower.contains('light')) {
      baseReply =
          "Honestly, showing up on a foggy day counts double. Even a three-minute chat keeps the habit warm—you don't need peak energy every single night to stay consistent.";
    } else if (lower.contains('weekend') ||
        lower.contains('trip') ||
        lower.contains('music') ||
        lower.contains('movie')) {
      baseReply =
          "Ooh, I love that vibe. A spontaneous reset where nobody expects anything from you for forty-eight hours hits different. Would you go somewhere coastal and quiet, or a buzzing city street?";
    } else {
      final rotating = <String>[
        "I totally hear you on that. When you step back and say it out loud in English, does it feel lighter than keeping it looping in your head?",
        "That actually makes a ton of sense—and your pacing sounds super natural right there. What part of it feels most worth protecting this week?",
        "Love how candid that is. If you had to sum up the mood of today in one phrase, would you call it steady, chaotic, or quietly hopeful?",
        "Right? Real life is never as neat as a study plan. Speaking of which, what's one tiny win today you haven't given yourself credit for yet?",
      ];
      baseReply = rotating[turnIndex % rotating.length];
    }

    if (correctionStyle == CorrectionStyle.strictNative &&
        userText.trim().split(RegExp(r'\s+')).length >= 5) {
      return '$baseReply (Native phrasing tip: try keeping clauses crisp with contractions like "I\'ve been" or "it felt" to sound even smoother.)';
    }
    return baseReply;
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

  /// Detects which vocabulary items the user naturally used (including common
  /// English inflections like -ing / -ed / -s / -ly / resilience).
  List<VocabItem> detectUsedVocabulary(
    String userText,
    List<VocabItem> vocabList,
  ) {
    final normalized = userText.toLowerCase();
    final hits = <VocabItem>[];
    for (final item in vocabList) {
      final word = item.word.trim().toLowerCase();
      if (word.length < 3) continue;
      final stem = word.endsWith('e') && word.length > 4
          ? word.substring(0, word.length - 1)
          : word;
      final pattern = RegExp(
        '\\b(${RegExp.escape(word)}|${RegExp.escape(stem)}(?:s|es|ed|ing|ly|ce|cy|tion)?)\\b',
        caseSensitive: false,
      );
      if (pattern.hasMatch(normalized)) {
        hits.add(item);
      }
    }
    return hits;
  }

  /// Crystallizes 1–2 realistic long-term memories from a completed Demo chat.
  List<MemoryItem> extractDemoMemories({
    required List<TranscriptTurn> transcript,
    required List<MemoryItem> existingMemories,
    required DemoScenario scenario,
    required String sourceEpisodeId,
  }) {
    final userTurns = transcript
        .where((t) => t.isUser && t.text.trim().isNotEmpty)
        .toList();
    if (userTurns.isEmpty) return const <MemoryItem>[];

    final combined = userTurns.map((t) => t.text).join(' ').toLowerCase();
    final now = DateTime.now();
    final candidates = <MemoryItem>[];

    if (combined.contains('procrastinat') || combined.contains('overwhelm')) {
      candidates.add(
        MemoryItem(
          id: 'mem_${_uuid.v4()}',
          title: '面对庞大任务容易先拖延',
          content:
              '当复习章节看起来很庞大时会感到压力过载并短暂拖延，把目标拆小成 3 分钟保底后能更快进入状态。',
          category: MemoryCategory.goalsAndHabits,
          pinned: false,
          createdAt: now,
          updatedAt: now,
          sourceEpisodeId: sourceEpisodeId,
        ),
      );
    }

    if (combined.contains('coffee') ||
        combined.contains('cafe') ||
        combined.contains('bookshop') ||
        scenario == DemoScenario.roleplayAbroad) {
      candidates.add(
        MemoryItem(
          id: 'mem_${_uuid.v4()}',
          title: '喜欢在海外咖啡馆场景练自然搭话',
          content:
              '很享受咖啡馆点单与自然闲聊类的真实海外语境，渴望在陌生环境里松弛地用英语和人交流。',
          category: MemoryCategory.preferences,
          pinned: false,
          createdAt: now,
          updatedAt: now,
          sourceEpisodeId: sourceEpisodeId,
        ),
      );
    }

    if (candidates.isEmpty) {
      final snippet = userTurns.last.text.trim();
      final clipped = snippet.length > 56
          ? '${snippet.substring(0, 56)}…'
          : snippet;
      candidates.add(
        MemoryItem(
          id: 'mem_${_uuid.v4()}',
          title: '${scenario.titleZh} · 新生活片段',
          content: '在「${scenario.titleZh}」对话中自然分享了近况：“$clipped”，口语表达节奏更从容。',
          category: MemoryCategory.lifeAndStudy,
          pinned: false,
          createdAt: now,
          updatedAt: now,
          sourceEpisodeId: sourceEpisodeId,
        ),
      );
    }

    // Deduplicate against existing memory titles.
    final existingTitles = existingMemories.map((m) => m.title).toSet();
    final unique = candidates
        .where((c) => !existingTitles.contains(c.title))
        .take(2)
        .toList();

    if (unique.isEmpty) {
      return <MemoryItem>[
        MemoryItem(
          id: 'mem_${_uuid.v4()}',
          title: '今日口语连贯练习新进展',
          content:
              '完成了 ${userTurns.length} 轮连续英文表达（主题：${scenario.titleEn}），保持了轻松不断的开口习惯。',
          category: MemoryCategory.englishStyle,
          pinned: false,
          createdAt: now,
          updatedAt: now,
          sourceEpisodeId: sourceEpisodeId,
        ),
      ];
    }

    return unique;
  }

  /// Generates 1–2 concrete Native Polish cards tailored to the user's turns.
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

      if (lower.contains('cannot') || lower.contains("can't articulate")) {
        cards.add(
          NativePolishCard(
            id: 'polish_${_uuid.v4()}',
            youSaid: text,
            nativeWay:
                "I know exactly what I mean—I just can't quite put it into words yet.",
            whyBetter:
                '"put it into words" 比直说 articulate 更贴近日常朋友聊天的口语温度。',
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
                "My head's a bit foggy today, so I'm just keeping my streak alive.",
            whyBetter:
                '用 "My head\'s a bit foggy" + "keeping my streak alive" 自然地道且不显得生硬。',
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
                "I kept putting it off all afternoon, and now it's catching up with me.",
            whyBetter:
                '口语里交替使用 "put it off" 和 "procrastinate" 会更有母语层次感。',
            saved: false,
            createdAt: now,
          ),
        );
      }

      if (cards.length >= 2) break;
    }

    if (cards.isEmpty) {
      final sample = userTurns.first.text.trim();
      cards.add(
        NativePolishCard(
          id: 'polish_${_uuid.v4()}',
          youSaid: sample,
          nativeWay:
              "Honestly, I'm just trying to stay in a steady rhythm without burning myself out.",
          whyBetter:
              '在句首加上 "Honestly," 并使用 "burn myself out"，让整句话瞬间拥有母语对话感。',
          saved: false,
          createdAt: now,
        ),
      );
    }

    return cards;
  }

  /// Summarizes a completed Demo session into a [ConversationEpisode].
  ConversationEpisode buildDemoEpisode({
    bool live = false,
    required String episodeId,
    required DemoScenario scenario,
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
      title: live ? 'English conversation' : scenario.titleEn,
      summary:
          live ? 'Completed a $userTurns-turn conversation.$vocabNote' :
          'Completed a $userTurns-turn ${scenario.titleEn.toLowerCase()} chat in Studio Demo mode.$vocabNote',
      moodTag: live ? 'Conversation' : scenario.moodTag,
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
      casualOption:
          "Honestly, it's kind of hard to put into words, you know?",
      polishedOption:
          "I'm still trying to articulate how that felt—it was a mix of everything.",
      nuanceTip: '填入 Gemini API Key 后，可对任意中文句实时生成专属双版本地道口语。',
      sourceIsDemo: true,
    );
  }

  String _replyForVocabHit(String word, String lower, DemoScenario scenario) {
    switch (word.toLowerCase()) {
      case 'procrastinate':
        return "Ooh, calling out your own procrastination is half the battle—nice phrasing too. When you catch yourself procrastinating, what's the smallest two-minute trigger that pulls you back in?";
      case 'resilient':
        return "Yes! 'Resilient' is the exact right word—it's not about never slipping, it's about bouncing back without guilt. What's helped you stay resilient this week?";
      case 'articulate':
        return "You articulated that way clearer than you think! Honestly, fluent speakers pause and search for words all the time—what matters is keeping your rhythm relaxed.";
      case 'overwhelmed':
        return "Totally valid to feel overwhelmed when everything piles up at once. Let's shrink it down—if you only had to finish one tiny thing tonight, what would it be?";
      case 'spontaneous':
        return "That's the sweet spot—spontaneous, unscripted English that actually sounds like you. Keep leaning into whatever pops into your head first!";
      case 'momentum':
        return "Riding that momentum is everything! Once a good streak gets rolling, protecting it with a light three-minute floor feels almost effortless.";
      default:
        return "Nice use of '$word'—it landed super naturally in that sentence! Tell me more about how that's been playing out for you.";
    }
  }

  String _replyForMixedChinese(String userText) {
    if (userText.contains('靠窗')) {
      return "You're looking for 'a window seat' or 'a table by the window'—super natural! Go right ahead, that sunny spot by the window is free.";
    }
    if (userText.contains('摆烂')) {
      return "Haha, in casual English you could say 'I'm totally calling it a day' or 'I'm just coasting today.' Honestly, everyone needs a coasting day once in a while—what wore you out?";
    }
    if (userText.contains('拖延')) {
      return "You can say 'I've been putting it off' or 'my procrastination kicked in.' Happens to the best of us—what task are you dodging right now?";
    }
    return "No worries at all mixing in Chinese—I caught exactly what you meant! Try phrasing it simply in English like 'I just want to take it easy and stay steady.' Keep going, I'm listening.";
  }

  static const List<_OfflinePhraseEntry> _offlinePhrasebook =
      <_OfflinePhraseEntry>[
        _OfflinePhraseEntry(
          keywords: <String>['摆烂', '躺平'],
          casual: "I'm honestly just coasting today.",
          polished:
              "I've decided to take my foot off the gas and recharge today.",
          tip: '"coasting" 精准传达“先松弛划水一下”，比直译更有松弛感。',
        ),
        _OfflinePhraseEntry(
          keywords: <String>['拖延', '不想动'],
          casual: "I've been putting this off all afternoon.",
          polished: "My procrastination really kicked in before I got started.",
          tip: '口语常用 "put it off"，书面或强调习惯时用 "procrastination"。',
        ),
        _OfflinePhraseEntry(
          keywords: <String>['空白', '忘词', '卡壳', '想不起来'],
          casual: "Sorry, my mind just went blank for a second.",
          polished: "The exact word is right on the tip of my tongue.",
          tip: '卡壳救场神句！说出来立刻化解尴尬，老外天天用。',
        ),
        _OfflinePhraseEntry(
          keywords: <String>['松了一口气', '考完', '解脱'],
          casual: "Such a huge weight off my shoulders!",
          polished: "Walking out of that exam felt like a massive exhale.",
          tip: '"weight off my shoulders" 是最地道的“如释重负”。',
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
          tip: '咖啡馆或餐厅直接说 "grab a table by the window" 最地道。',
        ),
        _OfflinePhraseEntry(
          keywords: <String>['凑合', '将就', '还行'],
          casual: "It's nothing fancy, but it gets the job done.",
          polished: "It's decent enough for what I need right now.",
          tip: '"gets the job done" 精准表达“虽然简单但够用了”。',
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
