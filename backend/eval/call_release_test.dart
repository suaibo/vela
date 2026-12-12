import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:record/record.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/screens/memory_screen.dart';
import 'package:vela/screens/talk_screen.dart';
import 'package:vela/services/audio_engine.dart';
import 'package:vela/services/gemini_live_service.dart';
import 'package:vela/services/gemini_rest_service.dart';
import 'package:vela/services/memory_backend.dart';
import 'package:vela/state/vela_controller.dart';
import 'package:vela/theme/vela_theme.dart';
import 'package:vela/widgets/session_reflection_sheet.dart';

class SilentPlayer implements VelaPcmPlayer {
  @override
  Future<void> dispose() async {}
  final samples = <int>[];
  @override
  Future<void> enqueuePcm24k(Uint8List data) async {
    if (data.length >= 2) samples.add(data[0] + 256 * data[1]);
  }
  @override
  Future<void> flush() async {}
  @override
  Future<void> interrupt() async {}
  @override
  Future<void> unlock() async {}
  @override
  Stream<double> get outputAmplitudeStream => const Stream.empty();
}

class DeferredRecorder implements AudioRecorder {
  final requested = Completer<void>();
  final permission = Completer<bool>();
  final nativeRequested = Completer<void>();
  Completer<void>? nativeGate;
  int starts = 0;
  final samples = StreamController<Uint8List>.broadcast();
  bool active = false;
  @override
  Future<bool> hasPermission({bool request = true}) {
    if (!requested.isCompleted) requested.complete();
    return permission.future;
  }

  @override
  Future<Stream<Uint8List>> startStream(RecordConfig config) async {
    starts++;
    if (!nativeRequested.isCompleted) nativeRequested.complete();
    await nativeGate?.future;
    active = true;
    return samples.stream;
  }

  @override
  Future<bool> isRecording() async => active;
  @override
  Future<String?> stop() async {
    active = false;
    return null;
  }

