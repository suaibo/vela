import '../models/vela_models.dart';

/// Thoughtful, grounded initial seed data so Vela feels alive and relatable
/// from the very first conversation (all entries are editable and deletable).
abstract final class VelaSeedData {
  static List<MemoryItem> memories([DateTime? reference]) {
    final now = reference ?? DateTime.now();
    return <MemoryItem>[
      MemoryItem(
        id: 'seed_mem_db_exam',
        title: '数据库考试',
        content: '考前那几天很专注，想找回那种状态。',
        category: MemoryCategory.lifeAndStudy,
        pinned: true,
        createdAt: now.subtract(const Duration(days: 2, hours: 5)),
        updatedAt: now.subtract(const Duration(days: 2, hours: 5)),
        sourceEpisodeId: 'seed_ep_db_exhale',
      ),
      MemoryItem(
        id: 'seed_mem_kaoyan_rhythm',
        title: '考研期间的英语练习',
        content: '每天背几个词，再聊几分钟。',
        category: MemoryCategory.goalsAndHabits,
        pinned: true,
        createdAt: now.subtract(const Duration(days: 5)),
        updatedAt: now.subtract(const Duration(days: 1, hours: 3)),
        sourceEpisodeId: 'seed_ep_midnight_momentum',
      ),
      MemoryItem(
        id: 'seed_mem_natural_fluency',
        title: '口语目标',
        content: '想用英语聊日常、讲笑话。',
        category: MemoryCategory.goalsAndHabits,
        pinned: true,
        createdAt: now.subtract(const Duration(days: 6)),
        updatedAt: now.subtract(const Duration(days: 6)),
      ),
      MemoryItem(
        id: 'seed_mem_daily_vent',
        title: '喜欢聊什么',
        content: '比起模拟考题，更喜欢吐槽今天的事。',
        category: MemoryCategory.preferences,
        pinned: false,
        createdAt: now.subtract(const Duration(days: 4)),
        updatedAt: now.subtract(const Duration(days: 4)),
      ),
      MemoryItem(
        id: 'seed_mem_code_switch',
        title: '纠错偏好',
        content: '卡壳时先用中文，聊完再看怎么改。',
        category: MemoryCategory.englishStyle,
        pinned: true,
        createdAt: now.subtract(const Duration(days: 6, hours: 2)),
        updatedAt: now.subtract(const Duration(days: 3)),
      ),
    ];
  }

  static List<VocabItem> vocab([DateTime? reference]) {
    final now = reference ?? DateTime.now();
    return <VocabItem>[
      VocabItem(
        id: 'seed_voc_procrastinate',
        word: 'procrastinate',
        phonetic: '/prəˈkræstɪneɪt/',
        meaningZh: '拖延；把该做的事一拖再拖',
        exampleEn:
            'I usually procrastinate for an hour before I finally get into flow.',
        activeToday: true,
        status: VocabStatus.queued,
        spokenCount: 0,
        createdAt: now.subtract(const Duration(days: 4)),
      ),
      VocabItem(
        id: 'seed_voc_resilient',
        word: 'resilient',
        phonetic: '/rɪˈzɪliənt/',
        meaningZh: '有韧性的；受挫后很快恢复的',
        exampleEn:
            'Keeping a three-minute floor every day makes my study habit way more resilient.',
        activeToday: true,
        status: VocabStatus.queued,
        spokenCount: 0,
        createdAt: now.subtract(const Duration(days: 4)),
      ),
      VocabItem(
        id: 'seed_voc_articulate',
        word: 'articulate',
        phonetic: '/ɑːrˈtɪkjəleɪt/',
        meaningZh: '清晰表达；口齿伶俐地阐述',
        exampleEn:
            'Sometimes I know the idea in my head, I just need help to articulate it naturally.',
        activeToday: true,
        status: VocabStatus.queued,
        spokenCount: 0,
        createdAt: now.subtract(const Duration(days: 3)),
      ),
      VocabItem(
        id: 'seed_voc_overwhelmed',
        word: 'overwhelmed',
        phonetic: '/ˌoʊvərˈwelmd/',
        meaningZh: '被压得喘不过气；信息/压力过载的',
        exampleEn:
            'When the reading list gets huge, I feel overwhelmed unless I break it down.',
        activeToday: true,
        status: VocabStatus.queued,
        spokenCount: 0,
        createdAt: now.subtract(const Duration(days: 3)),
      ),
      VocabItem(
        id: 'seed_voc_spontaneous',
        word: 'spontaneous',
        phonetic: '/spɑːnˈteɪniəs/',
        meaningZh: '自然随性的；即兴不刻意排练的',
        exampleEn:
            'I want my spoken English to sound spontaneous rather than rehearsed.',
        activeToday: false,
        status: VocabStatus.queued,
        spokenCount: 0,
        createdAt: now.subtract(const Duration(days: 2)),
      ),
      VocabItem(
        id: 'seed_voc_momentum',
        word: 'momentum',
        phonetic: '/moʊˈmentəm/',
        meaningZh: '势头；顺势而行的惯性与节奏感',
        exampleEn:
            'After finishing my database exam, I want to carry that momentum into grad prep.',
        activeToday: false,
        status: VocabStatus.spokenInChat,
        spokenCount: 2,
        createdAt: now.subtract(const Duration(days: 5)),
      ),
    ];
  }

