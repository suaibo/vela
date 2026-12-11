import '../models/vela_models.dart';

/// Thoughtful, grounded initial seed data so Vela feels alive and relatable
/// from the very first conversation (all entries are editable and deletable).
abstract final class VelaSeedData {
  static List<MemoryItem> memories([DateTime? reference]) {
    final now = reference ?? DateTime.now();
    return <MemoryItem>[
      // Preserve legacy IDs so updates never duplicate existing samples.
      MemoryItem(
        id: 'seed_mem_db_exam',
        title: '周末出行',
        content: '周六想坐火车去海边。',
        category: MemoryCategory.lifeAndStudy,
        pinned: true,
        createdAt: now.subtract(const Duration(days: 2, hours: 5)),
        updatedAt: now.subtract(const Duration(days: 2, hours: 5)),
        sourceEpisodeId: 'seed_ep_db_exhale',
      ),
      MemoryItem(
        id: 'seed_mem_kaoyan_rhythm',
        title: '晚饭后练口语',
        content: '晚饭后有时间聊几分钟。',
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
        content: '喜欢聊电影和旅行。',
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
            'I tend to procrastinate when I have to make a phone call.',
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
            'The plants are surprisingly resilient.',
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
            'It was hard to articulate why I liked the film.',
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
            'I felt overwhelmed by all the choices.',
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
            'The project finally picked up momentum.',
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
        youSaid: 'I delayed making the appointment again.',
        nativeWay:
            'I kept putting off making the appointment.',
        whyBetter: 'put off 后面可以接动词的 -ing 形式。',
        saved: true,
        createdAt: now.subtract(const Duration(days: 2, hours: 4)),
      ),
      NativePolishCard(
        id: 'seed_polish_2',
        youSaid:
            'We made a trip without planning it.',
        nativeWay:
            'We took a spontaneous trip.',
        whyBetter: 'spontaneous 在这里指临时起意。',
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
        title: 'Weekend plans',
        summary: 'A Saturday train ride to the coast.',
        moodTag: 'Lucid',
        startedAt: now.subtract(const Duration(days: 2, hours: 5)),
        durationSeconds: 425,
        turnCount: 9,
        memoriesExtractedCount: 1,
        polishCardsCount: 1,
      ),
      ConversationEpisode(
        id: 'seed_ep_midnight_momentum',
        title: 'Dinner plans',
        summary: 'Finding time to chat after dinner.',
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