  @override
  Future<void> dispose() async {
    await samples.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class LocalLive extends GeminiLiveService {
  final frames = StreamController<GeminiLiveEvent>.broadcast(sync: true);
  final initialHandles = <String?>[];
  @override
  Stream<GeminiLiveEvent> get events => frames.stream;
  @override
  Future<void> dispose() async {
    await frames.close();
    await super.dispose();
  }
  @override
  Future<void> connect({
    required AppSettings settings,
    required String systemInstruction,
    String? initialResumptionHandle,
    Future<Map<String, dynamic>> Function(String)? recall,
    FutureOr<Map<String, dynamic>> Function(String)? workingContext,
    Future<String?> Function()? clarifyName,
    Future<Map<String, dynamic>> Function()? wordingHint,
  }) async {
    initialHandles.add(initialResumptionHandle);
  }
}

class InterruptedEpisodeStorage extends InMemoryVelaStorage {
  bool failFinalWrite = false;
  @override
  Future<void> upsertEpisode(ConversationEpisode episode) async {
    if (failFinalWrite && episode.id.startsWith('ep_') && episode.pendingMemoryDigest.isEmpty) {
      throw StateError('Simulated local write failure after remote confirmation');
    }
    await super.upsertEpisode(episode);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Future<VelaController> open({
    AudioRecorder? recorder,
    LocalLive? transport,
    SilentPlayer? player,
    VelaStorage? storage,
    Map<String, dynamic>? committedReceipt,
    Future<void>? saveGate,
    required List<String> saves,
  }) async {
    final c = VelaController(
      storage: storage ?? InMemoryVelaStorage(),
      liveService: transport ?? LocalLive(),
      audioEngine: VelaAudioEngine(player: player ?? SilentPlayer(), recorder: recorder),
      memoryBackend: MemoryBackend(
        baseUrl: 'http://localhost',
        token: 'test',
        client: MockClient((r) async {
          if (committedReceipt != null && r.url.path == '/v1/sessions/receipts') {
            return http.Response(jsonEncode({'items': [committedReceipt]}), 200);
          }
          if (r.method == 'PUT' && r.url.path.startsWith('/v1/sessions/')) {
            saves.add(r.body);
            if (saveGate != null) await saveGate;
            return http.Response('{"saved":1,"limited_turns":0}', 200);
          }
          return http.Response('{"items":[],"status":"unknown","next":null}', 200);
        }),
      ),
      restService: GeminiRestService(
        client: MockClient(
          (r) async => http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'text': '[]'},
                    ],
                  },
                },
              ],
            }),
            200,
          ),
        ),
      ),
    );
    await c.initialize();
    await c.updateSettings(c.settings.copyWith(apiKey: 'synthetic', preferDemoMode: false));
    return c;
  }

  test('continuous audio notifies once per speaking run and preserves PCM order', () async {
    final live = LocalLive();
    final player = SilentPlayer();
    final c = await open(saves: [], transport: live, player: player);
    addTearDown(c.dispose);
    await c.startSession(voiceEnabled: false, playGreeting: false);
    var notifications = 0;
    void onNotify() => notifications++;
    c.addListener(onNotify);
    void chunk(int i) => live.frames.add(GeminiLiveAudioChunkEvent(
          pcmBytes: Uint8List.fromList([i & 255, i >> 8]),
          mimeType: 'audio/pcm;rate=24000',
        ));

    for (var i = 0; i < 300; i++) {
      chunk(i);
    }
    expect(player.samples, List.generate(300, (i) => i));
    expect(c.orbState, OrbState.speaking);
    expect(notifications, 1);
    live.frames.add(const GeminiLiveTurnCompleteEvent());
    expect(c.orbState, OrbState.listening);
    notifications = 0;
    chunk(300);
    chunk(301);
    expect(notifications, 1);
    expect(player.samples.last, 301);
    live.frames.add(const GeminiLiveInterruptedEvent());
    expect(c.orbState, OrbState.listening);
    await c.toggleSpeakerMute();
    notifications = 0;
    chunk(302);
    chunk(303);
    expect(c.orbState, OrbState.speaking);
    expect(notifications, 1);
    expect(player.samples.length, 302);
    c.removeListener(onNotify);
    await c.endSession();
  });

  test('compact captions stay current and older snapshots remain stable', () async {
    final live = LocalLive();
    final c = await open(saves: [], transport: live);
    addTearDown(c.dispose);
    await c.startSession(voiceEnabled: false, playGreeting: false);
    expect(c.latestTranscriptTurn, isNull);
    expect(c.previousTranscriptTurn, isNull);
    live.frames.add(const GeminiLiveInputTranscriptEvent('我拖到'));
    final original = c.currentTranscript;
    expect(c.previousTranscriptTurn, isNull);
    live.frames.add(const GeminiLiveOutputTranscriptEvent('What made you'));
    live.frames.add(const GeminiLiveInputTranscriptEvent('我拖到最后一天'));
    live.frames.add(const GeminiLiveOutputTranscriptEvent('What made you put it off?'));
    expect(c.transcriptLength, 2);
    expect(c.latestTranscriptTurn?.text, 'What made you put it off?');
    expect(c.previousTranscriptTurn?.text, '我拖到最后一天');
    expect(original.single.text, '我拖到');
    live.frames.add(const GeminiLiveTurnCompleteEvent());
    expect(c.latestTranscriptTurn?.isStreaming, isFalse);
    await c.endSession();
  });

  test('resume only with the issuing account and endpoint after restart', () async {
    final storage = InMemoryVelaStorage();
    final settings = const AppSettings(apiKey: 'fixture-key', preferDemoMode: false);
    await storage.saveSettings(settings);
    await storage.saveSessionResumptionHandle('legacy-unbound-fixture');
    Future<VelaController> device(LocalLive live) async {
      final c = VelaController(storage: storage, liveService: live,
          memoryBackend: MemoryBackend(baseUrl: '', token: ''),
          audioEngine: VelaAudioEngine(player: SilentPlayer()));
      await c.initialize();
      return c;
    }
    final live = LocalLive();
    final first = await device(live);
    await first.startSession(voiceEnabled: false, playGreeting: false);
    expect(live.initialHandles, [null]);
    live.frames.add(const GeminiLiveSessionResumptionEvent(resumable: true, newHandle: 'fixture-handle'));
    await first.updateSettings(settings.copyWith(customHost: 'changed.invalid'));
    await first.endSession();
    first.dispose();
    final resumed = LocalLive();
    final second = await device(resumed);
    addTearDown(second.dispose);
    for (final config in [second.settings, settings.copyWith(apiKey: 'another-fixture-key'), settings]) {
      await second.updateSettings(config);
      await second.startSession(voiceEnabled: false, playGreeting: false);
      await second.endSession();
    }
    expect(resumed.initialHandles, [null, null, 'fixture-handle']);
  });
  testWidgets('slow hangup never offers a start or a composer until the receipt arrives', (t) async {
    late Completer<void> gate;
    final saves = <String>[];
    late VelaController c;
    late Future<SessionReflectionBundle?> done;
    await t.runAsync(() async {
      gate = Completer<void>();
      c = await open(saves: saves, saveGate: gate.future);
      await c.startSession(voiceEnabled: false, playGreeting: false);
      await c.sendUserMessage('Mae lives in Lima.');
      done = c.endSession();
      for (int i = 0; i < 100 && saves.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    addTearDown(c.dispose);
    expect(saves, hasLength(1));
    expect(c.isFinalizingSession, isTrue);
    await t.pumpWidget(MaterialApp(theme: VelaTheme.dark(), home: Scaffold(body: TalkScreen(controller: c))));
    await t.pump(const Duration(seconds: 8));
    expect(saves, hasLength(1));
    expect(find.byKey(const ValueKey('talk_primary_cta')), findsNothing);
    expect(find.text('正在整理回顾…'), findsOneWidget);
    c.setTextInputMode(true);
    await t.pump();
    expect(find.byType(EditableText), findsNothing);
    c.setTextInputMode(false);
    await t.runAsync(() async {
      gate.complete();
      expect((await done)!.episode.memoriesExtractedCount, 1);
    });
    await t.pump();
    expect(find.byKey(const ValueKey('talk_primary_cta')), findsOneWidget);
    expect(saves, hasLength(1));
    await t.pumpWidget(const SizedBox.shrink());
  });

  test('idle before the first learner turn cannot meet a goal', () async {
    final storage = InMemoryVelaStorage();
    final saves = <String>[];
    final c = await open(storage: storage, saves: saves);
    addTearDown(c.dispose);
    await c.clearSeedDataOnly();
    await c.updateSettings(c.settings.copyWith(floorMinutes: 2));
    await c.startSession(voiceEnabled: false, playGreeting: false);
    const wait = int.fromEnvironment('VELA_IDLE_MS', defaultValue: 1100);
    await Future<void>.delayed(const Duration(milliseconds: wait));
    expect(await c.endSession(), isNull);
    final day = (await storage.loadDailyProgress()).single;
    debugPrint('idle: seconds=${day.spokenSeconds}, turns=${day.turnsCount}, met=${day.floorMet}');
    expect(day.spokenSeconds, 0);
    expect(day.turnsCount, 0);
    expect(day.floorMet, isFalse);
    expect(saves, isEmpty);
    expect(c.episodes, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('only finalized learner input starts voice practice timing', () async {
    final live = LocalLive();
    final saves = <String>[];
    final c = await open(transport: live, saves: saves);
    addTearDown(c.dispose);
    await c.startSession(voiceEnabled: false, playGreeting: false);
    live.frames.add(const GeminiLiveOutputTranscriptEvent('Hi there.'));
    live.frames.add(const GeminiLiveTurnCompleteEvent());
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(c.sessionElapsed, Duration.zero);
    live.frames.add(const GeminiLiveInputTranscriptEvent('Hello', finished: true));
    live.frames.add(const GeminiLiveTurnCompleteEvent());
    final elapsed = Stopwatch()..start();
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    final episode = (await c.endSession())!.episode;
    expect(episode.durationSeconds, inInclusiveRange(1, elapsed.elapsed.inSeconds));
    expect(c.todayProgress.spokenSeconds, episode.durationSeconds);
    expect(c.todayProgress.turnsCount, 1);
    expect(jsonDecode(saves.single)['timing']['duration_seconds'], episode.durationSeconds);
  });

  test('short Live turns count elapsed time once in daily progress and history', () async {
    final saves = <String>[];
    final c = await open(saves: saves);
    addTearDown(c.dispose);
    final before = c.todayProgress;
    final elapsed = Stopwatch()..start();
    await c.startSession(voiceEnabled: false, playGreeting: false);
    for (final text in ['Hello.', 'It was good.', 'I agree.']) {
      await c.sendUserMessage(text);
    }
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    final episode = (await c.endSession())!.episode;
    elapsed.stop();
    final dailySeconds = c.todayProgress.spokenSeconds - before.spokenSeconds;
    debugPrint('elapsed=${elapsed.elapsed.inSeconds}s, episode=${episode.durationSeconds}s, daily=${dailySeconds}s');
    expect(c.todayProgress.turnsCount - before.turnsCount, 3);
    expect(episode.durationSeconds, inInclusiveRange(1, elapsed.elapsed.inSeconds));
    expect(dailySeconds, episode.durationSeconds);
    final timing = jsonDecode(saves.single)['timing'];
    expect(timing, isNotNull);
    expect(timing['duration_seconds'], dailySeconds);
    final finish = DateTime.parse(timing['finished_at'] as String);
    expect(finish.isUtc, isTrue);
    expect(finish.isBefore(episode.startedAt), isFalse);
  });
  test('compare stable Live vs switching to Demo before hang-up', () async {
    for (final change in [false, true]) {
      final saves = <String>[];
      final c = await open(saves: saves);
      await c.startSession(voiceEnabled: false, playGreeting: false);
      await c.sendUserMessage('Juno lives in Cork.');
      if (change) await c.updateSettings(c.settings.copyWith(preferDemoMode: true));
      final result = (await c.endSession())!;
      debugPrint(
        'changeMode=$change PUTs=${saves.length} receipt=${result.episode.memoriesExtractedCount} localItems=${result.extractedMemories.length} demoEpisode=${result.episode.id.startsWith("demo_")}',
      );
      c.dispose();
      expect(saves.length, 1, reason: 'A call started in Live must be submitted exactly once');
      expect(result.episode.id.startsWith('demo_'), isFalse);
    }
  });
  test('switching Demo to Live takes effect on the next call only', () async {
    final saves = <String>[];
    final c = await open(saves: saves);
    addTearDown(c.dispose);
    await c.updateSettings(c.settings.copyWith(preferDemoMode: true));
    await c.startSession(voiceEnabled: false, playGreeting: false);
    await c.updateSettings(c.settings.copyWith(preferDemoMode: false));
    expect(c.isDemoMode, isTrue);
    await c.sendUserMessage('Juno lives in Cork.');
    final demo = (await c.endSession())!;
    expect(demo.episode.id, startsWith('demo_'));
    expect(saves, isEmpty);
    expect(c.isDemoMode, isFalse);
    await c.startSession(voiceEnabled: false, playGreeting: false);
    await c.sendUserMessage('Juno lives in Cork.');
    final live = (await c.endSession())!;
    expect(live.episode.id, startsWith('ep_'));
    expect(saves, hasLength(1));
  });
  test('hang up during the system microphone permission prompt', () async {
    final recorder = DeferredRecorder();
    final c = await open(recorder: recorder, saves: []);
    final starting = c.startSession(playGreeting: false);
    await recorder.requested.future.timeout(const Duration(seconds: 3));
    await c.endSession();
    recorder.permission.complete(true);
    await starting;
    debugPrint(
      'afterHangup: callActive=${c.isSessionActive} nativeRecordingStarted=${recorder.active}',
    );
    final active = recorder.active;
    c.dispose();
    expect(active, isFalse, reason: 'A late permission result must not restart capture');
  });
  test('microphone stop drains native start before the next call records', () async {
    final recorder = DeferredRecorder()..nativeGate = Completer<void>();
    recorder.permission.complete(true);
    final engine = VelaAudioEngine(player: SilentPlayer(), recorder: recorder);
    addTearDown(engine.dispose);
    final oldStart = engine.startMicrophone();
    await recorder.nativeRequested.future;
    final stopped = engine.stopMicrophone();
    final nextStart = engine.startMicrophone();
    recorder.nativeGate!.complete();
    expect(await oldStart, isFalse);
    await stopped;
    expect(await nextStart, isTrue);
    expect(recorder.starts, 2);
    expect(recorder.active, isTrue);
    await engine.stopMicrophone();
    expect(recorder.active, isFalse);
  });
  testWidgets('render the close-out sheet for a confirmed server save', (t) async {
    final c = VelaController(
      storage: InMemoryVelaStorage(),
      audioEngine: VelaAudioEngine(player: SilentPlayer()),
    );
    final bundle = SessionReflectionBundle(
      episode: ConversationEpisode(
        id: 'ep_audit',
        title: 'Call',
        summary: '',
        moodTag: '',
        startedAt: DateTime.utc(2026),
        durationSeconds: 60,
        turnCount: 2,
        memoriesExtractedCount: 1,
        polishCardsCount: 0,
      ),
      extractedMemories: const [],
      generatedPolishCards: const [],
      vocabHits: const [],
      floorNewlyMet: false,
    );
    await t.pumpWidget(
      MaterialApp(
        theme: VelaTheme.dark(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () => showSessionReflectionSheet(ctx, controller: c, bundle: bundle),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('记忆'), findsOneWidget);
    debugPrint(
      'widget: confirmed=1 displayedPlus0=${find.text("+0").evaluate().length} displayedPlus1=${find.text("+1").evaluate().length}',
    );
    final displayedCorrectCount = find.text('+1').evaluate().length;
    await t.pumpWidget(const SizedBox.shrink());
    c.dispose();
    expect(displayedCorrectCount, 1);
  });
  for (final state in ['zero', 'pending', 'partial']) {
    testWidgets('history and reflection agree on $state receipt', (t) async {
      final storage = InMemoryVelaStorage();
      final episode = ConversationEpisode(
        id: 'ep_fixture', title: 'Receipt fixture', summary: '', moodTag: '',
        startedAt: DateTime.utc(2026), durationSeconds: 60, turnCount: 2,
        memoriesExtractedCount: state == 'partial' ? 2 : 0, polishCardsCount: 0,
        pendingMemoryDigest: state == 'pending' ? 'a' * 64 : '',
        limitedMemoryTurns: state == 'partial' ? 1 : 0,
      );
      await storage.upsertEpisode(episode);
      final c = await open(storage: storage, saves: []);
      addTearDown(c.dispose);
      await t.pumpWidget(MaterialApp(theme: VelaTheme.dark(), home: Scaffold(body: MemoryScreen(controller: c))));
      final count = state == 'zero' ? '+0' : state == 'partial' ? '+2' : '待确认';
      await t.tap(find.byKey(const ValueKey<String>('mem_subtab_logbook')));
      await t.pump();
      // The fixture can be older than the preloaded calls. Read the actual
      // history row after scrolling, rather than relying on offscreen children.
      await t.scrollUntilVisible(
        find.text('Receipt fixture'), 200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      expect(find.text('Receipt fixture').hitTestable(), findsOneWidget);
      expect(find.text('$count 记忆'), findsWidgets);
      final detail = state == 'partial' ? '部分提取，1 段发言未完整处理。' : '尚未收到保存回执，下次连接个人服务时核对。';
      if (state != 'zero') expect(find.text(detail), findsOneWidget);
      unawaited(showSessionReflectionSheet(t.element(find.byType(MemoryScreen)), controller: c,
          bundle: SessionReflectionBundle(episode: episode, extractedMemories: const [],
          generatedPolishCards: const [], vocabHits: const [], floorNewlyMet: false)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text(count), findsOneWidget);
      if (state != 'zero') expect(find.text(detail), findsNWidgets(2));
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
  test('release finalizing state if the final local episode write fails', () async {
    final storage = InterruptedEpisodeStorage();
    final saves = <String>[];
    final c = await open(storage: storage, saves: saves);
    addTearDown(c.dispose);
    await c.startSession(voiceEnabled: false, playGreeting: false);
    await c.sendUserMessage('Juno lives in Cork.');
    storage.failFinalWrite = true;
    final result = (await c.endSession())!;
    expect(result.episode.memoriesExtractedCount, 1);
    expect(result.localSaveIssue, isNotNull);
    final episode = (await storage.loadEpisodes()).singleWhere((e) => e.id.startsWith('ep_'));
    expect(saves, hasLength(1));
    debugPrint(
      'local write failure: confirmed remote writes=${saves.length} pendingDigest=${episode.pendingMemoryDigest.isNotEmpty} finalizing=${c.isFinalizingSession}',
    );
    expect(c.isFinalizingSession, isFalse);
    storage.failFinalWrite = false;
    final restarted = await open(storage: storage, saves: saves, committedReceipt: {
      'session': episode.id.substring(3), 'digest': episode.pendingMemoryDigest,
      'saved': 1, 'limited_turns': 0,
    });
    addTearDown(restarted.dispose);
    final recovered = restarted.episodes.singleWhere((e) => e.id == episode.id);
    expect(recovered.pendingMemoryDigest, isEmpty);
    expect(recovered.memoriesExtractedCount, 1);
    expect(saves, hasLength(1));
  });
}