  static List<NativePolishCard> polishCards([DateTime? reference]) {
    final now = reference ?? DateTime.now();
    return <NativePolishCard>[
      NativePolishCard(
        id: 'seed_polish_1',
        youSaid: 'After the database exam, my brain is very clear and relaxed.',
        nativeWay:
            'Walking out of that database exam, my head felt strangely clear and light.',
        whyBetter: '用 walking out of 交代时间，felt clear 描述当时的感受。',
        saved: true,
        createdAt: now.subtract(const Duration(days: 2, hours: 4)),
      ),
      NativePolishCard(
        id: 'seed_polish_2',
        youSaid:
            'Today I did not study much, I just want to keep my habit not broken.',
        nativeWay:
            'I kept it light today—I just didn’t want to break my streak.',
        whyBetter: 'keep it light 表示少练一点，break my streak 表示中断连续打卡。',
        saved: false,
        createdAt: now.subtract(const Duration(days: 1, hours: 2)),
      ),
    ];
  }

  static List<ConversationEpisode> episodes([DateTime? reference]) {
    final now = reference ?? DateTime.now();
    return <ConversationEpisode>[
      ConversationEpisode(
        id: 'seed_ep_db_exhale',
        title: 'After the database exam',
        summary: 'We talked about staying focused after exams.',
        moodTag: 'Lucid',
        startedAt: now.subtract(const Duration(days: 2, hours: 5)),
        durationSeconds: 425,
        turnCount: 9,
        memoriesExtractedCount: 1,
        polishCardsCount: 1,
      ),
      ConversationEpisode(
        id: 'seed_ep_midnight_momentum',
        title: 'A short study break',
        summary: 'We talked about keeping up a daily habit during exam prep.',
        moodTag: 'Steady',
        startedAt: now.subtract(const Duration(days: 1, hours: 3)),
        durationSeconds: 260,
        turnCount: 6,
        memoriesExtractedCount: 1,
        polishCardsCount: 1,
      ),
    ];
  }

  /// Last 7 calendar days ending today:
  /// Days -6..-1 establish an authentic, motivating floor streak,
  /// while today begins fresh at 0s so the user's first session can trigger
  /// the live Floor Goal celebration!
  static List<DailyProgress> dailyProgress([DateTime? reference]) {
    final today = reference ?? DateTime.now();
    final baseDay = DateTime(today.year, today.month, today.day);
    return <DailyProgress>[
      DailyProgress(
        dateKey: DailyProgress.formatDateKey(
          baseDay.subtract(const Duration(days: 6)),
        ),
        spokenSeconds: 215,
        turnsCount: 5,
        floorMet: true,
        fullFlowMet: false,
      ),
      DailyProgress(
        dateKey: DailyProgress.formatDateKey(
          baseDay.subtract(const Duration(days: 5)),
        ),
        spokenSeconds: 0,
        turnsCount: 0,
        floorMet: false,
        fullFlowMet: false,
      ),
      DailyProgress(
        dateKey: DailyProgress.formatDateKey(
          baseDay.subtract(const Duration(days: 4)),
        ),
        spokenSeconds: 310,
        turnsCount: 7,
        floorMet: true,
        fullFlowMet: false,
      ),
      DailyProgress(
        dateKey: DailyProgress.formatDateKey(
          baseDay.subtract(const Duration(days: 3)),
        ),
        spokenSeconds: 785,
        turnsCount: 14,
        floorMet: true,
        fullFlowMet: true,
      ),
      DailyProgress(
        dateKey: DailyProgress.formatDateKey(
          baseDay.subtract(const Duration(days: 2)),
        ),
        spokenSeconds: 425,
        turnsCount: 9,
        floorMet: true,
        fullFlowMet: false,
      ),
      DailyProgress(
        dateKey: DailyProgress.formatDateKey(
          baseDay.subtract(const Duration(days: 1)),
        ),
        spokenSeconds: 260,
        turnsCount: 6,
        floorMet: true,
        fullFlowMet: false,
      ),
      DailyProgress.emptyForDate(baseDay),
    ];
  }
}
