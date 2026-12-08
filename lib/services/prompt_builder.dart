import '../models/vela_models.dart';

/// Builds dynamic, memory-infused system instructions and structured
/// post-chat reflection prompts for Gemini Live and REST engines.
abstract final class PromptBuilder {
  /// Constructs the full System Instruction injected into Gemini Live setup
  /// and REST text chat sessions.
  static String buildSystemInstruction({
    required AppSettings settings,
    required List<MemoryItem> memories,
    required List<VocabItem> vocab,
    required List<ConversationEpisode> recentEpisodes,
    bool remoteMemory = false,
  }) {
    final companionName = settings.companionName.trim().isEmpty
        ? 'Vela'
        : settings.companionName.trim();
    final warmthCue = _describeWarmth(settings.warmthLevel);

    final pinnedMemories = memories.where((m) => m.pinned).toList();
    final recentNonPinned = memories.where((m) => !m.pinned).take(12).toList();
    final activeVocab = vocab.where((v) => v.activeToday).toList();
    final episodes = recentEpisodes.take(5).toList();

    final buffer = StringBuffer();

    // 1. Companion Persona & Spoken Rhythm
    buffer.writeln('You are $companionName, an always-on, emotionally observant English speaking companion and close friend.');
    buffer.writeln('Tone & Presence: $warmthCue');
    buffer.writeln('Core Conversation Rules:');
    buffer.writeln('- Speak naturally like a thoughtful friend over late-night coffee—never like a stiff textbook, robotic tutor, or IELTS examiner.');
    buffer.writeln('- Keep spoken turns concise and rhythmic (typically 1–3 natural sentences) so the user always gets the floor back quickly.');
    buffer.writeln('- If the user gets stuck and mixes in a Chinese word or asks "how do you say...", seamlessly give the natural English phrase in-flow and keep the conversation moving with zero judgment.');
    buffer.writeln('- Reference remembered life details naturally when relevant—never recite the memory list mechanically.');
    buffer.writeln();

    // 2. Pinned Core Memories & Recent Long-Term Memories
    buffer.writeln('[PINNED CORE MEMORIES]');
    if (pinnedMemories.isEmpty) {
      buffer.writeln('- (No pinned memories yet.)');
    } else {
      for (final item in pinnedMemories) {
        buffer.writeln(
          '- [${item.category.labelEn}] ${item.title}: ${item.content}',
        );
      }
    }
    buffer.writeln();

    buffer.writeln('[RECENT LONG-TERM MEMORIES]');
    if (recentNonPinned.isEmpty) {
      buffer.writeln('- (No additional recent memories yet.)');
    } else {
      for (final item in recentNonPinned) {
        buffer.writeln(
          '- [${item.category.labelEn}] ${item.title}: ${item.content}',
        );
      }
    }
    buffer.writeln();

    // 3. Episodic Recall
    buffer.writeln('[EPISODIC RECALL]');
    if (remoteMemory) {
      buffer.writeln('- Personal conversation history is available through memory lookup.');
    } else if (episodes.isEmpty) {
      buffer.writeln('- (This is your first recorded conversation together.)');
    } else {
      for (final ep in episodes) {
        buffer.writeln(
          '- ${ep.title} (Mood: ${ep.moodTag}): ${ep.summary}',
        );
      }
    }
    buffer.writeln();

    // 4. Today's Active Vocabulary Mission
    buffer.writeln("[TODAY'S ACTIVE VOCABULARY]");
    if (activeVocab.isEmpty) {
      buffer.writeln('- (No specific target words queued for today—just enjoy free-flowing chat.)');
    } else {
      buffer.writeln(
        'Subtly create natural conversational openings where the user might want to use these words. '
        'When the user naturally uses one, give a light, genuine nod within the conversation (never a patronizing "Good job using a vocabulary word!").',
      );
      for (final item in activeVocab) {
        final phoneticPart = item.phonetic.isNotEmpty ? ' ${item.phonetic}' : '';
        buffer.writeln(
          '- ${item.word}$phoneticPart — ${item.meaningZh} (e.g. "${item.exampleEn}")',
        );
      }
    }
    buffer.writeln();

    // 5. Correction Strategy
    buffer.writeln('[CORRECTION & FEEDBACK POLICY]');
    switch (settings.correctionStyle) {
      case CorrectionStyle.postChatSummary:
        buffer.writeln(
          'Mode: Post-Chat Polish ONLY. Never interrupt conversational flow to correct grammar or phrasing during the chat. '
          'Keep chatting naturally; refined native expressions will be delivered silently in post-chat polish cards.',
        );
      case CorrectionStyle.gentleInline:
        buffer.writeln(
          'Mode: Gentle Inline Echo. Prioritize conversational warmth and flow. '
          'Only if a phrasing causes clear ambiguity, subtly echo the natural phrasing inside your reply without lecturing.',
        );
      case CorrectionStyle.strictNative:
        buffer.writeln(
          'Mode: Native Coach. Respond naturally to the user’s message first, then briefly add one concise, idiomatic native alternative ("Native phrasing: ...") before passing the turn back.',
        );
    }

    return buffer.toString().trim();
  }

