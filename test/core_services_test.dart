import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/services/audio_engine.dart';
import 'package:vela/services/audio_player_io.dart';
import 'package:vela/services/demo_companion_engine.dart';
import 'package:vela/services/gemini_live_service.dart';
import 'package:vela/services/gemini_rest_service.dart';
import 'package:vela/services/memory_backend.dart';
import 'package:vela/services/prompt_builder.dart';
import 'package:vela/services/speech_synthesizer.dart';
import 'package:vela/state/vela_controller.dart';
import 'package:vela/theme/vela_theme.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

void main() {
  group('VelaTheme & Design Tokens', () {
    test('exposes Nocturne Ceramic dark and Porcelain Editorial light tokens', () {
      final darkTheme = VelaTheme.dark();
      final lightTheme = VelaTheme.light();

      final darkPalette = darkTheme.extension<VelaPalette>();
      final lightPalette = lightTheme.extension<VelaPalette>();

      expect(darkPalette, isNotNull);
      expect(lightPalette, isNotNull);

      expect(darkPalette!.canvas.toARGB32(), 0xFF0A0B0A);
      expect(darkPalette.surface1.toARGB32(), 0xFF151615);
      expect(darkPalette.accent.toARGB32(), 0xFF2B6F62);
      expect(darkPalette.cyan.toARGB32(), 0xFFA9D9C9);

      expect(lightPalette!.canvas.toARGB32(), 0xFFF3F3EE);
      expect(lightPalette.surface1.toARGB32(), 0xFFFFFFFF);
      expect(lightPalette.accent.toARGB32(), 0xFF174F45);

      expect(VelaRadius.card, 24.0);
      expect(VelaRadius.module, 16.0);
      expect(VelaRadius.input, 14.0);
      expect(VelaRadius.pill, 999.0);
      expect(VelaFonts.sans, 'PlusJakartaSans');
      expect(VelaFonts.mono, 'JetBrainsMono');
    });
  });

  group('GeminiLiveService protocol & setup payload', () {
    test('Live diagnostics keep the handshake failure private', () async {
      final service = GeminiLiveService(
        channelFactory: (uri) => throw StateError('Could not open $uri'),
      );
      addTearDown(service.dispose);
      final error = service.events.where((event) => event is GeminiLiveErrorEvent)
          .cast<GeminiLiveErrorEvent>().first;
      await service.connect(
        settings: const AppSettings(
          apiKey: 'fixture-key',
          enableSessionResumption: false,
        ),
        systemInstruction: 'Test',
      );
      expect((await error).message, 'Failed to connect to Gemini Live.');
      expect(service.state, GeminiLiveConnectionState.failed);
    });

    test('Live diagnostics omit malformed frame contents', () {
      final events = GeminiLiveService.parseServerMessage('private fixture');
      expect(events.whereType<GeminiLiveErrorEvent>().single.message,
          'Invalid JSON in Live API frame.');
    });

    test('Live diagnostics retain provider error codes without raw messages', () {
      String diagnostic(Object code) {
        final events = GeminiLiveService.parseServerMessage(jsonEncode({
          'error': {'code': code, 'message': 'private fixture'},
        }));
        return events.whereType<GeminiLiveErrorEvent>().single.message;
      }

      expect(diagnostic(429), contains('429'));
      expect(diagnostic(429), isNot(contains('private fixture')));
      expect(diagnostic('private fixture'), 'Gemini Live request failed.');
    });

    test('buildSetupPayload places compression & resumption at setup top-level', () {
      const settings = AppSettings(
        apiKey: 'test-key-123',
        liveModel: 'gemini-2.5-flash-native-audio-preview-12-2025',
        voiceName: 'Zephyr',
        enableContextCompression: true,
        enableSessionResumption: true,
      );

      final initialPayload = GeminiLiveService.buildSetupPayload(
        settings: settings,
        systemInstruction: 'You are Vela.',
      );

      final setup = initialPayload['setup'] as Map<String, dynamic>;
      expect(
        setup['model'],
        'models/gemini-2.5-flash-native-audio-preview-12-2025',
      );

      // Voice & AUDIO modality
      final genConfig = setup['generationConfig'] as Map<String, dynamic>;
      expect(genConfig['responseModalities'], equals(<String>['AUDIO']));
      final speechConfig = genConfig['speechConfig'] as Map<String, dynamic>;
      final voiceConfig = speechConfig['voiceConfig'] as Map<String, dynamic>;
      final prebuilt =
          voiceConfig['prebuiltVoiceConfig'] as Map<String, dynamic>;
      expect(prebuilt['voiceName'], 'Zephyr');

      // Strictly NOT nested under generationConfig
      expect(genConfig.containsKey('contextWindowCompression'), isFalse);
      expect(genConfig.containsKey('sessionResumption'), isFalse);

      // Top-level transcription objects
      expect(setup['inputAudioTranscription'], equals(<String, dynamic>{}));
      expect(setup['outputAudioTranscription'], equals(<String, dynamic>{}));

      // Top-level contextWindowCompression.slidingWindow
      final compression =
          setup['contextWindowCompression'] as Map<String, dynamic>;
      expect(compression['slidingWindow'], equals(<String, dynamic>{}));

      // Top-level sessionResumption: empty object on first connect
      expect(setup['sessionResumption'], equals(<String, dynamic>{}));

      // System instruction parts
      final sysInst = setup['systemInstruction'] as Map<String, dynamic>;
      final parts = sysInst['parts'] as List<dynamic>;
      expect((parts.first as Map<String, dynamic>)['text'], 'You are Vela.');
    });

    test('buildSetupPayload embeds handle when resuming and omits disabled flags', () {
      const resumeSettings = AppSettings(
        apiKey: 'test-key',
        voiceName: 'Aoede',
        enableContextCompression: true,
        enableSessionResumption: true,
      );

      final resumedPayload = GeminiLiveService.buildSetupPayload(
        settings: resumeSettings,
        systemInstruction: 'System prompt',
        sessionResumptionHandle: 'resume_handle_token_7788',
      );
      final resumedSetup = resumedPayload['setup'] as Map<String, dynamic>;
      expect(
        resumedSetup['sessionResumption'],
        equals(<String, dynamic>{'handle': 'resume_handle_token_7788'}),
      );

      const disabledSettings = AppSettings(
        apiKey: 'test-key',
        enableContextCompression: false,
        enableSessionResumption: false,
      );
      final minimalPayload = GeminiLiveService.buildSetupPayload(
        settings: disabledSettings,
        systemInstruction: 'Minimal prompt',
        sessionResumptionHandle: 'should_not_appear',
      );
      final minimalSetup = minimalPayload['setup'] as Map<String, dynamic>;
      expect(minimalSetup.containsKey('contextWindowCompression'), isFalse);
      expect(minimalSetup.containsKey('sessionResumption'), isFalse);
    });

    test('buildWebSocketUri supports custom proxy host, port, and TLS toggle', () {
      const tlsSettings = AppSettings(
        apiKey: 'key_abc',
        customHost: 'https://proxy.example.com:8443/',
        useTls: true,
      );
      final wssUri = GeminiLiveService.buildWebSocketUri(tlsSettings);
      expect(wssUri.scheme, 'wss');
      expect(wssUri.host, 'proxy.example.com');
      expect(wssUri.port, 8443);
      expect(
        wssUri.path,
        '/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent',
      );
      expect(wssUri.queryParameters['key'], 'key_abc');

      const plainSettings = AppSettings(
        apiKey: 'key_local',
        customHost: '127.0.0.1:9000',
        useTls: false,
      );
      final wsUri = GeminiLiveService.buildWebSocketUri(plainSettings);
      expect(wsUri.scheme, 'ws');
      expect(wsUri.host, '127.0.0.1');
      expect(wsUri.port, 9000);
    });

    test('parseServerMessage decodes setupComplete, audio, transcripts, resumption, and goAway', () {
      final rawPcm = Uint8List.fromList(<int>[1, 2, 3, 4]);
      final frame = jsonEncode(<String, dynamic>{
        'setupComplete': <String, dynamic>{},
        'sessionResumptionUpdate': <String, dynamic>{
          'newHandle': 'handle_next_42',
          'resumable': true,
        },
        'goAway': <String, dynamic>{'timeLeft': '30s'},
        'serverContent': <String, dynamic>{
          'inputTranscription': <String, dynamic>{'text': 'Hello Vela'},
          'outputTranscription': <String, dynamic>{'text': 'Hey there!'},
          'modelTurn': <String, dynamic>{
            'parts': <Map<String, dynamic>>[
              <String, dynamic>{
                'inlineData': <String, dynamic>{
                  'mimeType': 'audio/pcm;rate=24000',
                  'data': base64Encode(rawPcm),
                },
              },
            ],
          },
          'turnComplete': true,
        },
      });

      // Verify both UTF-8 binary frames and String frames parse identically.
      final events = GeminiLiveService.parseServerMessage(utf8.encode(frame));
      expect(events.whereType<GeminiLiveSetupCompleteEvent>(), hasLength(1));

      final resumption =
          events.whereType<GeminiLiveSessionResumptionEvent>().single;
      expect(resumption.newHandle, 'handle_next_42');
      expect(resumption.resumable, isTrue);

      final goAway = events.whereType<GeminiLiveGoAwayEvent>().single;
      expect(goAway.timeLeft, '30s');

      final inputTx = events.whereType<GeminiLiveInputTranscriptEvent>().single;
      expect(inputTx.text, 'Hello Vela');

      final outputTx =
          events.whereType<GeminiLiveOutputTranscriptEvent>().single;
      expect(outputTx.text, 'Hey there!');

      final audio = events.whereType<GeminiLiveAudioChunkEvent>().single;
      expect(audio.pcmBytes, equals(rawPcm));
      expect(audio.mimeType, 'audio/pcm;rate=24000');

      expect(events.whereType<GeminiLiveTurnCompleteEvent>(), hasLength(1));
    });

    test('spoken wording tool settles streaming inputTranscription when provider omits finished=true', () async {
      final socket = _FakeWebSocketChannel();
      final requested = <String>[];
      final backend = MemoryBackend(
        baseUrl: 'http://127.0.0.1:1',
        token: 'test-token',
        client: MockClient((request) async {
          if (request.url.path == '/v1/vocab/plan') {
            return http.Response(jsonEncode({'items': []}), 200);
          }
          if (request.url.path == '/v1/vocab/targets') {
            return http.Response(jsonEncode({'items': [], 'next': null}), 200);
          }
          if (request.url.path == '/v1/vocab/wording') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            requested.add(body['utterance'] as String);
            return http.Response(jsonEncode({'status': 'fragment', 'fragment': 'putting it off'}), 200);
          }
          return http.Response('{}', 200);
        }),
      );
      final controller = VelaController(
        storage: InMemoryVelaStorage(),
        speechSynthesizer: _MockSpeechSynthesizer(),
        audioEngine: VelaAudioEngine(player: _NoopPcmPlayer()),
        memoryBackend: backend,
        restService: GeminiRestService(client: MockClient((_) async => http.Response('', 503))),
        liveService: GeminiLiveService(channelFactory: (_) => socket),
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.updateSettings(controller.settings.copyWith(apiKey: 'test', preferDemoMode: false));
      await controller.startSession(voiceEnabled: false, playGreeting: false);
      socket.emitServerFrame('{"setupComplete":{}}');
      await Future<void>.delayed(Duration.zero);
      // Real Gemini Live streams inputTranscription without setting finished:true before toolCall.
      socket.emitServerFrame(jsonEncode({
        'serverContent': {'inputTranscription': {'text': 'I kept… 拖着没去，怎么说？'}},
      }));
      socket.emitServerFrame(jsonEncode({
        'toolCall': {
          'functionCalls': [{'id': 'stream-1', 'name': 'borrow_english_phrase', 'args': {}}],
        },
      }));
      Map<String, dynamic>? reply;
      final sw = Stopwatch()..start();
      while (sw.elapsed < const Duration(seconds: 3)) {
        for (final frame in socket.sentFrames.reversed) {
          final responses = jsonDecode(frame)['toolResponse']?['functionResponses'] as List?;
          if (responses != null && responses.single['id'] == 'stream-1') {
            reply = Map<String, dynamic>.from(responses.single['response'] as Map);
            break;
          }
        }
        if (reply != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(requested, ['I kept… 拖着没去，怎么说？']);
      expect(reply, {'status': 'fragment', 'fragment': 'putting it off'});
    });

    test('parseServerMessage strips inline HTML emphasis tags and markdown bold from outputTranscription', () {
      final frame = jsonEncode({
        'serverContent': {
          'outputTranscription': {
            'text': 'Are you going to <b>address</b> this **commute** and `budget` with the <em>school</em>?',
          },
        },
      });
      final events = GeminiLiveService.parseServerMessage(frame);
      final out = events.whereType<GeminiLiveOutputTranscriptEvent>().single;
      expect(out.text, 'Are you going to address this commute and budget with the school?');
    });
  });

  group('PromptBuilder.buildSystemInstruction', () {
    test('injects pinned memories, active vocab, episodes, and correction mode', () {
      final now = DateTime(2026, 12, 8, 21, 0);
      final memories = <MemoryItem>[
        MemoryItem(
          id: 'm1',
          title: '刚考完数据库考试',
          content: '考前复习很专注清醒',
          category: MemoryCategory.lifeAndStudy,
          pinned: true,
          createdAt: now,
          updatedAt: now,
        ),
        MemoryItem(
          id: 'm2',
          title: '喜欢独立咖啡馆',
          content: '周末常去安静的咖啡馆看书',
          category: MemoryCategory.preferences,
          pinned: false,
          createdAt: now,
          updatedAt: now,
        ),
      ];
      final vocab = <VocabItem>[
        VocabItem(
          id: 'v1',
          word: 'procrastinate',
          phonetic: '/prəˈkræstɪneɪt/',
          meaningZh: '拖延',
          exampleEn: 'I tend to procrastinate.',
          activeToday: true,
          status: VocabStatus.queued,
          spokenCount: 0,
          createdAt: now,
        ),
        VocabItem(
          id: 'v2',
          word: 'spontaneous',
          phonetic: '/spɑːnˈteɪniəs/',
          meaningZh: '随性的',
          exampleEn: 'Keep it spontaneous.',
          activeToday: false,
          status: VocabStatus.queued,
          spokenCount: 0,
          createdAt: now,
        ),
      ];
      final episodes = <ConversationEpisode>[
        ConversationEpisode(
          id: 'ep1',
          title: 'Database Exam Exhale',
          summary: 'Chatted about staying calm after the exam.',
          moodTag: 'Lucid',
          startedAt: now,
          durationSeconds: 320,
          turnCount: 7,
          memoriesExtractedCount: 1,
          polishCardsCount: 1,
        ),
      ];

      final postChatPrompt = PromptBuilder.buildSystemInstruction(
        settings: const AppSettings(
          companionName: 'Vela',
          correctionStyle: CorrectionStyle.postChatSummary,
        ),
        memories: memories,
        vocab: vocab,
        recentEpisodes: episodes,
      );

      expect(postChatPrompt, contains('You are Vela'));
      expect(postChatPrompt, contains('[PINNED CORE MEMORIES]'));
      expect(postChatPrompt, contains('刚考完数据库考试'));
      expect(postChatPrompt, contains('[RECENT LONG-TERM MEMORIES]'));
      expect(postChatPrompt, contains('喜欢独立咖啡馆'));
      expect(postChatPrompt, contains('[EPISODIC RECALL]'));
      expect(postChatPrompt, contains('Database Exam Exhale'));
      expect(postChatPrompt, contains("[TODAY'S ACTIVE VOCABULARY]"));
      expect(postChatPrompt, contains('procrastinate'));
      expect(postChatPrompt, isNot(contains('spontaneous')));
      expect(postChatPrompt, contains('Never interrupt conversational flow'));

      final strictPrompt = PromptBuilder.buildSystemInstruction(
        settings: const AppSettings(
          correctionStyle: CorrectionStyle.strictNative,
        ),
        memories: memories,
        vocab: vocab,
        recentEpisodes: episodes,
      );
      expect(strictPrompt, contains('Mode: Native Coach'));

      final gentlePrompt = PromptBuilder.buildSystemInstruction(
        settings: const AppSettings(
          correctionStyle: CorrectionStyle.gentleInline,
        ),
        memories: memories,
        vocab: vocab,
        recentEpisodes: episodes,
      );
      expect(gentlePrompt, contains('Mode: Gentle Inline Echo'));
    });

    test('AndroidStreamPcmPlayer streams raw PCM to MethodChannel and falls back on MissingPluginException', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('com.vela.speak.vela/pcm_player_test');
      final calls = <(String, Object?)>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add((call.method, call.arguments));
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final player = AndroidStreamPcmPlayer(channel: channel);
      final amps = <double>[];
      final sub = player.outputAmplitudeStream.listen(amps.add);
      await player.unlock();
      final chunk1 = Uint8List.fromList([0, 64, 0, 64]);
      final chunk2 = Uint8List.fromList([0, 32, 0, 32]);
      await player.enqueuePcm24k(chunk1);
      await player.enqueuePcm24k(chunk2);
      await player.interrupt();
      await player.dispose();
      await sub.cancel();

      expect(calls.map((c) => c.$1).toList(), ['unlock', 'write', 'write', 'interrupt', 'dispose']);
      expect(calls[1].$2, equals(chunk1));
      expect(calls[2].$2, equals(chunk2));
      expect(amps, isNotEmpty);
      expect(amps.last, 0.0);

      final fallbackPlayer = _NoopPcmPlayer();
      const missingChannel = MethodChannel('com.vela.speak.vela/pcm_player_missing');
      final fallbackWrapper = AndroidStreamPcmPlayer(
        channel: missingChannel,
        fallback: fallbackPlayer,
      );
      await fallbackWrapper.unlock();
      await fallbackWrapper.enqueuePcm24k(chunk1);
      await fallbackWrapper.interrupt();
      await fallbackWrapper.dispose();
    });
  });

  group('WavEncoder', () {
    test('encodePcm16 produces a valid 44-byte RIFF/WAVE header at 24000Hz', () {
      // 480 samples (20ms @ 24kHz mono 16-bit) = 960 bytes
      final pcm = Uint8List(960);
      final pcmView = ByteData.sublistView(pcm);
      for (var i = 0; i < 480; i++) {
        pcmView.setInt16(i * 2, (i.isEven ? 12000 : -12000), Endian.little);
      }

      final wav = WavEncoder.encodePcm16(pcm, sampleRate: 24000);
      expect(wav.length, 44 + 960);

      // ASCII tags
      expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
      expect(ascii.decode(wav.sublist(8, 12)), 'WAVE');
      expect(ascii.decode(wav.sublist(12, 16)), 'fmt ');
      expect(ascii.decode(wav.sublist(36, 40)), 'data');

      // Little-endian header fields
      final header = ByteData.sublistView(wav, 0, 44);
      expect(header.getUint32(4, Endian.little), 36 + 960); // ChunkSize
      expect(header.getUint32(16, Endian.little), 16); // Subchunk1Size (PCM)
      expect(header.getUint16(20, Endian.little), 1); // AudioFormat (PCM)
      expect(header.getUint16(22, Endian.little), 1); // NumChannels (mono)
      expect(header.getUint32(24, Endian.little), 24000); // SampleRate
      expect(header.getUint32(28, Endian.little), 48000); // ByteRate
      expect(header.getUint16(32, Endian.little), 2); // BlockAlign
      expect(header.getUint16(34, Endian.little), 16); // BitsPerSample
      expect(header.getUint32(40, Endian.little), 960); // Subchunk2Size

      // Payload integrity
      expect(wav.sublist(44), equals(pcm));

      // RMS check
      expect(WavEncoder.computeNormalizedRms(Uint8List(64)), 0.0);
      final amp = WavEncoder.computeNormalizedRms(pcm);
      expect(amp, greaterThan(0.5));
      expect(amp, lessThanOrEqualTo(1.0));
    });
  });

  group('VelaController end-to-end with InMemoryVelaStorage', () {
    late InMemoryVelaStorage storage;
    late VelaController controller;
    final fixedNow = DateTime(2026, 12, 8, 22, 30);

    setUp(() async {
      storage = InMemoryVelaStorage();
      controller = VelaController(
        storage: storage,
        audioEngine: VelaAudioEngine(player: _NoopPcmPlayer()),
        demoEngine: DemoCompanionEngine(chunkDelay: Duration.zero),
        clock: () => fixedNow,
      );
      await controller.initialize();
    });

    tearDown(() {
      controller.dispose();
    });

    test('hydrates rich seed data and starts new users at authentic 0-day streak', () {
      expect(controller.isInitialized, isTrue);
      expect(controller.isDemoMode, isTrue);
      expect(controller.memories.length, 5);
      expect(controller.pinnedMemories.length, 4);
      expect(controller.vocab.length, 6);
      expect(controller.activeTodayVocab.length, 4);
      expect(controller.polishCards.length, 2);
      expect(controller.episodes.length, 2);
      expect(controller.dailyProgress.length, 7);

      // Seed data never fabricates practice history; streak starts authentically at 0.
      expect(controller.todayProgress.floorMet, isFalse);
      expect(controller.dailyProgress.where((d) => d.spokenSeconds > 0), isEmpty);
      expect(controller.currentStreakDays, 0);
    });

    test('computes unbroken multi-day floor streak from persisted real daily progress', () async {
      final storage = InMemoryVelaStorage();
      await storage.markSeeded();
      final base = DateTime(2026, 5, 10);
      for (var d = 1; d <= 3; d++) {
        await storage.upsertDailyProgress(
          DailyProgress(
            dateKey: DailyProgress.formatDateKey(base.subtract(Duration(days: d))),
            spokenSeconds: 240,
            turnsCount: 5,
            floorMet: true,
            fullFlowMet: false,
          ),
        );
      }
      final c = VelaController(
        storage: storage,
        audioEngine: VelaAudioEngine(player: _NoopPcmPlayer()),
        demoEngine: DemoCompanionEngine(chunkDelay: Duration.zero),
        clock: () => DateTime(2026, 5, 10, 21, 0),
      );
      addTearDown(c.dispose);
      await c.initialize();
      expect(c.currentStreakDays, 3);
    });

    test('text demo follows the topic without assigning a study profile', () async {
      expect(controller.memories.map((m) => m.title).join(), isNot(contains('考研')));
      await controller.sendUserMessage('本来想报名，结果又拖到最后一天。');
      expect(controller.currentTranscript.last.text, 'What made you put it off?');
      await controller.sendUserMessage('I got overwhelmed at work.');
      final review = await controller.endSession();
      expect(review, isNotNull);
      expect(review!.extractedMemories, isEmpty);
      expect(review.generatedPolishCards, isEmpty);
      expect(controller.episodes.first.title, '文字演示');
      final offline = await controller.askHowDoYouSay('附近哪家店能修自行车？');
      expect(offline.casualOption, isEmpty);
      expect(offline.polishedOption, isEmpty);
      expect(offline.nuanceTip, contains('本地词库没有'));
    });

    test('supports full Memory CRUD with pin ordering and persistence', () async {
      final created = await controller.addMemory(
        title: '周末爱去操场夜跑',
        content: '复习累了去操场慢跑三公里能快速清空大脑。',
        category: MemoryCategory.goalsAndHabits,
        pinned: false,
      );
      expect(controller.memories.length, 6);
      expect(controller.memories.any((m) => m.id == created.id), isTrue);

      await controller.togglePinMemory(created.id);
      expect(controller.memories.first.id, created.id);
      expect(controller.memories.first.pinned, isTrue);

      await controller.updateMemory(
        created.copyWith(title: '周末操场慢跑解压', pinned: true),
      );
      expect(
        controller.memories.firstWhere((m) => m.id == created.id).title,
        '周末操场慢跑解压',
      );

      final persisted = await storage.loadMemories();
      expect(persisted.any((m) => m.title == '周末操场慢跑解压'), isTrue);

      await controller.deleteMemory(created.id);
      expect(controller.memories.length, 5);
    });

    test('local put off uses the seven postpone evidence cases', () async {
      await controller.clearSeedDataOnly();
      await controller.addVocab(word: 'put off', meaningZh: '推迟');
      final engine = DemoCompanionEngine();
      final cases = {
        'I kept putting it off.': true,
        'I put the checkup off until Friday.': true,
        '我在念课本里的例句：I kept putting it off.': false,
        'The message from Mia reads: I kept putting it off.': false,
        'I was put off by the price.': false,
        'Put off 是什么意思？': false,
        'I had to put the follow-up appointment off.': true,
        'What does put off mean?': false,
        'She said “I put it off.”': false,
        'I put off the trip.': true,
      };
      final wrong = cases.keys.where((s) =>
          engine.detectUsedVocabulary(s, controller.vocab).isNotEmpty != cases[s]);
      expect(wrong, isEmpty);
    });

    test('local questions do not count and mentions never change self rating', () async {
      await controller.clearSeedDataOnly();
      final term = await controller.addVocab(word: 'put off', meaningZh: '推迟');
      for (var i = 0; i < 3; i++) {
        await controller.sendUserMessage('Put off 是什么意思？');
      }
      expect((await storage.loadVocab()).single.spokenCount, 0);
      expect((await controller.endSession())!.vocabHits, isEmpty);
      for (var i = 1; i <= 3; i++) {
        await controller.sendUserMessage('I kept putting it off.');
        await controller.sendUserMessage('I put off the trip.');
        expect((await controller.endSession())!.vocabHits, ['put off']);
        final saved = (await storage.loadVocab()).single;
        expect(saved.spokenCount, i);
        expect(saved.status, term.status);
      }
    });

    test('adds vocabulary and detects hits without changing self rating', () async {
      final added = await controller.addVocab(
        word: 'eloquent',
        phonetic: '/ˈeləkwənt/',
        meaningZh: '雄辩的；表达富有感染力的',
        activeToday: true,
      );
      expect(controller.vocab.length, 7);
      expect(controller.activeTodayVocab.any((v) => v.id == added.id), isTrue);

      await controller.startSession();
      await controller.sendUserMessage(
        'I try not to procrastinate because I want to stay resilient and eloquent.',
      );

      final proc = controller.vocab.firstWhere(
        (v) => v.word == 'procrastinate',
      );
      final resil = controller.vocab.firstWhere((v) => v.word == 'resilient');
      final eloq = controller.vocab.firstWhere((v) => v.word == 'eloquent');

      expect(proc.spokenCount, 1);
      expect(proc.status, VocabStatus.queued);
      expect(resil.spokenCount, 1);
      expect(eloq.spokenCount, 1);

      final userTurn = controller.currentTranscript.firstWhere((t) => t.isUser);
      expect(
        userTurn.highlightedVocab,
        containsAll(<String>['procrastinate', 'resilient', 'eloquent']),
      );
    });

    test('multi-turn Demo session meets floor goal, fires celebration, and crystallizes memories + polish cards', () async {
      final pulses = <MemoryPulseEvent>[];
      final pulseSub = controller.pulseEvents.listen(pulses.add);

      final initialMemoriesCount = controller.memories.length;
      final initialPolishCount = controller.polishCards.length;
      final initialEpisodesCount = controller.episodes.length;

      await controller.startSession();
      expect(controller.isSessionActive, isTrue);
      expect(controller.orbState, OrbState.listening);
      expect(controller.currentTranscript.length, 1); // Opening greeting

      await controller.sendUserMessage(
        'Walking out of that database exam felt amazing, I want to keep the momentum.',
      );
      await controller.sendUserMessage(
        'Sometimes I procrastinate when chapters feel overwhelmed and huge.',
      );
      await controller.sendUserMessage(
        'My head feels foggy today, I cannot articulate my thoughts smoothly yet.',
      );

      // Floor goal met after 3 user turns!
      expect(controller.todayProgress.turnsCount, 3);
      expect(controller.todayProgress.floorMet, isTrue);
      expect(controller.celebrationCounter, 1);
      expect(controller.floorJustMetInSession, isTrue);
      expect(controller.currentStreakDays, 1); // first real day met

      final reflection = await controller.endSession();
      expect(reflection, isNotNull);
      expect(controller.isSessionActive, isFalse);
      expect(controller.orbState, OrbState.idle);

      expect(controller.episodes.length, initialEpisodesCount + 1);
      expect(controller.memories.length, greaterThan(initialMemoriesCount));
      expect(controller.polishCards.length, greaterThan(initialPolishCount));
      expect(reflection!.extractedMemories, isNotEmpty);
      expect(reflection.generatedPolishCards, isNotEmpty);
      expect(reflection.floorNewlyMet, isTrue);

      // Flush async broadcast stream delivery microtasks before asserting pulses.
      await Future<void>.delayed(Duration.zero);

      // Verify micro-toast pulse stream emitted floorMet, memorySaved, polishReady
      final kinds = pulses.map((p) => p.kind).toSet();
      expect(kinds, contains(MemoryPulseKind.floorMet));
      expect(kinds, contains(MemoryPulseKind.vocabHit));
      expect(kinds, contains(MemoryPulseKind.memorySaved));
      expect(kinds, contains(MemoryPulseKind.polishReady));

      // Verify offline bilingual bridge
      final howTo = await controller.askHowDoYouSay('脑子突然卡壳忘词了');
      expect(howTo.casualOption, isNotEmpty);
      expect(howTo.polishedOption, isNotEmpty);
      expect(howTo.sourceIsDemo, isTrue);

      await pulseSub.cancel();
    });
  });

  group('GeminiLiveService auto-resume & GeminiRestService HTTP diagnostics', () {
    test('Live and text fallback send the same conversation policy with available tools', () async {
      final socket = _FakeWebSocketChannel();
      String? restPolicy;
      final controller = VelaController(
        storage: InMemoryVelaStorage(), speechSynthesizer: _MockSpeechSynthesizer(),
        audioEngine: VelaAudioEngine(player: _NoopPcmPlayer()),
        liveService: GeminiLiveService(channelFactory: (_) => socket),
        memoryBackend: MemoryBackend(baseUrl: 'http://localhost', token: 'test', client: MockClient((request) async {
          if (request.method == 'GET') {
            return http.Response(jsonEncode({'items': [
              {'term': 'commute', 'meaning_zh': '动词若干义项', 'chat_gloss_zh': '', 'selected': true, 'example_en': '', 'phonetic': '',
               'created_at': '2026-01-01T00:00:00Z'},
              {'term': 'draft', 'meaning_zh': '草稿', 'chat_gloss_zh': '草稿', 'selected': true, 'example_en': '', 'phonetic': '',
               'created_at': '2026-01-01T00:00:00Z'}
            ], 'next': null}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
          }
          return http.Response('{"status":"unknown","evidence":[]}', 200);
        })),
        restService: GeminiRestService(client: MockClient((request) async {
          restPolicy = jsonDecode(request.body)['system_instruction']['parts'][0]['text'] as String;
          return http.Response('{"candidates":[{"content":{"parts":[{"text":"How long is your commute?"}]}}]}', 200);
        })),
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.updateSettings(controller.settings.copyWith(apiKey: 'test', preferDemoMode: false));
      await controller.startSession(voiceEnabled: false, playGreeting: false);
      final setup = jsonDecode(socket.sentFrames.first)['setup'];
      expect(controller.vocab.firstWhere((item) => item.word == 'commute').meaningZh, '动词若干义项');
      final live = setup['systemInstruction']['parts'][0]['text'] as String;
      await controller.sendUserMessage('The train to school takes a while.');
      expect(restPolicy, isNotNull);
      expect(restPolicy, live.split('\n').where((line) =>
          !line.startsWith('Use recall_') && !line.startsWith('Use borrow_')).join('\n'));
      expect(restPolicy, contains('"word":"commute"'));
      expect(restPolicy, isNot(contains('动词若干义项')));
      expect(restPolicy, contains('"gloss_zh":"草稿"'));
      expect(restPolicy, isNot(contains('clarify_memory_name')));
      for (final name in ['recall_session_context', 'recall_memory', 'clarify_memory_name', 'borrow_english_phrase']) {
        expect(live, contains(name));
        expect(jsonEncode(setup['tools']), contains(name));
      }
    });
    test('Live wording uses only the current completed learner caption', () async {
      const url = String.fromEnvironment('VELA_TEST_MEMORY_URL');
      const prompt = 'I knew I should go, but I kept… 拖着没去，怎么说？';
      const story = 'I finally booked the checkup yesterday.';
      const gap = "I kept… what's the English for 往后拖？ Just the missing bit, please.";
      const clinic = 'The clinic kept reminding me to book my annual checkup. It was weeks before I made an appointment.';
      const chair = 'The chair was too close to my desk. Its legs scraped the floor as I made more room.';
      final captions = <String>[];
      final contexts = <String?>[];
      var socket = _FakeWebSocketChannel();
      final forward = http.Client();
      addTearDown(forward.close);
      Completer<http.Response>? pending;
      final backend = MemoryBackend(
        baseUrl: url.isEmpty ? 'http://localhost' : url,
        token: const String.fromEnvironment('VELA_TEST_MEMORY_TOKEN', defaultValue: 'owner'),
        client: MockClient((request) async {
          if (request.method == 'GET') return http.Response('{"items":[]}', 200);
          if (request.method == 'PUT' && request.url.pathSegments.contains('sessions')) {
            return http.Response('{"saved":0}', 200);
          }
          expect(request.url.path, '/v1/vocab/wording');
          final body = jsonDecode(request.body) as Map;
          expect(body.keys.toSet().difference({'utterance', 'context'}), isEmpty);
          contexts.add(body['context'] as String?);
          final caption = body['utterance'] as String;
          captions.add(caption);
          if (pending != null) return pending.future;
          if (url.isNotEmpty) return forward.post(request.url, headers: request.headers, body: request.bodyBytes);
          if (caption == gap) {
            final phrase = body['context'] == clinic ? 'putting it off' : 'moving it backwards';
            return http.Response(jsonEncode({'status': 'fragment', 'fragment': phrase}), 200);
          }
          return http.Response(jsonEncode(caption == prompt
              ? {'status': 'fragment', 'fragment': 'putting it off'} : {'status': 'no_request'}), 200);
        }),
      );
      final controller = VelaController(
        storage: InMemoryVelaStorage(), speechSynthesizer: _MockSpeechSynthesizer(),
        audioEngine: VelaAudioEngine(player: _NoopPcmPlayer()), memoryBackend: backend,
        restService: GeminiRestService(client: MockClient((_) async => http.Response('', 503))),
        liveService: GeminiLiveService(channelFactory: (_) => socket),
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.updateSettings(controller.settings.copyWith(apiKey: 'test', preferDemoMode: false));
      await controller.startSession(voiceEnabled: false, playGreeting: false);
      expect(jsonDecode(socket.sentFrames.first)['setup']['tools'].toString(), contains('borrow_english_phrase'));
      socket.emitServerFrame('{"setupComplete":{}}');
      Future<void> emit(Map<String, dynamic> frame) async {
        socket.emitServerFrame(jsonEncode(frame));
        await Future<void>.delayed(Duration.zero);
      }
      Future<void> caption(String text, {bool finished = true}) =>
          emit({'serverContent': {'inputTranscription': {'text': text, 'finished': finished}}});
      Future<void> advance() => emit({'serverContent': {'turnComplete': true}});
      Future<void> call(String id) => emit({'toolCall': {'functionCalls': [
        {'id': id, 'name': 'borrow_english_phrase', 'args': {'utterance': 'invented by the provider'}}
      ]}});
      Future<Map> response(String id) async {
        final elapsed = Stopwatch()..start();
        while (elapsed.elapsed < const Duration(seconds: 6)) {
          for (final frame in socket.sentFrames.reversed) {
            final replies = jsonDecode(frame)['toolResponse']?['functionResponses'] as List?;
            if (replies != null && replies.single['id'] == id) return replies.single['response'] as Map;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        throw TimeoutException('Missing reply for $id');
      }

      await call('early');
      await caption('I knew I should go, but I kept… ', finished: false);
      expect(captions, isEmpty);
      await caption('拖着没去，怎么说？');
      final hint = await response('early');
      expect(hint['status'], 'fragment');
      expect(hint['fragment'], anyOf('putting it off', 'putting off going'));
      await emit({'serverContent': {'outputTranscription': {'text': hint['fragment']}}});
      await advance();
      await call('missing');
      expect(await response('missing'), {'status': 'unavailable'});
      expect(captions, [prompt]);

      await caption(story);
      expect(captions, [prompt]);
      await call('unasked');
      expect(await response('unasked'), {'status': 'no_request'});
      await advance();
      await caption('I kept…', finished: false);
      await call('partial');
      expect(await response('partial'), {'status': 'unavailable'});
      expect(captions, [prompt, story]);
      await emit({'serverContent': {'interrupted': true}});

      for (final outcome in ['newTurn', 'interrupted', 'cancelled', 'offline', 'invalid']) {
        pending = Completer<http.Response>();
        await caption(prompt);
        await call(outcome);
        expect(captions.last, prompt);
        if (outcome == 'newTurn') await advance();
        if (outcome == 'interrupted') await emit({'serverContent': {'interrupted': true}});
        if (outcome == 'cancelled') await emit({'toolCallCancellation': {'ids': [outcome]}});
        final fragment = outcome == 'invalid' ? 'not a fragment, but a long explanation' : 'putting it off';
        pending.complete(http.Response(jsonEncode({'status': 'fragment', 'fragment': fragment}),
            outcome == 'offline' ? 503 : 200));
        if (outcome == 'cancelled') {
          await Future<void>.delayed(Duration.zero);
          expect(socket.sentFrames.join(), isNot(contains('"id":"cancelled"')));
        } else {
          expect(await response(outcome), {'status': 'unavailable'});
        }
        await advance();
      }
      pending = null;
      await caption(story);
      await emit({'serverContent': {'outputTranscription': {'text': 'How did it go?'}, 'turnComplete': true}});
      expect(controller.currentTranscript.last.text, 'How did it go?');
      expect(captions, [prompt, story, prompt, prompt, prompt, prompt, prompt]);
      expect(contexts, everyElement(isNull));

      for (final prior in [clinic, chair]) {
        await caption(prior);
        await emit({'serverContent': {'outputTranscription': {'text': 'And then?'}, 'turnComplete': true}});
        await caption(gap);
        await call(prior);
        final reply = await response(prior);
        expect(contexts.last, prior);
        expect(reply['fragment'], prior == clinic ? 'putting it off' : 'moving it backwards');
        await advance();
      }
      await caption(clinic);
      await advance();
      await caption(gap, finished: false);
      await call('withdrew-before-finishing');
      await caption(' Never mind, I finally booked it.');
      expect(await response('withdrew-before-finishing'), {'status': 'no_request'});
      expect(contexts.last, isNull);
      await advance();
      await caption(clinic);
      await advance();
      await caption(story);
      await call('normal-story');
      expect(await response('normal-story'), {'status': 'no_request'});
      expect(contexts.last, isNull);
      await advance();
      await caption(chair, finished: false);
      await emit({'serverContent': {'interrupted': true}});
      await caption(gap);
      await call('after-interruption');
      await response('after-interruption');
      expect(contexts.last, isNull);
      await advance();
      await caption('椅' * 241);
      await advance();
      await caption(gap);
      await call('over-budget');
      await response('over-budget');
      expect(contexts.last, isNull);
      await advance();
      await caption(clinic);
      await advance();
      await controller.endSession();
      socket = _FakeWebSocketChannel();
      await controller.startSession(voiceEnabled: false, playGreeting: false);
      socket.emitServerFrame('{"setupComplete":{}}');
      await caption(gap);
      await call('new-session');
      await response('new-session');
      expect(contexts.last, isNull);
    });
    test('a shared vocabulary plan stays fixed until the call is saved', () async {
      const url = String.fromEnvironment('VELA_TEST_MEMORY_URL');
      const token = String.fromEnvironment('VELA_TEST_MEMORY_TOKEN', defaultValue: 'owner');
      final rows = <String, Map<String, dynamic>>{};
      List<dynamic>? submitted;
      final socket = _FakeWebSocketChannel();
      final controller = VelaController(
        storage: InMemoryVelaStorage(), speechSynthesizer: _MockSpeechSynthesizer(),
        audioEngine: VelaAudioEngine(player: _NoopPcmPlayer()),
        liveService: GeminiLiveService(channelFactory: (_) => socket),
        restService: GeminiRestService(client: MockClient((_) async => http.Response('', 503))),
        memoryBackend: MemoryBackend(baseUrl: url.isEmpty ? 'http://localhost' : url, token: token,
            client: url.isNotEmpty ? null : MockClient((request) async {
          final path = request.url.pathSegments;
          if (path.contains('sessions')) {
            submitted = jsonDecode(request.body)['practice_terms'] as List;
            return http.Response('{"saved":0}', 200);
          }
          if (request.method == 'PUT') {
            final row = {'term': path.last, 'created_at': '2026-01-01T12:00:00Z',
              ...jsonDecode(request.body) as Map<String, dynamic>};
            rows[path.last] = row;
            return http.Response.bytes(utf8.encode(jsonEncode(row)), 200);
          }
          final items = rows.values.where((r) => path.last != 'plan' || r['selected'] == true);
          return http.Response.bytes(utf8.encode(jsonEncode({'items': items.toList(), 'next': null})), 200);
        })),
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.updateSettings(controller.settings.copyWith(apiKey: 'test', preferDemoMode: false));
      final target = await controller.addVocab(word: 'sustain', meaningZh: '维持');
      await controller.startSession(voiceEnabled: false, playGreeting: false);
      expect(socket.sentFrames.first, contains('sustain'));
      expect(socket.sentFrames.first, isNot(contains('procrastinate')));
      socket.emitServerFrame('{"setupComplete":{}}');
      await Future<void>.delayed(Duration.zero);
      await controller.toggleVocabActiveToday(target.id);
      expect(controller.activeTodayVocab, isEmpty);
      await controller.sendUserMessage('We can sustain this pace.');
      await controller.endSession();
      if (url.isEmpty) {
        expect(submitted, ['sustain']);
      } else {
        final reader = MemoryBackend(baseUrl: url, token: token);
        addTearDown(reader.close);
        final item = (await reader.vocabularyTargets()).singleWhere((word) => word.word == 'sustain');
        expect(item.activeToday, isFalse);
        expect(item.spokenCount, 1);
      }
    });
    const examplesUrl = String.fromEnvironment('VELA_TEST_MEMORY_URL');
    test('personal vocab separates partner use, immediate follow-up and later first use', () async {
      const token = String.fromEnvironment('VELA_TEST_MEMORY_TOKEN');
      final backend = MemoryBackend(baseUrl: examplesUrl, token: token);
      final sockets = <_FakeWebSocketChannel>[];
      var now = DateTime.now().toUtc().add(const Duration(minutes: 1));
      final registrationDay = now;
      final controller = VelaController(
        storage: InMemoryVelaStorage(), clock: () => now, memoryBackend: backend,
        liveService: GeminiLiveService(channelFactory: (_) {
          final socket = _FakeWebSocketChannel();
          sockets.add(socket);
          return socket;
        }),
        audioEngine: VelaAudioEngine(player: _NoopPcmPlayer()),
        restService: GeminiRestService(client: MockClient((_) async => http.Response('', 503))),
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.updateSettings(controller.settings.copyWith(apiKey: 'fixture', preferDemoMode: false));
      final target = await controller.addVocab(word: 'put off', meaningZh: '推迟');

      Future<void> openCall({required bool planned}) async {
        await controller.startSession(voiceEnabled: false, playGreeting: false);
        final setup = jsonDecode(sockets.last.sentFrames.first)['setup'];
        final prompt = setup['systemInstruction']['parts'][0]['text'] as String;
        expect(prompt.contains('"word":"put off"'), planned);
        sockets.last.emitServerFrame('{"setupComplete":{}}');
        await Future<void>.delayed(Duration.zero);
      }

      Future<void> caption(Map<String, dynamic> content) async {
        now = now.add(const Duration(seconds: 1));
        sockets.last.emitServerFrame(jsonEncode({'serverContent': content}));
        await Future<void>.delayed(Duration.zero);
      }

      await openCall(planned: true);
      await caption({'inputTranscription': {'text': '本来想报名，结果又拖到最后一天。', 'finished': true}});
      await caption({'outputTranscription': {'text': 'Thanks for telling me. What made you put'}});
      await caption({'outputTranscription': {'text': ' it off?'}, 'turnComplete': true});
      await caption({'inputTranscription': {'text': 'Yeah, I put it off. My phone number is private.', 'finished': true}});
      await caption({'outputTranscription': {'text': 'Did you get to sign up?'}, 'turnComplete': true});
      final registration = (await controller.endSession())!.episode.id.substring('ep_'.length);

      await controller.toggleVocabActiveToday(target.id);
      now = registrationDay.add(const Duration(days: 2));
      await openCall(planned: false);
      await caption({'inputTranscription': {'text': 'I finally booked my checkup. I kept putting'}});
      await caption({'inputTranscription': {'text': ' it off.', 'finished': true}});
      await caption({'outputTranscription': {'text': 'How did the appointment go?'}, 'turnComplete': true});
      final checkup = (await controller.endSession())!.episode.id.substring('ep_'.length);
      expect(checkup, isNot(registration));

      final response = await http.get(Uri.parse(examplesUrl).resolve('/v1/vocab/targets/put%20off/examples'),
          headers: {'Authorization': 'Bearer $token'});
      expect(response.statusCode, 200);
      final rows = (jsonDecode(utf8.decode(response.bodyBytes))['items'] as List)
          .where((r) => [registration, checkup].contains(r['session_id'])).toList();
      expect(rows.map((r) => [r['session_id'], r['topic'], r['role'], r['kind'], r['assistant_first'], r['sentence']]), [
        [checkup, '体检', 'user', 'user_first', null, 'I kept putting it off.'],
        [registration, '报名', 'user', 'user_followup', null, 'Yeah, I put it off.'],
        [registration, '报名', 'assistant', 'assistant_use', true, 'What made you put it off?'],
      ]);
      final spoken = rows.map((r) => DateTime.parse(r['spoken_at'] as String).toUtc()).toList();
      expect(spoken[0], registrationDay.add(const Duration(days: 2, seconds: 1)));
      expect(spoken[1].isAfter(spoken[2]), isTrue);
      expect((await backend.vocabularyTargets()).singleWhere((t) => t.word == target.word).status, VocabStatus.queued);
    }, skip: examplesUrl.isEmpty ? 'Requires the disposable personal HTTP backend' : false);

    for (final ending in ['new call', 'new call error', 'newer turn', 'same turn']) {
      test('REST fallback binds its result to the originating turn ($ending)', () async {
        const url = String.fromEnvironment('VELA_TEST_MEMORY_URL');
        final pending = Completer<http.Response>();
        final requested = Completer<void>();
        final saves = <List<dynamic>>[];
        final speech = _MockSpeechSynthesizer();
        const oldReply = "Try saying 'across the meadow'.";
        const currentReply = 'Tell me more about the new city.';
        http.Response reply(String text) => http.Response(jsonEncode({
          'candidates': [{'content': {'parts': [{'text': text}]}}]
        }), 200);
        final rest = GeminiRestService(client: MockClient((request) async {
          final payload = jsonDecode(request.body);
          if (payload['generationConfig']['responseMimeType'] == 'application/json') return reply('[]');
          if (!requested.isCompleted) {
            requested.complete();
            return pending.future;
          }
          return reply(currentReply);
        }));
        final controller = VelaController(
          storage: InMemoryVelaStorage(), speechSynthesizer: speech,
          audioEngine: VelaAudioEngine(player: _NoopPcmPlayer()),
          // Keep setup incomplete so the normal text entry point chooses HTTP.
          liveService: GeminiLiveService(channelFactory: (_) => _FakeWebSocketChannel()),
          restService: rest,
          memoryBackend: MemoryBackend(
            baseUrl: url.isEmpty ? 'http://localhost' : url,
            token: url.isEmpty ? 'test' : const String.fromEnvironment('VELA_TEST_MEMORY_TOKEN'),
            client: url.isEmpty ? MockClient((request) async {
              if (request.method == 'PUT') saves.add(jsonDecode(request.body)['turns'] as List);
              return http.Response(request.method == 'PUT' ? '{"saved":1}' : '{"status":"unknown","evidence":[]}', 200);
            }) : null,
          ),
        );
        addTearDown(controller.dispose);
        await controller.initialize();
        await controller.updateSettings(controller.settings.copyWith(apiKey: 'test', preferDemoMode: false));
        final first = controller.sendUserMessage('Tobin lives in Riga.');
        await requested.future.timeout(const Duration(seconds: 4));
        if (ending.startsWith('new call')) {
          await controller.endSession();
          await controller.startSession(voiceEnabled: false, playGreeting: false);
        }
        if (ending != 'same turn') await controller.sendUserMessage('Piers lives in Bonn.');
        final priorError = controller.lastError;
        pending.complete(ending == 'new call error' ? http.Response('', 503) : reply(oldReply));
        await first;
        final texts = controller.currentTranscript.map((turn) => turn.text).toList();
        final spoken = List.of(speech.spokenTexts);
        final lastError = controller.lastError;
        await controller.endSession();
        final expected = [
          if (!ending.startsWith('new call')) 'Tobin lives in Riga.',
          if (ending != 'same turn') ...['Piers lives in Bonn.', currentReply] else oldReply,
        ];
        expect(texts, expected);
        expect(spoken, ending == 'same turn' ? [oldReply] : [currentReply]);
        expect(lastError, priorError);
        if (url.isEmpty) expect(saves.last.map((turn) => turn['text']), expected);
      });
    }

    test('Traditional ASR name repair passes the local gate with original evidence', () async {
      const cue = '剛 才 那 個 名 字 說 錯 了。';
      const location = '我 的 語 伴 是 Marta。';
      expect(MemoryBackend.isResidenceLookup('我 的 語 伴 住 在 哪 裡？'), isTrue);
      final backend = MemoryBackend(baseUrl: 'http://localhost', token: 'test',
        client: MockClient((request) async {
          final body = jsonDecode(utf8.decode(request.bodyBytes)) as Map;
          expect((body['turns'] as List).map((t) => t['text']), [location, cue]);
          return http.Response('{"message":"Did you mean Marta or Nina?"}', 200);
        }));
      addTearDown(backend.close);
      final turns = [
        for (final text in [location, cue])
          TranscriptTurn(id: text, isUser: true, text: text, timestamp: DateTime.utc(2026)),
      ];
      expect(await backend.clarification(turns, inputComplete: false), 'Did you mean Marta or Nina?');
    });

    test('older memory servers can ask but cannot acknowledge an unfinished name correction', () async {
      var reply = '{"message":"Did you mean Marta or Nina?"}';
      final backend = MemoryBackend(baseUrl: 'http://localhost', token: 'test',
          client: MockClient((_) async => http.Response(reply, 200)));
      addTearDown(backend.close);
      final turns = [TranscriptTurn(id: 'cue', isUser: true, text: 'I got the name wrong.', timestamp: DateTime.utc(2026))];
      expect(await backend.clarification(turns, inputComplete: false), 'Did you mean Marta or Nina?');
      reply = '{"message":"Understood, you meant Nia."}';
      expect(await backend.clarification(turns, inputComplete: false), isNull);
      expect(await backend.clarification(turns), 'Understood, you meant Nia.');
      reply = '{"message":"An acknowledgement?","is_question":false}';
      expect(await backend.clarification(turns, inputComplete: false), isNull);
    });

    for (final boundary in ['interrupted', 'turnComplete', 'inputFinished', 'interleavedDoubt', 'interleavedYes']) {
      test('spoken clarification saves only a completed confirmation ($boundary)', () async {
        const url = String.fromEnvironment('VELA_TEST_MEMORY_URL');
        final (original, replacement, second, day) = switch (boundary) {
          'interrupted' => ('Mira', 'Mina', 'Ivan', 1),
          'turnComplete' => ('Lara', 'Laura', 'Finn', 2),
          'interleavedDoubt' => ('Della', 'Delia', 'Zane', 4),
          'interleavedYes' => ('Mabel', 'Mavis', 'Otis', 5),
          _ => ('Sara', 'Sera', 'Olin', 3),
        };
        var at = DateTime.utc(2026, 2, day);
        final socket = _FakeWebSocketChannel();
        final controller = VelaController(
          clock: () => at,
          storage: InMemoryVelaStorage(),
          speechSynthesizer: _MockSpeechSynthesizer(),
          audioEngine: VelaAudioEngine(player: _NoopPcmPlayer()),
          memoryBackend: MemoryBackend(baseUrl: url, token: const String.fromEnvironment('VELA_TEST_MEMORY_TOKEN')),
          restService: GeminiRestService(client: MockClient((_) async => http.Response('', 503))),
          liveService: GeminiLiveService(channelFactory: (_) => socket),
        );
        addTearDown(controller.dispose);
        await controller.initialize();
        await controller.updateSettings(controller.settings.copyWith(apiKey: 'test', preferDemoMode: false));
        await controller.startSession(voiceEnabled: false, playGreeting: false);
        socket.emitServerFrame('{"setupComplete":{}}');
        Future<void> content(Map<String, dynamic> fields) async {
          at = at.add(const Duration(seconds: 15));
          socket.emitServerFrame(jsonEncode({'serverContent': fields}));
          await Future<void>.delayed(Duration.zero);
        }
        await content({'inputTranscription': {'text':
            '$original lives in York. $second lives in Rome. $original is my speaking partner.'},
          'turnComplete': true});
        for (var i = 0; i < 37; i++) {
          await content({'inputTranscription': {'text': '今天接着聊画画。'},
            'outputTranscription': {'text': 'Tell me about drawing number $i.'}, 'turnComplete': true});
        }
        void requestClarification(String id) {
          socket.emitServerFrame(jsonEncode({'toolCall': {'functionCalls': [
            {'id': id, 'name': 'clarify_memory_name', 'args': {}}
          ]}}));
        }
        Future<String?> toolMessage(String id) async {
          final deadline = DateTime.now().add(const Duration(seconds: 8));
          while (!socket.sentFrames.last.contains('"id":"$id"') && DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          final result = jsonDecode(socket.sentFrames.last)['toolResponse']['functionResponses'].single;
          expect(result['id'], id);
          return result['response']['message'] as String?;
        }
        Future<String> clarify(String input, String id) async {
          if (boundary == 'inputFinished') {
            requestClarification(id);
            await Future<void>.delayed(const Duration(milliseconds: 35));
            if (id == 'which') {
              await content({'inputTranscription': {'text': '刚才那个'}});
              await Future<void>.delayed(const Duration(milliseconds: 30));
              await content({'inputTranscription': {'text': '名字说错了。', 'finished': true}});
            } else {
              await content({'inputTranscription': {'text': input, 'finished': true}});
            }
          } else {
            await content({'inputTranscription': {'text': input}});
            requestClarification(id);
          }
          final message = await toolMessage(id);
          expect(message, isNotNull, reason: 'Tool $id needs this turn’s user caption');
          await content({'outputTranscription': {'text': message}, 'turnComplete': true});
          return message!;
        }
        if (boundary == 'inputFinished') {
          // No assistant caption followed the previous input. Its text must
          // not be mistaken for a new, still missing input.
          await content({'inputTranscription': {'text': '刚才那个名字说错了。'}, 'turnComplete': true});
          requestClarification('missing');
          expect(await toolMessage('missing'), isNull);
          requestClarification('cancelled');
          socket.emitServerFrame(jsonEncode({'toolCallCancellation': {'ids': ['cancelled']}}));
        }
        expect(await clarify('刚才那个名字说错了。', 'which'), contains('$original、$second'));
        expect(await clarify('$original.', 'old'), contains('正确的名字'));
        expect(await clarify('$replacement.', 'new'), contains('对吗'));
        expect(socket.sentFrames.where((s) => s.contains('"id":"cancelled"')), isEmpty);
        final uncertain = boundary == 'interleavedDoubt';
        final interleaved = uncertain || boundary == 'interleavedYes';
        if (interleaved) {
          await content({'inputTranscription': {'text': uncertain ? '对' : 'Ye'}});
          requestClarification('still-speaking');
          if (uncertain) {
            expect(await toolMessage('still-speaking'), isNull, reason: 'The speaker may qualify this yes');
          }
          await content({'outputTranscription': {'text': 'I see'}});
          await content({'inputTranscription': {'text': uncertain ? '，但我也不确定。' : 's.', 'finished': true}});
          if (uncertain) requestClarification('qualified');
          expect(await toolMessage(uncertain ? 'qualified' : 'still-speaking'),
              uncertain ? isNull : contains(replacement));
          await content({'outputTranscription': {'text': '.'}, 'turnComplete': true});
        } else {
          await content({'inputTranscription': {'text': '对。'}, if (boundary == 'turnComplete') 'turnComplete': true});
        }
        if (boundary == 'inputFinished') {
          requestClarification('before-finished');
          expect(await toolMessage('before-finished'), isNull, reason: 'A lone yes is still streaming');
          await content({'inputTranscription': {'finished': true}});
          requestClarification('after-finished');
          expect(await toolMessage('after-finished'), contains(replacement));
          await content({'outputTranscription': {'text': 'Got it'}});
        }
        final result = await controller.endSession();
        if (interleaved) {
          final reader = MemoryBackend(baseUrl: url, token: const String.fromEnvironment('VELA_TEST_MEMORY_TOKEN'));
          addTearDown(reader.close);
          final beforeName = await reader.recall('Where does $original live?');
          final afterName = await reader.recall('Where does $replacement live?');
          expect([beforeName['answer'], afterName['answer']], uncertain
              ? ['York', 'unknown'] : ['unknown', 'York']);
        }
        expect(result!.episode.memoriesExtractedCount, boundary == 'interrupted' || uncertain ? 3 : 6);
      }, skip: const String.fromEnvironment('VELA_TEST_MEMORY_URL').isEmpty);
    }

    test('reopening reconciles a committed call after every acknowledgement was lost', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      const url = String.fromEnvironment('VELA_TEST_MEMORY_URL');
      const observation = 'Sofia lives in Nantes.';
      final forward = http.Client();
      addTearDown(forward.close);
      var reopened = false;
      var attempts = 0;
      var checks = 0;
      var checkpointWasReady = false;
      String? digest;
      String? session;
      final socket = _FakeWebSocketChannel();
      VelaController launch() => VelaController(
        storage: SharedPreferencesVelaStorage(preferences: prefs),
        liveService: GeminiLiveService(channelFactory: (_) => socket),
        audioEngine: VelaAudioEngine(player: _NoopPcmPlayer()),
        speechSynthesizer: _MockSpeechSynthesizer(),
        restService: GeminiRestService(client: MockClient((_) async => http.Response('', 503))),
        memoryBackend: MemoryBackend(baseUrl: url.isEmpty ? 'http://localhost' : url,
          token: const String.fromEnvironment('VELA_TEST_MEMORY_TOKEN', defaultValue: 'test'),
          client: MockClient((req) async {
            if (req.url.path.startsWith('/v1/vocab/')) return http.Response('{"items":[]}', 200);
            if (req.url.path == '/v1/clarification') return http.Response('{"message":null}', 200);
            if (req.method == 'PUT') {
              expect(reopened, isFalse);
              attempts++;
              session = req.url.pathSegments.last;
              digest = sha256.convert(req.bodyBytes).toString();
              checkpointWasReady = (prefs.getString('vela_episodes_v1') ?? '').contains(digest!);
              if (url.isNotEmpty) {
                final saved = await forward.put(req.url, headers: req.headers, body: req.bodyBytes);
                expect(saved.statusCode, 200);
              }
              throw http.ClientException('synthetic lost reply');
            }
            if (!reopened) return http.Response('', 503);
            expect(req.url.path, '/v1/sessions/receipts');
            expect(jsonDecode(utf8.decode(req.bodyBytes)), {'sessions':[session]});
            checks++;
            if (url.isNotEmpty) return forward.post(req.url, headers: req.headers, body: req.bodyBytes);
            return http.Response(jsonEncode({'items':[{
              'session':session, 'digest':digest, 'saved':1, 'limited_turns':0,
            }]}), 200);
          })),
      );
      final first = launch();
      await first.initialize();
      await first.updateSettings(first.settings.copyWith(apiKey:'test', preferDemoMode:false));
      await first.startSession(voiceEnabled:false, playGreeting:false);
      socket.emitServerFrame('{"setupComplete":{}}');
      await Future<void>.delayed(Duration.zero);
      await first.sendUserMessage(observation);
      final ended = await first.endSession();
      expect(ended!.episode.memoriesExtractedCount, 0);
      expect(first.lastError, contains('未确认'));
      expect(prefs.getString('vela_episodes_v1'), isNot(contains(observation)));
      first.dispose();

      reopened = true;
      final second = launch();
      addTearDown(second.dispose);
      await second.initialize();
      final restored = second.episodes.singleWhere((e) => e.id == 'ep_$session');
      expect(restored.memoriesExtractedCount, 1);
      expect(checkpointWasReady, isTrue);
      expect([attempts, checks], [2, 1]);
      final raw = prefs.getString('vela_episodes_v1')!;
      expect(raw, isNot(contains(digest!)));
      expect(raw, isNot(contains(observation)));
      final third = launch();
      addTearDown(third.dispose);
      await third.initialize();
      expect(third.episodes.singleWhere((e) => e.id == restored.id).memoriesExtractedCount, 1);
      expect(checks, 1);
    });

    test('hour-long call waits for a resumable turn and keeps the last reply across a pause', () async {
      final channels = <_FakeWebSocketChannel>[];
      final storage = InMemoryVelaStorage();
      var at = DateTime.utc(2026);
      final controller = VelaController(
        clock: () => at,
        storage: storage,
        speechSynthesizer: _MockSpeechSynthesizer(),
        audioEngine: VelaAudioEngine(player: _NoopPcmPlayer()),
        memoryBackend: MemoryBackend(baseUrl: 'http://localhost', token: 'test',
          client: MockClient((_) async => http.Response('{"saved":0}', 200))),
        restService: GeminiRestService(client: MockClient((_) async => http.Response('', 503))),
        liveService: GeminiLiveService(channelFactory: (_) {
          final socket = _FakeWebSocketChannel();
          channels.add(socket);
          return socket;
        }),
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.updateSettings(controller.settings.copyWith(apiKey: 'test', preferDemoMode: false));
      await controller.startSession(voiceEnabled: false, playGreeting: false);
      channels.first.emitServerFrame('{"setupComplete":{}}');
      await Future<void>.delayed(Duration.zero);
      const registration = 'I put off registration until my sister could split the fee.';
      for (var i = 0; i < 120; i++) {
        await controller.sendUserMessage(switch (i) {
          3 => '$registration ${'后来我们沿着河一直走。' * 110}',
          119 => '回来后我们接着聊灯塔。',
          _ => 'What happened on day $i?',
        });
        at = at.add(const Duration(seconds: 15));
        channels.first.emitServerFrame(jsonEncode({'serverContent': {
          'outputTranscription': {'text': i == 119 ? 'We left the lantern by the blue door.' : 'That was day $i.'},
          'turnComplete': true,
        }}));
        await Future<void>.delayed(Duration.zero);
        at = at.add(const Duration(seconds: 15));
      }
      channels.first.emitServerFrame('{"sessionResumptionUpdate":{"resumable":true,"newHandle":"before-turn"}}');
      channels.first.emitServerFrame('{"sessionResumptionUpdate":{"resumable":false}}');
      channels.first.emitServerFrame('{"goAway":{"timeLeft":"4s"}}');
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(channels, hasLength(1));
      channels.first.emitServerFrame('{"sessionResumptionUpdate":{"resumable":true,"newHandle":"after-turn"}}');
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(channels, hasLength(2));
      expect(jsonDecode(channels.last.sentFrames.first)['setup']['sessionResumption']['handle'], 'after-turn');
      at = at.add(const Duration(minutes: 2));
      channels.last.emitServerFrame('{"setupComplete":{}}');
      channels.last.emitServerFrame(jsonEncode({'toolCall': {'functionCalls': [
        {'id': 'resume', 'name': 'recall_session_context', 'args': {'question': '刚才说到哪里？'}}
      ]}}));
      await Future<void>.delayed(Duration.zero);
      final reply = jsonDecode(channels.last.sentFrames.last)['toolResponse']['functionResponses'].single;
      final recent = reply['response']['recent'] as List;
      expect(recent[recent.length - 2]['text'], '回来后我们接着聊灯塔。');
      expect(recent.last['text'], 'We left the lantern by the blue door.');
      expect(utf8.encode(jsonEncode(reply['response'])).length, lessThanOrEqualTo(6400));
      channels.last.emitServerFrame(jsonEncode({'toolCall': {'functionCalls': [
        {'id': 'registration', 'name': 'recall_session_context', 'args': {'question': 'Why did I wait to finish registration?'}}
      ]}}));
      await Future<void>.delayed(Duration.zero);
      final followUp = jsonDecode(channels.last.sentFrames.last)['toolResponse']['functionResponses'].single;
      expect(followUp['id'], 'registration');
      expect(followUp['response']['earlier'], contains(predicate((dynamic row) =>
          row['role'] == 'user' && (row['text'] as String).contains(registration))));
      expect(utf8.encode(jsonEncode(followUp['response'])).length, lessThanOrEqualTo(6400));
      await controller.endSession();
      expect(await storage.loadSessionResumptionHandle(), isNull);
      await controller.startSession(voiceEnabled: false, playGreeting: false);
      expect(jsonDecode(channels.last.sentFrames.first)['setup']['sessionResumption'], isEmpty);
      expect(controller.currentTranscript, isEmpty);
      await controller.endSession();
    });

    test('personal backend asks which person before committing a spoken name repair', () async {
      const url = String.fromEnvironment('VELA_TEST_MEMORY_URL');
      final channel = _FakeWebSocketChannel();
      final controller = VelaController(
        storage: InMemoryVelaStorage(), speechSynthesizer: _MockSpeechSynthesizer(),
        audioEngine: VelaAudioEngine(player: _NoopPcmPlayer()),
        memoryBackend: MemoryBackend(baseUrl:url, token:const String.fromEnvironment('VELA_TEST_MEMORY_TOKEN')),
        restService: GeminiRestService(client:MockClient((_) async => http.Response('',503))),
        liveService: GeminiLiveService(channelFactory: (_) => channel),
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.updateSettings(controller.settings.copyWith(apiKey:'test',preferDemoMode:false));
      await controller.startSession(voiceEnabled:false,playGreeting:false);
      expect(channel.sentFrames.first, contains('clarify_memory_name'));
      channel.emitServerFrame('{"setupComplete":{}}');
      await Future<void>.delayed(Duration.zero);
      await controller.sendUserMessage('Dora lives in Nice. Paul lives in Bern.');
      for (var i = 0; i < 40; i++) {
        await controller.sendUserMessage('Let us keep talking about the garden.');
      }
      await controller.sendUserMessage('刚才那个名字说错了。');
      expect(controller.currentTranscript.last.text, contains('Dora、Paul'));
      await controller.sendUserMessage('Dora.');
      expect(controller.currentTranscript.last.text, contains('正确的名字'));
      await controller.sendUserMessage('Doris.');
      expect(controller.currentTranscript.last.text, contains('对吗'));
      await controller.sendUserMessage('对。');
      expect(controller.currentTranscript.last.text, contains('住在 Nice 的 Doris'));
      final reflection = await controller.endSession();
      expect(reflection!.episode.memoriesExtractedCount, 4);
    }, skip: const String.fromEnvironment('VELA_TEST_MEMORY_URL').isEmpty);

    test('personal memory saves once and resolves the current partner in a new call', () async {
      const localUrl = String.fromEnvironment('VELA_TEST_MEMORY_URL');
      final mockRequests = <http.Request>[];
      final mockClient = MockClient((req) async {
        mockRequests.add(req);
        expect(req.headers['Authorization'], 'Bearer test');
        if (req.method == 'GET' && req.url.path.startsWith('/v1/vocab/')) {
          return http.Response('{"items":[],"next":null}', 200);
        }
        if (req.method == 'PUT') {
          expect(jsonDecode(req.body)['turns'].last['role'], 'user');
          return http.Response('{"saved":2}', 200);
        }
        final data = jsonDecode(utf8.decode(req.bodyBytes));
        if (data['question'] == 'Where does Mae live?') {
          expect(data['current_residences'].single['text'], contains('Mae lives in Lima'));
          return http.Response('{"status":"found","scope":"residence_lookup","answer":"Lima"}', 200);
        }
        expect(data['question'], '我现在的口语搭档住哪儿？');
        return http.Response('{"status":"found","answer":"Lima","evidence":[{},{}]}', 200);
      });
      final channels = <_FakeWebSocketChannel>[];
      final controller = VelaController(
        memoryBackend: localUrl.isEmpty
            ? MemoryBackend(baseUrl: 'http://localhost', token: 'test', client: mockClient)
            : MemoryBackend(baseUrl: localUrl, token: const String.fromEnvironment('VELA_TEST_MEMORY_TOKEN')),
        storage: InMemoryVelaStorage(),
        speechSynthesizer: _MockSpeechSynthesizer(),
        audioEngine: VelaAudioEngine(player: _NoopPcmPlayer()),
        restService: GeminiRestService(client: MockClient((_) async => http.Response('', 503))),
        liveService: GeminiLiveService(channelFactory: (_) {
          final channel = _FakeWebSocketChannel();
          channels.add(channel);
          return channel;
        }),
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.updateSettings(controller.settings.copyWith(apiKey: 'test', preferDemoMode: false));
      await controller.startSession(voiceEnabled: false, playGreeting: false);
      expect(channels.single.sentFrames.first, contains('recall_memory'));
      expect(channels.single.sentFrames.first, contains('recall_session_context'));
      channels.single.emitServerFrame('{"setupComplete":{}}');
      await Future<void>.delayed(Duration.zero);
      await controller.sendUserMessage('Mae is my new speaking partner. Mae lives in Lima.');
      channels.single.emitServerFrame(jsonEncode({'toolCall': {'functionCalls': [
        {'id': 'active', 'name': 'recall_session_context', 'args': {'question': 'What did I just say?'}}
      ]}}));
      await Future<void>.delayed(Duration.zero);
      final active = jsonDecode(channels.single.sentFrames.last)['toolResponse']['functionResponses'].single;
      expect(active['response']['recent'].last['text'], contains('Mae lives in Lima'));
      channels.single.emitServerFrame(jsonEncode({'toolCall': {'functionCalls': [
        {'id':'place', 'name':'recall_session_context', 'args':{'question':'Where does Mae live?'}}
      ]}}));
      final until = DateTime.now().add(const Duration(seconds: 5));
      while (!channels.single.sentFrames.last.contains('"id":"place"') && DateTime.now().isBefore(until)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final place = jsonDecode(channels.single.sentFrames.last)['toolResponse']['functionResponses'].single;
      expect(place['response']['scope'], 'residence_lookup');
      expect(place['response']['answer'], 'Lima');
      final closing = controller.endSession();
      expect(identical(closing, controller.endSession()), isTrue);
      final result = await closing;
      expect(result!.episode.memoriesExtractedCount, 2);
      expect(result.generatedPolishCards, isEmpty);
      if (localUrl.isNotEmpty) {
        final history = await controller.loadSharedCalls();
        final saved = history.calls.singleWhere((call) => 'ep_${call.id}' == result.episode.id);
        expect(saved.saved, 2);
        expect(saved.turns, 1);
        expect(saved.seconds, result.episode.durationSeconds);
        final progress = await controller.loadSharedFloor();
        expect(progress.days, hasLength(7));
        expect(progress.days.last.turns, greaterThanOrEqualTo(1));
      }
      await controller.startSession(voiceEnabled: false, playGreeting: false);
      final channel = channels.last;
      channel.emitServerFrame('{"setupComplete":{}}');
      channel.emitServerFrame(jsonEncode({'toolCall': {'functionCalls': [
        {'id': 'call-2', 'name': 'recall_memory', 'args': {'question': '我现在的口语搭档住哪儿？'}}
      ]}}));
      final deadline = DateTime.now().add(const Duration(seconds: 8));
      while (!channel.sentFrames.any((frame) => frame.contains('"toolResponse"')) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final reply = jsonDecode(channel.sentFrames.last)['toolResponse']['functionResponses'].single;
      expect(reply['id'], 'call-2');
      expect(reply['response']['answer'], 'Lima');
      expect(reply['response']['evidence'], hasLength(2));
      if (localUrl.isEmpty) {
        expect(mockRequests.map((r) => r.method), ['GET', 'GET', 'POST', 'PUT', 'GET', 'POST']);
        expect(mockRequests.where((r) => r.method == 'GET').map((r) => r.url.path),
            ['/v1/vocab/targets', '/v1/vocab/plan', '/v1/vocab/plan']);
      }
      await controller.endSession();
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('one simulated hour waits for the current turn on twelve connection changes', () {
      fakeAsync((time) {
        final sockets = <_FakeWebSocketChannel>[];
        final live = GeminiLiveService(channelFactory: (_) {
          final socket = _FakeWebSocketChannel();
          sockets.add(socket);
          return socket;
        });
        unawaited(live.connect(settings: const AppSettings(), systemInstruction: 'Vela'));
        time.flushMicrotasks();
        int stale = 0;
        for (var i = 0; i < 12; i++) {
          final peer = sockets.last;
          peer.emitServerFrame('{"setupComplete":{}}');
          peer.emitServerFrame('{"sessionResumptionUpdate":{"resumable":true,"newHandle":"past-$i"}}');
          time.flushMicrotasks();
          time.elapse(const Duration(seconds: 298));
          switch (i % 4) {
            case 0:
              live.sendTextTurn('今天又聊到灯塔了。');
            case 1:
              peer.emitServerFrame('{"serverContent":{"inputTranscription":{"text":"I put it off."}}}');
            case 2:
              peer.emitServerFrame('{"serverContent":{"outputTranscription":{"text":"What happened?"}}}');
            case 3:
              peer.emitServerFrame('{"serverContent":{"modelTurn":{"parts":[{"inlineData":{"mimeType":"audio/pcm","data":"AAA="}}]}}}');
          }
          peer.emitServerFrame('{"goAway":{"timeLeft":"4s"}}');
          time.elapse(const Duration(seconds: 1));
          peer.emitServerFrame('{"serverContent":{"turnComplete":true}}');
          peer.emitServerFrame('{"sessionResumptionUpdate":{"resumable":true,"newHandle":"current-$i"}}');
          // The real transport bounds closing the old socket at one second.
          time.elapse(const Duration(seconds: 1));
          expect(sockets, hasLength(i + 2), reason: 'change $i');
          final setup = jsonDecode(sockets.last.sentFrames.single)['setup'];
          if (setup['sessionResumption']['handle'] != 'current-$i') stale++;
          expect(setup['contextWindowCompression']['slidingWindow'], isEmpty);
          expect(setup['systemInstruction']['parts'].single['text'], 'Vela');
        }
        expect(time.elapsed, const Duration(hours: 1));
        unawaited(live.disconnect());
        time.elapse(const Duration(seconds: 10));
        unawaited(live.dispose());
        time.flushMicrotasks();
        expect(sockets, hasLength(13));
        debugPrint('stale checkpoints: $stale/12');
        expect(time.nonPeriodicTimerCount, 0);
        expect(stale, 0);
      });
    });

    test('goAway deadline falls back to the last usable checkpoint', () async {
      final channels = <_FakeWebSocketChannel>[];
      final live = GeminiLiveService(channelFactory: (_) {
        final channel = _FakeWebSocketChannel();
        channels.add(channel);
        return channel;
      });
      addTearDown(live.dispose);
      await live.connect(settings: const AppSettings(enableSessionResumption: true), systemInstruction: 'Vela');
      channels.first.emitServerFrame('{"sessionResumptionUpdate":{"resumable":true,"newHandle":"usable"}}');
      channels.first.emitServerFrame('{"sessionResumptionUpdate":{"resumable":false,"newHandle":"ignore"}}');
      channels.first.emitServerFrame('{"goAway":{"timeLeft":"0.5s"}}');
      await Future<void>.delayed(const Duration(milliseconds: 450));
      expect(channels, hasLength(2));
      expect(jsonDecode(channels.last.sentFrames.first)['setup']['sessionResumption']['handle'], 'usable');
      await live.disconnect();
      await live.connect(settings: const AppSettings(enableSessionResumption: true), systemInstruction: 'Vela');
      expect(jsonDecode(channels.last.sentFrames.first)['setup']['sessionResumption'], isEmpty);
    });

    test('automatically reconnects with latest handle after sessionResumptionUpdate + goAway', () async {
      final createdChannels = <_FakeWebSocketChannel>[];
      final live = GeminiLiveService(
        channelFactory: (Uri uri) {
          final ch = _FakeWebSocketChannel();
          createdChannels.add(ch);
          return ch;
        },
      );

      final events = <GeminiLiveEvent>[];
      final sub = live.events.listen(events.add);

      const settings = AppSettings(
        apiKey: 'live-test-key',
        enableContextCompression: true,
        enableSessionResumption: true,
      );

      await live.connect(
        settings: settings,
        systemInstruction: 'You are Vela.',
      );

      expect(createdChannels, hasLength(1));
      final firstSetup = jsonDecode(
        createdChannels.first.sentFrames.single as String,
      ) as Map<String, dynamic>;
      expect(
        (firstSetup['setup'] as Map<String, dynamic>)['sessionResumption'],
        equals(<String, dynamic>{}),
      );

      // Server confirms setup, sends resumption handle, then issues goAway!
      createdChannels.first.emitServerFrame(jsonEncode(<String, dynamic>{
        'setupComplete': <String, dynamic>{},
      }));
      createdChannels.first.emitServerFrame(jsonEncode(<String, dynamic>{
        'sessionResumptionUpdate': <String, dynamic>{
          'newHandle': 'seamless_token_v2',
          'resumable': true,
        },
      }));
      createdChannels.first.emitServerFrame(jsonEncode(<String, dynamic>{
        'goAway': <String, dynamic>{'timeLeft': '5s'},
      }));

      // Wait for proactive 150ms goAway handoff timer to open 2nd socket.
      await Future<void>.delayed(const Duration(milliseconds: 260));

      expect(createdChannels, hasLength(2));
      expect(live.reconnectCount, 1);
      expect(live.resumptionHandle, 'seamless_token_v2');

      final secondSetup = jsonDecode(
        createdChannels[1].sentFrames.single as String,
      ) as Map<String, dynamic>;
      expect(
        (secondSetup['setup'] as Map<String, dynamic>)['sessionResumption'],
        equals(<String, dynamic>{'handle': 'seamless_token_v2'}),
      );

      await sub.cancel();
      await live.dispose();
    });

    test('GeminiRestService probes connection and parses structured JSON responses', () async {
      final mockClient = MockClient((http.Request req) async {
        expect(req.url.host, 'proxy.vela.dev');
        expect(req.url.port, 8443);
        expect(req.headers['x-goog-api-key'], 'rest-key');
        expect(req.url.hasQuery, isFalse);

        final body = jsonDecode(req.body) as Map<String, dynamic>;
        final contents = body['contents'] as List<dynamic>;
        final firstText =
            (((contents.first as Map<String, dynamic>)['parts'] as List).first
                    as Map<String, dynamic>)['text']
                .toString();

        if (firstText.contains('Reply with OK.')) {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'candidates': <Map<String, dynamic>>[
                <String, dynamic>{
                  'content': <String, dynamic>{
                    'parts': <Map<String, dynamic>>[
                      <String, dynamic>{'text': 'OK'},
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }

        // How do you say response
        return http.Response(
          jsonEncode(<String, dynamic>{
            'candidates': <Map<String, dynamic>>[
              <String, dynamic>{
                'content': <String, dynamic>{
                  'parts': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'text': jsonEncode(<String, dynamic>{
                        'casualOption': "I'm honestly just coasting today.",
                        'polishedOption':
                            "I've decided to take my foot off the gas today.",
                        'nuanceTip': 'coasting 更符合朋友间松弛口语。',
                      }),
                    },
                  ],
                },
              },
            ],
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      });

      final rest = GeminiRestService(client: mockClient);
      const settings = AppSettings(
        apiKey: 'rest-key',
        customHost: 'proxy.vela.dev:8443',
        useTls: true,
        preferDemoMode: false,
      );

      final probe = await rest.testConnection(settings);
      expect(probe.ok, isTrue);
      expect(probe.statusCode, 200);

      final phrase = await rest.howDoYouSay(
        chinesePhrase: '今天想稍微摆烂一下',
        settings: settings,
      );
      expect(phrase.casualOption, contains('coasting'));
      expect(phrase.polishedOption, isNotEmpty);
      expect(phrase.sourceIsDemo, isFalse);

      rest.dispose();
    });
  });

  group('VelaSpeechSynthesizer orchestration in VelaController', () {
    test(
      'primes & speaks Demo replies, synchronizes Orb state, handles mute, replay, interrupt & endSession',
      () async {
        final mockTts = _MockSpeechSynthesizer();
        final controller = VelaController(
          storage: InMemoryVelaStorage(),
          audioEngine: VelaAudioEngine(player: _NoopPcmPlayer()),
          demoEngine: DemoCompanionEngine(chunkDelay: Duration.zero),
          speechSynthesizer: mockTts,
          clock: () => DateTime(2026, 12, 8, 22, 0),
        );
        addTearDown(controller.dispose);
        await controller.initialize();
        // Early pre-warming of browser voice catalog during initialize()
        expect(mockTts.primeCount, 1);

        // 1. Start session: primes synchronously and speaks opening greeting
        await controller.startSession();
        expect(mockTts.primeCount, greaterThanOrEqualTo(2));
        expect(mockTts.spokenTexts, hasLength(1));
        expect(mockTts.lastVoicePersona, controller.settings.voiceName);

        // Captions finished streaming, yet TTS is still speaking -> Orb stays speaking!
        expect(mockTts.isSpeaking, isTrue);
        expect(controller.orbState, OrbState.speaking);

        // When TTS completes -> Orb transitions smoothly back to listening
        mockTts.completeCurrentUtterance();
        expect(controller.orbState, OrbState.listening);

        // 2. Sending a new user message cancels any active speech first, then speaks new reply
        final stopsBeforeSend = mockTts.stopCount;
        await controller.sendUserMessage(
          'I keep procrastinating on grad prep.',
        );
        expect(mockTts.stopCount, greaterThan(stopsBeforeSend));
        expect(mockTts.spokenTexts, hasLength(2));
        expect(controller.orbState, OrbState.speaking);

        // 3. Interrupting speaking immediately calls stop() & returns Orb to listening
        final stopsBeforeInterrupt = mockTts.stopCount;
        await controller.interruptSpeaking();
        expect(mockTts.stopCount, greaterThan(stopsBeforeInterrupt));
        expect(mockTts.isSpeaking, isFalse);
        expect(controller.orbState, OrbState.listening);

        // 4. Muting speaker immediately calls stop() and suppresses speech on subsequent replies
        await controller.sendUserMessage('Let us keep this momentum going.');
        expect(mockTts.spokenTexts, hasLength(3));
        expect(controller.orbState, OrbState.speaking);

        final stopsBeforeMute = mockTts.stopCount;
        await controller.toggleSpeakerMute();
        expect(controller.isSpeakerMuted, isTrue);
        expect(mockTts.stopCount, greaterThan(stopsBeforeMute));
        expect(controller.orbState, OrbState.listening);

        await controller.sendUserMessage('Testing silent muted turn.');
        expect(mockTts.spokenTexts, hasLength(3)); // Still 3 — not spoken while muted!
        expect(controller.orbState, OrbState.listening);

        // 5. Replaying a sentence unmutes, primes, and speaks aloud
        await controller.replayMessageVoice('Replay this crisp English line.');
        expect(controller.isSpeakerMuted, isFalse);
        expect(mockTts.spokenTexts, hasLength(4));
        expect(mockTts.spokenTexts.last, 'Replay this crisp English line.');
        expect(controller.orbState, OrbState.speaking);

        // 6. Ending session cleanly stops speech synthesis
        final stopsBeforeEnd = mockTts.stopCount;
        await controller.endSession();
        expect(mockTts.stopCount, greaterThan(stopsBeforeEnd));
        expect(mockTts.isSpeaking, isFalse);
        expect(controller.orbState, OrbState.idle);
      },
    );

    test(
      'DemoCompanionEngine.streamReply streams character-by-character with prosody amplitude',
      () async {
        final engine = DemoCompanionEngine(chunkDelay: Duration.zero);
        const sample = 'Hey, keep rolling!';
        final chunks = await engine.streamReply(sample).toList();

        expect(chunks.length, sample.runes.length);
        for (var i = 0; i < chunks.length; i++) {
          expect(chunks[i].accumulatedText, sample.substring(0, i + 1));
          expect(chunks[i].isFinal, i == chunks.length - 1);
        }

        // Comma pause drops amplitude softly to 0.14
        final commaIdx = sample.indexOf(',');
        expect(chunks[commaIdx].amplitude, 0.14);

        // Active letter modulates within organic speech band 0.28..0.86
        final letterIdx = sample.indexOf('k');
        expect(chunks[letterIdx].amplitude, inInclusiveRange(0.28, 0.86));

        // Final chunk rests cleanly at 0.0
        expect(chunks.last.amplitude, 0.0);
        expect(chunks.last.accumulatedText, sample);
      },
    );
  });
}

class _MockSpeechSynthesizer implements VelaSpeechSynthesizer {
  int primeCount = 0;
  int stopCount = 0;
  final List<String> spokenTexts = <String>[];
  String? lastVoicePersona;

  bool _speaking = false;
  VoidCallback? _pendingOnComplete;
  Completer<void>? _pendingCompleter;

  @override
  bool get isSupported => true;

  @override
  bool get isSpeaking => _speaking;

  @override
  void prime() {
    primeCount += 1;
  }

  @override
  Future<void> speak(
    String text, {
    required String voicePersona,
    double rate = 1.0,
    VoidCallback? onStart,
    VoidCallback? onComplete,
  }) {
    spokenTexts.add(text);
    lastVoicePersona = voicePersona;
    _speaking = true;
    _pendingOnComplete = onComplete;
    _pendingCompleter = Completer<void>();
    onStart?.call();
    return _pendingCompleter!.future;
  }

  void completeCurrentUtterance() {
    if (!_speaking) return;
    _speaking = false;
    final cb = _pendingOnComplete;
    final c = _pendingCompleter;
    _pendingOnComplete = null;
    _pendingCompleter = null;
    cb?.call();
    if (c != null && !c.isCompleted) {
      c.complete();
    }
  }

  @override
  Future<void> stop() async {
    stopCount += 1;
    _speaking = false;
    _pendingOnComplete = null;
    final c = _pendingCompleter;
    _pendingCompleter = null;
    if (c != null && !c.isCompleted) {
      c.complete();
    }
  }

  @override
  void dispose() {
    _speaking = false;
    _pendingOnComplete = null;
  }
}

class _NoopPcmPlayer implements VelaPcmPlayer {
  @override
  Future<void> dispose() async {}

  @override
  Future<void> enqueuePcm24k(Uint8List pcmBytes) async {}

  @override
  Future<void> flush() async {}

  @override
  Future<void> interrupt() async {}

  @override
  Stream<double> get outputAmplitudeStream => const Stream<double>.empty();

  @override
  Future<void> unlock() async {}
}

class _FakeWebSocketChannel implements WebSocketChannel {
  final StreamController<dynamic> _incoming = StreamController<dynamic>.broadcast();
  final List<dynamic> sentFrames = <dynamic>[];
  late final _FakeWebSocketSink _sink = _FakeWebSocketSink(sentFrames);

  void emitServerFrame(dynamic frame) {
    if (!_incoming.isClosed) {
      _incoming.add(frame);
    }
  }

  @override
  Future<void> get ready => Future<void>.value();

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;

  @override
  String? get protocol => null;

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  WebSocketSink get sink => _sink;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWebSocketSink implements WebSocketSink {
  _FakeWebSocketSink(this._sent);

  final List<dynamic> _sent;
  final Completer<void> _done = Completer<void>();

  @override
  void add(dynamic data) => _sent.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<dynamic> addStream(Stream<dynamic> stream) async {
    await for (final item in stream) {
      _sent.add(item);
    }
  }

  @override
  Future<dynamic> close([int? closeCode, String? closeReason]) async {
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<dynamic> get done => _done.future;
}