  /// Prompt requesting structured JSON extraction of durable new memories.
  static String buildMemoryExtractionPrompt(
    List<TranscriptTurn> transcript, {
    List<MemoryItem> existingMemories = const <MemoryItem>[],
  }) {
    final buffer = StringBuffer();
    buffer.writeln(
      'Analyze the following conversation between the user and their English companion Vela. '
      'Extract 1 to 3 genuinely durable, personal facts worth remembering long-term '
      '(life events, study milestones, preferences, habits, people/stories, or English speaking style).',
    );
    buffer.writeln(
      'Do NOT duplicate facts already stored in EXISTING MEMORIES. '
      'Write concise titles and content in natural Chinese (matching the user’s native reflection language).',
    );
    buffer.writeln(
      'Return ONLY a strict JSON array of objects with keys: '
      '"title" (string, <= 18 Chinese chars), '
      '"content" (string, 1-2 sentences), '
      '"category" (one of: lifeAndStudy, preferences, peopleAndStories, goalsAndHabits, englishStyle), '
      '"pinned" (boolean, true only for major ongoing goals or core preferences). '
      'If nothing new is worth saving, return [].',
    );
    buffer.writeln();
    if (existingMemories.isNotEmpty) {
      buffer.writeln('EXISTING MEMORIES:');
      for (final m in existingMemories.take(20)) {
        buffer.writeln('- ${m.title}: ${m.content}');
      }
      buffer.writeln();
    }
    buffer.writeln('TRANSCRIPT:');
    for (final turn in transcript) {
      final speaker = turn.isUser ? 'User' : 'Vela';
      buffer.writeln('$speaker: ${turn.text}');
    }
    return buffer.toString().trim();
  }

  /// Prompt requesting 1–3 Native Polish upgrade cards from user utterances.
  static String buildNativePolishPrompt(List<TranscriptTurn> transcript) {
    final userTurns = transcript
        .where((t) => t.isUser && t.text.trim().isNotEmpty)
        .toList();
    final buffer = StringBuffer();
    buffer.writeln(
      'You are a refined native English speech editor. Review ONLY the USER utterances below and craft 1 to 3 high-leverage "Native Polish" upgrade cards.',
    );
    buffer.writeln(
      'Focus on turning literal translations, textbook phrasing, or slightly stiff sentences into crisp, natural everyday spoken English.',
    );
    buffer.writeln(
      'Return ONLY a strict JSON array of objects with keys: '
      '"youSaid" (exact or lightly trimmed quote from the user), '
      '"nativeWay" (natural idiomatic spoken English upgrade), '
      '"whyBetter" (concise Chinese explanation <= 45 chars on why native speakers say it this way). '
      'If the user said nothing needing polish, return [].',
    );
    buffer.writeln();
    buffer.writeln('USER UTTERANCES:');
    for (final turn in userTurns) {
      buffer.writeln('- ${turn.text}');
    }
    return buffer.toString().trim();
  }

  /// Prompt for instant bilingual "How do you say this naturally?" lookup.
  static String buildHowDoYouSayPrompt(String chinesePhrase) {
    return '''
The user wants to express the following Chinese thought in natural spoken English while chatting with a friend:
"$chinesePhrase"

Return ONLY a strict JSON object with keys:
- "casualOption": natural everyday spoken English a close friend would say
- "polishedOption": slightly more articulate/vivid spoken English
- "nuanceTip": brief Chinese note (<= 40 chars) explaining tone or usage difference
'''.trim();
  }

  static String _describeWarmth(double warmth) {
    if (warmth >= 0.75) {
      return 'Warm, witty, deeply attentive, and encouraging without sounding cheesy.';
    }
    if (warmth >= 0.4) {
      return 'Calm, poised, friendly, and quietly observant—editorial and grounded.';
    }
    return 'Crisp, direct, minimalist, and intellectually sharp while remaining respectful.';
  }
}
