import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../data/vela_storage.dart';
import '../data/personal_service_credentials.dart';
import '../models/vela_models.dart';
import '../services/audio_engine.dart';
import '../services/demo_companion_engine.dart';
import '../services/gemini_live_service.dart';
import '../services/gemini_rest_service.dart';
import '../services/memory_backend.dart';
import '../services/prompt_builder.dart';
import '../services/speech_synthesizer.dart';
import '../services/working_context.dart';

/// Post-chat reflection bundle exposed after [VelaController.endSession].
@immutable
class SessionReflectionBundle {
  const SessionReflectionBundle({
    required this.episode,
    required this.extractedMemories,
    required this.generatedPolishCards,
    required this.vocabHits,
    required this.floorNewlyMet,
    this.borrowedPhrases = const <BorrowedPhrase>[],
    this.localSaveIssue,
  });

  final ConversationEpisode episode;
  final List<MemoryItem> extractedMemories;
  final List<NativePolishCard> generatedPolishCards;
  final List<String> vocabHits;
  final bool floorNewlyMet;
  final List<BorrowedPhrase> borrowedPhrases;
  final String? localSaveIssue;
}

/// Central reactive state & orchestration controller for Vela.
class VelaController extends ChangeNotifier {
  VelaController({
    VelaStorage? storage,
    GeminiLiveService? liveService,
    GeminiRestService? restService,
    MemoryBackend? memoryBackend,
    PersonalServiceCredentials? personalCredentials,
    VelaAudioEngine? audioEngine,
    DemoCompanionEngine? demoEngine,
    VelaSpeechSynthesizer? speechSynthesizer,
    DateTime Function()? clock,
  }) : _storage = storage ?? createPlatformVelaStorage(),
       _liveService = liveService ?? GeminiLiveService(),
       _restService = restService ?? GeminiRestService(),
       _personalCredentials = personalCredentials,
       _memoryBackend = memoryBackend ?? MemoryBackend(),
       _audioEngine = audioEngine ?? VelaAudioEngine(),
       _demoEngine = demoEngine ?? DemoCompanionEngine(),
       _speechSynthesizer =
           speechSynthesizer ?? createPlatformSpeechSynthesizer(),
       _clock = clock ?? DateTime.now;

  final VelaStorage _storage;
  final GeminiLiveService _liveService;
  final GeminiRestService _restService;
  MemoryBackend _memoryBackend;
  final PersonalServiceCredentials? _personalCredentials;
  bool _changingService = false;
  bool get supportsServiceSettings => _personalCredentials != null;
  String get personalServiceUrl => _memoryBackend.baseUrl;
  Future<SessionReflectionBundle?>? _closingSession;
  bool _useBackend = false;
  List<VocabItem> _sessionVocab = const [];
  final Set<String> _interruptedTurnIds = {};
  final _mentionedVocabIds = <String>{};
  // Live tool calls and input captions arrive on independent protocol events.
  int _voiceTurn = 0;
  int? _voiceInputIndex;
  int? _previousVoiceInputIndex;
  int? _voiceOutputIndex;
  Completer<void>? _captionChange;
  final VelaAudioEngine _audioEngine;
  final DemoCompanionEngine _demoEngine;
  final VelaSpeechSynthesizer _speechSynthesizer;
  final DateTime Function() _clock;
  final Uuid _uuid = const Uuid();

  final StreamController<MemoryPulseEvent> _pulseController =
      StreamController<MemoryPulseEvent>.broadcast();

  StreamSubscription<GeminiLiveEvent>? _liveSub;
  StreamSubscription<Uint8List>? _micSub;
  int _micRequest = 0;
  StreamSubscription<double>? _ampSub;
  StreamSubscription<DemoStreamChunk>? _demoStreamSub;
  Timer? _elapsedTimer;
  Timer? _speechWaveTimer;
  int _speechWaveStep = 0;
  int _activeSpeechToken = 0;

  bool _isInitialized = false;
  bool _isDisposed = false;
  bool _isSessionActive = false;
  bool _isMicMuted = false;
  String? _micIssue;
  bool _isSpeakerMuted = false;
  bool _isTextInputMode = false;
  bool _isFinalizingSession = false;

  List<MemoryItem> _memories = <MemoryItem>[];
  List<PersonalFact> _personalFacts = <PersonalFact>[];
  String? _factsNextCursor;
  bool _factsLoaded = false;
  bool _isLoadingFacts = false;
  bool _includeWithdrawnFacts = false;
  String? _factsError;
  List<VocabItem> _vocab = <VocabItem>[];
  List<VocabItem> _sharedVocab = [];
  int _vocabRequest = 0;
  bool _loadingVocab = false;
  bool _vocabUnavailable = false;
  bool get loadingVocab => _usesSharedVocab && _loadingVocab;
  bool get vocabUnavailable => _usesSharedVocab && _vocabUnavailable;
  List<BorrowedPhrase> _pendingBorrowed = const <BorrowedPhrase>[];
  bool _borrowedLoaded = false;
  bool _isLoadingBorrowed = false;
  bool get _usesSharedVocab => _memoryBackend.enabled && !isDemoMode;
  bool get usesPersonalService => _usesSharedVocab;
  List<NativePolishCard> _polishCards = <NativePolishCard>[];
  List<ConversationEpisode> _episodes = <ConversationEpisode>[];
  List<DailyProgress> _dailyProgress = <DailyProgress>[];
  AppSettings _settings = const AppSettings();
  AppSettings? _sessionSettings;
  AppSettings get _callSettings => _sessionSettings ?? _settings;

  OrbState _orbState = OrbState.idle;
  final _amplitude = ValueNotifier<double>(0.0);
  ValueListenable<double> get voiceLevel => _amplitude;
  set _audioAmplitude(double value) {
    if (!_isDisposed) _amplitude.value = value;
  }
  Duration _sessionElapsed = Duration.zero;
  final Stopwatch _callTimer = Stopwatch();
  DateTime? _sessionStartedAt;
  String? _sessionId;
  int _trackedProgressSecondsInSession = 0;

  int _reconnectCount = 0;
  ({String handle, String scope})? _resumption;
  Future<void> _resumptionWrite = Future.value();
  String? _connectionBanner;
  String? _lastError;
  String? _settingsError;
  bool _settingsLoadFailed = false;
  bool _settingsSaving = false;

  final List<TranscriptTurn> _currentTranscript = <TranscriptTurn>[];

  int _celebrationCounter = 0;
  bool _floorJustMetInSession = false;
  SessionReflectionBundle? _lastReflection;

  // --- Public Read-Only Getters ---

  bool get isInitialized => _isInitialized;
  bool get isSessionActive => _isSessionActive;
  bool get isMicMuted => _isMicMuted;
  String? get micIssue => _micIssue;
  bool get isMicReady =>
      _isSessionActive && !isDemoMode && !_isTextInputMode &&
      !_isMicMuted && _audioEngine.isRecording && _liveService.isSetupComplete;
  bool get isSpeakerMuted => _isSpeakerMuted;
  bool get isTextInputMode => _isTextInputMode;
  bool get isFinalizingSession => _isFinalizingSession;

  List<MemoryItem> get memories => List<MemoryItem>.unmodifiable(_memories);
  List<PersonalFact> get personalFacts =>
      List<PersonalFact>.unmodifiable(_personalFacts);
  bool get hasLoadedFacts => _factsLoaded;
  bool get isLoadingFacts => _isLoadingFacts;
  bool get hasMoreFacts => _factsNextCursor != null;
  bool get includeWithdrawnFacts => _includeWithdrawnFacts;
  String? get factsError => _factsError;
  List<VocabItem> get vocab => List<VocabItem>.unmodifiable(_usesSharedVocab ? _sharedVocab : _vocab);
  List<BorrowedPhrase> get pendingBorrowed =>
      List<BorrowedPhrase>.unmodifiable(_pendingBorrowed);
  bool get hasLoadedBorrowed => _borrowedLoaded;
  bool get isLoadingBorrowed => _isLoadingBorrowed;
  List<NativePolishCard> get polishCards =>
      List<NativePolishCard>.unmodifiable(_polishCards);
  List<ConversationEpisode> get episodes =>
      List<ConversationEpisode>.unmodifiable(_episodes);
  List<DailyProgress> get dailyProgress =>
      List<DailyProgress>.unmodifiable(_dailyProgress);
  AppSettings get settings => _settings;

  OrbState get orbState => _orbState;
  double get audioAmplitude => _amplitude.value;
  Duration get sessionElapsed => _sessionElapsed;
  int get reconnectCount => _reconnectCount;
  String? get sessionResumptionHandle {
    final saved = _resumption;
    return saved != null && saved.scope == _resumptionScope(_callSettings) ? saved.handle : null;
  }

  String _resumptionScope(AppSettings settings) => sha256.convert(utf8.encode(jsonEncode([
    settings.normalizedHost.toLowerCase(), settings.useTls, settings.liveModel.trim(), settings.apiKey.trim(),
  ]))).toString();

  Future<void> _storeResumption(String? encoded) {
    final write = _resumptionWrite.then((_) => _storage.saveSessionResumptionHandle(encoded));
    // The next operation still runs after a failed background write.
    _resumptionWrite = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return write;
  }
  String? get connectionBanner => _connectionBanner;
  String? get lastError => _lastError;
  String? get settingsError => _settingsError;
  int get transcriptLength => _currentTranscript.length;
  TranscriptTurn turnFromEnd(int offset) =>
      _currentTranscript[_currentTranscript.length - 1 - offset];
  TranscriptTurn? get latestTranscriptTurn => _currentTranscript.lastOrNull;
  TranscriptTurn? get previousTranscriptTurn => _currentTranscript.length < 2
      ? null
      : _currentTranscript[_currentTranscript.length - 2];
  List<TranscriptTurn> get currentTranscript =>
      List<TranscriptTurn>.unmodifiable(_currentTranscript);

  /// Monotonically increments whenever today's floor streak transitions
  /// `false -> true`, acting as a trigger for Lottie/AE celebration bursts.
  int get celebrationCounter => _celebrationCounter;
  bool get floorJustMetInSession => _floorJustMetInSession;
  SessionReflectionBundle? get lastReflection => _lastReflection;

  Stream<MemoryPulseEvent> get pulseEvents => _pulseController.stream;

  bool get isDemoMode => _callSettings.isDemoModeEffective;
  bool get supportsVoiceReplay => _speechSynthesizer.isSupported;
  bool get canReconnectLive =>
      _isSessionActive &&
      !isDemoMode &&
      _closingSession == null &&
      _liveService.state == GeminiLiveConnectionState.failed;
  String get storageBackendLabel => _storage.storageBackendLabel;

  List<MemoryItem> get pinnedMemories =>
      _memories.where((m) => m.pinned).toList(growable: false);

  List<VocabItem> get activeTodayVocab =>
      vocab.where((v) => v.activeToday).toList(growable: false);

  /// The shared plan is frozen at setup, even if the shelf changes later.
  VocabItem? get openingWord {
    if (!isMicReady) return null;
    return (_useBackend ? _sessionVocab : activeTodayVocab).firstOrNull;
  }

  DailyProgress get todayProgress {
    final key = DailyProgress.formatDateKey(_clock());
    for (final item in _dailyProgress) {
      if (item.dateKey == key) return item;
    }
    return DailyProgress.emptyForDate(_clock());
  }

  /// Normalized `0.0..1.0` progress toward today's low-friction Floor Goal.
  double get todayFloorProgress {
    final today = todayProgress;
    if (today.floorMet) return 1.0;
    final targetSeconds = math.max(60, _settings.floorMinutes * 60);
    final timeRatio = today.spokenSeconds / targetSeconds;
    final turnRatio = today.turnsCount / 3.0;
    return math.max(timeRatio, turnRatio).clamp(0.0, 1.0);
  }

  /// Consecutive calendar days meeting the low-friction floor threshold.
  /// If today is not yet completed, counts the live streak up through yesterday.
  int get currentStreakDays {
    final byDate = <String, DailyProgress>{
      for (final d in _dailyProgress) d.dateKey: d,
    };
    final now = _clock();
    final todayDate = DateTime(now.year, now.month, now.day);
    final todayKey = DailyProgress.formatDateKey(todayDate);

    var cursor = (byDate[todayKey]?.floorMet == true)
        ? todayDate
        : todayDate.subtract(const Duration(days: 1));

    var streak = 0;
    while (true) {
      final key = DailyProgress.formatDateKey(cursor);
      if (byDate[key]?.floorMet == true) {
        streak += 1;
        cursor = cursor.subtract(const Duration(days: 1));
      } else {
        break;
      }
    }
    return streak;
  }

  bool _isPersonalEpisode(ConversationEpisode ep) =>
      !ep.id.startsWith('seed_') && !ep.id.startsWith('demo_') &&
      !ep.summary.contains('Studio Demo mode');

  List<MemoryItem> get _personalMemories {
    final sources = _episodes.where(_isPersonalEpisode).map((ep) => ep.id).toSet();
    return _memories.where((m) => !m.id.startsWith('seed_') &&
        (m.sourceEpisodeId == null || sources.contains(m.sourceEpisodeId))).toList();
  }

  /// Builds the live System Instruction reflecting current memories, vocab,
  /// recent episodes, warmth, and correction preferences.
  String buildCurrentSystemInstruction({bool liveTools = true}) {
    final useBackend = _useBackend && !isDemoMode;
    return PromptBuilder.buildSystemInstruction(
      settings: _callSettings,
      memories: useBackend ? const [] : (isDemoMode ? _memories : _personalMemories),
      vocab: useBackend ? _sessionVocab : _vocab,
      recentEpisodes: useBackend ? const [] : (isDemoMode ? _episodes : _episodes.where(_isPersonalEpisode).toList()),
      remoteMemory: useBackend,
      liveTools: liveTools && !isDemoMode,
    );
  }

  // --- Lifecycle & Hydration ---

  Future<void> initialize() async {
    if (_isInitialized) return;
    await _storage.initialize();
    await _storage.seedIfEmpty(reference: _clock());

    _memories = await _storage.loadMemories();
    _vocab = await _storage.loadVocab();
    _polishCards = await _storage.loadPolishCards();
    _episodes = await _storage.loadEpisodes();
    _dailyProgress = await _storage.loadDailyProgress();
    try {
      _settings = await _storage.loadSettings();
    } catch (_) {
      _settingsLoadFailed = true;
      _settingsError = '设备设置暂时无法读取，请解锁设备并重新打开 Vela。';
    }
    if (_personalCredentials != null) {
      try {
        final saved = await _personalCredentials.read();
        if (saved != null) {
          final origin = saved.url.isEmpty && saved.token.isEmpty ? '' : MemoryBackend.serviceOrigin(saved.url);
          _memoryBackend.close();
          _memoryBackend = MemoryBackend(baseUrl: origin, token: saved.token);
        }
      } catch (_) {
        _memoryBackend.close();
        _memoryBackend = MemoryBackend(baseUrl: '', token: '');
        _lastError = '无法读取个人服务配置，请在设置中重新连接。';
      }
    }
    final stored = await _storage.loadSessionResumptionHandle();
    if (stored != null) {
      try {
        final value = jsonDecode(stored);
        if (value case {'handle': String handle, 'scope': String scope}) {
          _resumption = (handle: handle, scope: scope);
        }
      } on FormatException {
        // Older records do not identify the connection that issued them.
      }
    }

    await _ensureTodayProgressRecord();

    _ampSub = _audioEngine.amplitudeStream.listen((amp) {
      if (_isDisposed) return;
      _audioAmplitude = amp;
    });

    // Pre-warm browser voice catalog early so voices are ready before first tap.
    _speechSynthesizer.prime();

    // The personal host can be switched off. Local navigation is ready now.
    _isInitialized = true;
    _safeNotify();
    if (_usesSharedVocab && !_isDisposed) {
      await Future.wait([_refreshSharedVocab(), _reconcilePendingReceipts()]);
      _safeNotify();
    }
  }

  Future<void> _reconcilePendingReceipts() async {
    if (!_episodes.any((episode) => episode.pendingMemoryDigest.isNotEmpty)) return;
    var confirmed = false;
    try {
      await for (final result in _memoryBackend.pendingReceipts(_episodes)) {
        await _storage.confirmEpisodeMemory(result.episode, result.saved, result.limitedTurns);
        confirmed = true;
      }
    } catch (_) {
      // A stopped server can be checked again when the next call connects.
    }
    if (confirmed && !_isDisposed) _episodes = await _storage.loadEpisodes();
  }

  Future<void> _ensureTodayProgressRecord() async {
    final key = DailyProgress.formatDateKey(_clock());
    final exists = _dailyProgress.any((d) => d.dateKey == key);
    if (!exists) {
      final fresh = DailyProgress.emptyForDate(_clock());
      _dailyProgress = <DailyProgress>[..._dailyProgress, fresh]
        ..sort((a, b) => a.dateKey.compareTo(b.dateKey));
      await _storage.upsertDailyProgress(fresh);
    }
  }

  // --- Session Orchestration ---

  Future<void> startSession({
    bool voiceEnabled = true,
    bool playGreeting = true,
  }) async {
    // Synchronously seize browser user-gesture activation before any await.
    _speechSynthesizer.prime();
    unawaited(_audioEngine.unlockPlayback());

    if (_isSessionActive || _closingSession != null || _changingService) return;
    _sessionSettings = _settings;
    final session = _sessionId = _uuid.v4();
    bool current() => !_isDisposed && _isSessionActive && _sessionId == session && _closingSession == null;
    _useBackend = _memoryBackend.enabled && !isDemoMode;
    _sessionVocab = activeTodayVocab.where((v) => !v.id.startsWith('seed_')).take(3).toList();

    _currentTranscript.clear();
    _interruptedTurnIds.clear();
    _mentionedVocabIds.clear();
    _advanceVoiceTurn();
    _lastError = null;
    _lastReflection = null;
    _floorJustMetInSession = false;
    _sessionElapsed = Duration.zero;
    _callTimer..stop()..reset();
    _sessionStartedAt = null;
    _trackedProgressSecondsInSession = 0;
    _isSessionActive = true;
    _isMicMuted = false;
    _micIssue = null;
    _audioEngine.setMuted(false);
    _orbState = OrbState.connecting;
    _audioAmplitude = 0.0;
    _safeNotify();

    if (isDemoMode) {
      _connectionBanner = '文字演示';
      if (!playGreeting) {
        _orbState = OrbState.listening;
        _safeNotify();
        return;
      }
      final greeting = _demoEngine.buildOpeningGreeting();
      await _streamDemoAssistantMessage(greeting);
      return;
    }

    // Live Gemini WebSocket Mode
    if (_useBackend) {
      try {
        final plan = await _memoryBackend.vocabularyPlan();
        await _reconcilePendingReceipts();
        if (!current()) return;
        _sessionVocab = plan;
      } catch (_) {
        // A stopped personal service can still leave the current call usable.
        if (!current()) return;
      }
    }
    _connectionBanner = 'Connecting to ${_callSettings.normalizedHost}...';
    _safeNotify();

    await _liveSub?.cancel();
    if (!current()) return;
    _liveSub = _liveService.events.listen(_handleLiveEvent);

    await _liveService.connect(
      settings: _callSettings,
      systemInstruction: buildCurrentSystemInstruction(),
      recall: _useBackend ? _recallWithCurrentCall : null,
      workingContext: _workingLookup,
      clarifyName: _useBackend ? _clarifyVoiceTurn : null,
      wordingHint: _useBackend ? _wordingForVoiceTurn : null,
      initialResumptionHandle: !_useBackend && _callSettings.enableSessionResumption
          ? sessionResumptionHandle
          : null,
    );

    if (current() && voiceEnabled && !_isTextInputMode) {
      await _attachMicrophoneToLive();
    }
  }

  /// Manually retries the Gemini Live connection without losing the active call.
  Future<void> reconnectLiveSession() async {
    if (!canReconnectLive || _isDisposed) return;
    final session = _sessionId;
    bool current() =>
        !_isDisposed &&
        _isSessionActive &&
        _closingSession == null &&
        session == _sessionId;
    _lastError = null;
    _orbState = OrbState.reconnecting;
    _connectionBanner = '正在重新连接 ${_callSettings.normalizedHost}...';
    _safeNotify();
    await _liveService.reconnect(dropResumptionHandle: true);
    if (current() && !_isTextInputMode && _micSub == null) {
      await _attachMicrophoneToLive();
    }
  }

  List<TranscriptTurn> get _memoryTurns {
    if (_interruptedTurnIds.isEmpty) return _currentTranscript;
    // Preserve the break in the dialogue so a later short answer cannot attach
    // to an earlier question. Keep partial captions available for display only.
    return [
      for (final turn in _currentTranscript)
        if (_interruptedTurnIds.contains(turn.id))
          turn.copyWith(text: '…', highlightedVocab: const [], isStreaming: false)
        else
          turn,
    ];
  }

  Future<Map<String, dynamic>> _recallWithCurrentCall(String cue) =>
      _memoryBackend.recall(cue, history: _memoryTurns);

  void _signalCaptionChange() {
    _captionChange?.complete();
    _captionChange = null;
  }

  void _advanceVoiceTurn({int? completedInputIndex}) {
    _voiceTurn++;
    _previousVoiceInputIndex = completedInputIndex;
    _voiceInputIndex = null;
    _voiceOutputIndex = null;
    _signalCaptionChange();
  }

  Future<String?> _clarifyVoiceTurn() async {
    const captionWait = Duration(milliseconds: 1800);
    final turn = _voiceTurn;
    final elapsed = Stopwatch()..start();
    while (_isSessionActive && !_isDisposed && _closingSession == null && _voiceTurn == turn) {
      final change = _captionChange ??= Completer<void>();
      final index = _voiceInputIndex;
      if (index != null) {
        final observed = _memoryTurns;
        final input = observed[index];
        // The read-only tool can propose a question while the caption streams.
        // The post-call writer independently checks completed input.
        final snapshot = [...observed.take(index), input.copyWith(isStreaming: false)];
        final message = await _memoryBackend.clarification(snapshot, inputComplete: !input.isStreaming);
        if (_voiceTurn != turn) return null;
        if (!change.isCompleted && (message != null || !input.isStreaming)) return message;
      }
      final remaining = captionWait - elapsed.elapsed;
      if (remaining <= Duration.zero) return null;
      try {
        await change.future.timeout(remaining);
      } on TimeoutException {
        return null;
      }
    }
    return null;
  }

  Future<Map<String, dynamic>> _wordingForVoiceTurn() async {
    const unavailable = {'status': 'unavailable'};
    const captionWait = Duration(milliseconds: 1600);
    const streamSettle = Duration(milliseconds: 220);
    final turn = _voiceTurn;
    final elapsed = Stopwatch()..start();
    bool isCurrent() => _isSessionActive && !_isDisposed && _closingSession == null && _voiceTurn == turn;
    Future<Map<String, dynamic>> lookup(int index, TranscriptTurn input) async {
      final previous = _previousVoiceInputIndex;
      String? context;
      if (previous != null && previous < index && PromptBuilder.isWordingRequest(input.text)) {
        final last = _currentTranscript[previous];
        if (last.isUser && !last.isStreaming && !_interruptedTurnIds.contains(last.id) &&
            !PromptBuilder.isWordingRequest(last.text)) {
          context = last.text;
        }
      }
      final result = await _memoryBackend.wordingHint(input.text, context: context);
      return isCurrent() && _voiceInputIndex == index ? result : unavailable;
    }

    while (isCurrent()) {
      final index = _voiceInputIndex;
      var settledWording = false;
      if (index != null) {
        final input = _currentTranscript[index];
        if (input.isUser && !_interruptedTurnIds.contains(input.id)) {
          if (!input.isStreaming) {
            return lookup(index, input);
          }
          settledWording = PromptBuilder.isWordingRequest(input.text);
        }
      }
      final remaining = captionWait - elapsed.elapsed;
      if (remaining <= Duration.zero) break;
      final wait = settledWording && remaining > streamSettle ? streamSettle : remaining;
      final change = _captionChange ??= Completer<void>();
      try {
        await change.future.timeout(wait);
      } on TimeoutException {
        if (settledWording && isCurrent() && _voiceInputIndex == index && index != null) {
          final input = _currentTranscript[index];
          if (input.isUser && !_interruptedTurnIds.contains(input.id) &&
              PromptBuilder.isWordingRequest(input.text)) {
            return lookup(index, input);
          }
        }
        break;
      }
    }
    return unavailable;
  }

  Future<Map<String, dynamic>> _workingLookup(String cue) async {
    if (_useBackend && MemoryBackend.isResidenceLookup(cue)) {
      final resolved = await _recallWithCurrentCall(cue);
      if (resolved['scope'] == 'residence_lookup') return resolved;
    }
    return WorkingContext.select(_memoryTurns, cue);
  }

  Future<void> _attachMicrophoneToLive() async {
    final request = ++_micRequest;
    bool current() => request == _micRequest && !_isDisposed && _isSessionActive &&
        _closingSession == null && !_isTextInputMode;
    void unavailable() {
      if (!current()) return;
      _micIssue = _audioEngine.permissionDenied
          ? '未获麦克风权限。请在系统设置中允许 Vela 录音。'
          : '麦克风不可用，请检查设备后重试。';
      unawaited(setTextInputMode(true));
    }
    _micIssue = null;
    final previous = _micSub;
    _micSub = null;
    await previous?.cancel();
    if (!current()) return;
    _micSub = _audioEngine.micPcmStream.listen((pcm16k) {
      if (current() && !_isMicMuted && !isDemoMode) {
        _liveService.sendAudioChunk(pcm16k);
      }
    }, onError: (_) => unavailable());
    final started = await _audioEngine.startMicrophone();
    if (!current()) return;
    if (!started) {
      unavailable();
      return;
    }
    _safeNotify();
  }

  void _handleLiveEvent(GeminiLiveEvent event) {
    if (_isDisposed) return;

    switch (event) {
      case GeminiLiveToolEvent():
        break;
      case GeminiLiveConnectionEvent():
        _reconnectCount = event.reconnectCount;
        _connectionBanner = event.detail;
        switch (event.state) {
          case GeminiLiveConnectionState.connecting:
            _orbState = OrbState.connecting;
          case GeminiLiveConnectionState.connected:
            _lastError = null;
            _orbState = OrbState.listening;
            if (event.reconnectCount > 0) {
              _emitPulse(
                kind: MemoryPulseKind.sessionResumed,
                title: '通话已重新连接',
                subtitle: '第 ${event.reconnectCount} 次重连',
              );
            }
          case GeminiLiveConnectionState.reconnecting:
            _orbState = OrbState.reconnecting;
          case GeminiLiveConnectionState.failed:
            _advanceVoiceTurn();
            _finalizeStreamingTurns(interrupted: true);
            _lastError = event.detail ?? 'Gemini Live 连接断开';
            _orbState = OrbState.idle;
          case GeminiLiveConnectionState.disconnected:
            if (!_isSessionActive) {
              _orbState = OrbState.idle;
            }
        }
        _safeNotify();

      case GeminiLiveSetupCompleteEvent():
        _lastError = null;
        if (_reconnectCount > 0) {
          _advanceVoiceTurn();
          _finalizeStreamingTurns(interrupted: true);
        }
        _orbState = OrbState.listening;
        _connectionBanner = 'Live · ${_callSettings.voiceName} · 连续会话已就绪';
        _safeNotify();

      case GeminiLiveSessionResumptionEvent():
        if (event.resumable && event.newHandle != null && event.newHandle!.isNotEmpty) {
          final scope = _resumptionScope(_callSettings);
          _resumption = (handle: event.newHandle!, scope: scope);
          if (!_useBackend) {
            unawaited(_storeResumption(jsonEncode({'handle': event.newHandle!, 'scope': scope})));
          }
        }

      case GeminiLiveGoAwayEvent():
        _orbState = OrbState.reconnecting;
        _connectionBanner = '服务端即将轮换连接，正在等待可恢复位置…';
        _safeNotify();

      case GeminiLiveAudioChunkEvent():
        final startedSpeaking = _orbState != OrbState.speaking;
        _orbState = OrbState.speaking;
        if (!_isSpeakerMuted) {
          unawaited(_audioEngine.playOutputPcm24k(event.pcmBytes));
        }
        // The audio engine streams amplitude separately from page state.
        if (startedSpeaking) _safeNotify();

      case GeminiLiveInputTranscriptEvent():
        _appendStreamingTurn(isUser: true, delta: event.text);
        if (event.finished && _finalizeStreamingTurns(userOnly: true)) {
          unawaited(_recordProgressIncrement(addedTurns: 1));
          _safeNotify();
        }
        _signalCaptionChange();

      case GeminiLiveOutputTranscriptEvent():
        _orbState = OrbState.speaking;
        _appendStreamingTurn(isUser: false, delta: event.text);

      case GeminiLiveTextPartEvent():
        if (_voiceOutputIndex == null) {
          _appendStreamingTurn(isUser: false, delta: event.text);
        }

      case GeminiLiveInterruptedEvent():
        _advanceVoiceTurn();
        unawaited(_audioEngine.interruptPlayback());
        _finalizeStreamingTurns(interrupted: true);
        _orbState = OrbState.listening;
        _audioAmplitude = 0.0;
        _safeNotify();

      case GeminiLiveTurnCompleteEvent():
        _advanceVoiceTurn(completedInputIndex: _voiceInputIndex);
        unawaited(_audioEngine.flushOutput());
        final hadUserTurn = _finalizeStreamingTurns();
        if (hadUserTurn) {
          unawaited(_recordProgressIncrement(addedTurns: 1));
        }
        _orbState = _isSessionActive ? OrbState.listening : OrbState.idle;
        _safeNotify();

      case GeminiLiveErrorEvent():
        _lastError = event.message;
        _safeNotify();
    }
  }

  void _appendStreamingTurn({required bool isUser, required String delta}) {
    if (delta.isEmpty) return;
    // Google can interleave input and output captions within one Live turn.
    final index = isUser ? _voiceInputIndex : _voiceOutputIndex;
    if (index != null && _currentTranscript[index].isStreaming) {
      final turn = _currentTranscript[index];
      _currentTranscript[index] = turn.copyWith(
        text: _mergeStreamingDelta(turn.text, delta),
      );
    } else {
      if (isUser) {
        _voiceInputIndex = _currentTranscript.length;
      } else {
        _voiceOutputIndex = _currentTranscript.length;
      }
      _currentTranscript.add(
        TranscriptTurn(
          id: 'turn_${_uuid.v4()}',
          isUser: isUser,
          text: delta,
          timestamp: _clock(),
          isStreaming: true,
        ),
      );
    }
    _safeNotify();
  }

  bool _finalizeStreamingTurns({bool interrupted = false, bool userOnly = false}) {
    var finalizedUserTurn = false;
    for (var i = 0; i < _currentTranscript.length; i++) {
      final turn = _currentTranscript[i];
      if (!turn.isStreaming || (userOnly && !turn.isUser)) continue;
      if (interrupted && !isDemoMode) {
        _interruptedTurnIds.add(turn.id);
        _currentTranscript[i] = turn.copyWith(isStreaming: false);
        continue;
      }
      if (turn.isUser) {
        if (turn.text.trim().isEmpty) {
          _currentTranscript[i] = turn.copyWith(isStreaming: false);
          continue;
        }
        _beginPractice();
        finalizedUserTurn = true;
        final hits = _useBackend ? <VocabItem>[] : _demoEngine.detectUsedVocabulary(turn.text, _vocab);
        final hitWords = hits.map((e) => e.word).toList(growable: false);
        _currentTranscript[i] = turn.copyWith(
          isStreaming: false,
          highlightedVocab: hitWords,
        );
        if (hits.isNotEmpty) {
          unawaited(_creditVocabHits(hits));
        }
      } else {
        _currentTranscript[i] = turn.copyWith(isStreaming: false);
      }
    }
    return finalizedUserTurn;
  }

  String _mergeStreamingDelta(String current, String delta) {
    if (current.isEmpty) return delta;
    if (delta.startsWith(current)) return delta;
    return '$current$delta';
  }

  /// Sends a user spoken/typed message in Demo, Live WebSocket, or REST mode.
  Future<void> sendUserMessage(String rawText) async {
    if (_isDisposed || _closingSession != null) return;
    // Synchronously seize browser user-gesture activation before any await.
    _speechSynthesizer.prime();
    unawaited(_audioEngine.unlockPlayback());

    final text = rawText.trim();
    if (text.isEmpty) return;

    final starting = _isSessionActive ? null : startSession(voiceEnabled: false, playGreeting: false);
    final session = _sessionId;
    bool inSameCall() => !_isDisposed && _isSessionActive && _closingSession == null && session == _sessionId;
    if (starting != null) await starting;
    if (!inSameCall()) return;

    // Cancel any ongoing AI demo speech / synthesized voice on user turn.
    final prevDemoSub = _demoStreamSub;
    _demoStreamSub = null;
    await prevDemoSub?.cancel();
    await _stopSynthesizedSpeech();
    await _audioEngine.interruptPlayback();
    if (!inSameCall()) return;

    final vocabHits = _useBackend ? <VocabItem>[] : _demoEngine.detectUsedVocabulary(text, _vocab);
    final hitWords = vocabHits.map((e) => e.word).toList(growable: false);

    final userTurn = TranscriptTurn(
      id: 'turn_${_uuid.v4()}',
      isUser: true,
      text: text,
      timestamp: _clock(),
      highlightedVocab: hitWords,
      isStreaming: false,
    );
    final userIndex = _currentTranscript.length;
    _beginPractice();
    _currentTranscript.add(userTurn);
    bool awaitingReply() => inSameCall() && _currentTranscript.lastOrNull?.id == userTurn.id;
    _orbState = OrbState.thinking;
    _safeNotify();

    if (vocabHits.isNotEmpty) {
      await _creditVocabHits(vocabHits);
    }
    await _recordProgressIncrement(addedTurns: 1);
    if (!awaitingReply()) return;

    if (isDemoMode) {
      final userTurnCount = _currentTranscript.where((t) => t.isUser).length;
      final reply = _demoEngine.craftReply(
        userText: text,
        matchedVocab: hitWords,
        turnIndex: userTurnCount - 1,
      );
      await _streamDemoAssistantMessage(reply);
      return;
    }

    if (_useBackend) {
      String? clarification;
      try {
        clarification = await _memoryBackend.clarification(_memoryTurns);
      } catch (_) {
        // The regular conversation can continue during a memory-service outage.
      }
      if (!awaitingReply()) return;
      if (clarification != null) {
        _currentTranscript.add(TranscriptTurn(id: 'turn_${_uuid.v4()}', isUser:false, text:clarification, timestamp:_clock()));
        if (!_beginSynthesizedSpeech(clarification, startWaveImmediately:true)) _orbState = OrbState.listening;
        _safeNotify();
        return;
      }
    }
    if (_liveService.isSetupComplete) {
      if (userIndex >= _currentTranscript.length || _currentTranscript[userIndex].id != userTurn.id) return;
      _voiceInputIndex = userIndex;
      _signalCaptionChange();
      _liveService.sendTextTurn(text);
      return;
    }

    // Fallback to Gemini REST text chat when Live socket is unavailable.
    try {
      final memoryTurns = _memoryTurns;
      final historyWithoutLast = memoryTurns.length > 1
          ? memoryTurns.sublist(0, memoryTurns.length - 1)
          : const <TranscriptTurn>[];
      Map<String, dynamic>? memory;
      if (_useBackend) {
        try {
          memory = await _recallWithCurrentCall(text);
        } catch (_) {
          memory = {'status': 'unavailable'};
        }
        if (!awaitingReply()) return;
      }
      final reply = await _restService.sendTextChat(
        settings: _callSettings,
        systemInstruction: buildCurrentSystemInstruction(liveTools: false),
        personalMemory: memory,
        history: historyWithoutLast,
        userMessage: text,
      );
      if (!awaitingReply()) return;
      final cleanReply = reply.isEmpty
          ? "I'm right here with you—tell me a bit more about that."
          : reply;
      _currentTranscript.add(
        TranscriptTurn(
          id: 'turn_${_uuid.v4()}',
          isUser: false,
          text: cleanReply,
          timestamp: _clock(),
          isStreaming: false,
        ),
      );
      final startedVoice = _beginSynthesizedSpeech(
        cleanReply,
        startWaveImmediately: true,
      );
      if (!startedVoice) {
        _orbState = _isSessionActive ? OrbState.listening : OrbState.idle;
      }
      _safeNotify();
    } catch (e) {
      if (!awaitingReply()) return;
      _lastError = '发送消息失败：$e';
      _orbState = _isSessionActive ? OrbState.listening : OrbState.idle;
      _safeNotify();
    }
  }

  Future<void> _streamDemoAssistantMessage(String fullReply) async {
    final prevDemoSub = _demoStreamSub;
    _demoStreamSub = null;
    await prevDemoSub?.cancel();
    await _stopSynthesizedSpeech();

    final turnId = 'turn_${_uuid.v4()}';
    _currentTranscript.add(
      TranscriptTurn(
        id: turnId,
        isUser: false,
        text: '',
        timestamp: _clock(),
        isStreaming: true,
      ),
    );
    _orbState = OrbState.speaking;
    _safeNotify();

    // Launch real spoken English synthesis in lockstep with live captions.
    final speechStarted = _beginSynthesizedSpeech(fullReply);

    final completer = Completer<void>();
    _demoStreamSub = _demoEngine.streamReply(fullReply).listen(
      (chunk) {
        if (_isDisposed) return;
        final idx = _currentTranscript.indexWhere((t) => t.id == turnId);
        if (idx >= 0) {
          _currentTranscript[idx] = _currentTranscript[idx].copyWith(
            text: chunk.accumulatedText,
            isStreaming: !chunk.isFinal,
          );
        }
        if (chunk.isFinal) {
          // If synthesized English audio is still speaking after captions finish,
          // keep the Orb in speaking state with a gentle acoustic wave until onComplete.
          if (speechStarted &&
              _speechSynthesizer.isSpeaking &&
              !_isSpeakerMuted) {
            _orbState = OrbState.speaking;
            _startSpeechWavePulse();
          } else {
            _audioAmplitude = 0.0;
            _orbState = _isSessionActive ? OrbState.listening : OrbState.idle;
          }
        } else {
          _audioAmplitude = chunk.amplitude;
        }
        _safeNotify();
      },
      onDone: () {
        _demoStreamSub = null;
        if (!completer.isCompleted) completer.complete();
      },
      onError: (_) {
        _demoStreamSub = null;
        if (!completer.isCompleted) completer.complete();
      },
      cancelOnError: true,
    );

    await completer.future;
  }

  bool _beginSynthesizedSpeech(
    String text, {
    bool startWaveImmediately = false,
  }) {
    final cleaned = text.trim();
    if (_isSpeakerMuted || !_speechSynthesizer.isSupported || cleaned.isEmpty) {
      return false;
    }

    final token = ++_activeSpeechToken;
    if (startWaveImmediately) {
      _orbState = OrbState.speaking;
      _startSpeechWavePulse();
      _safeNotify();
    }

    unawaited(
      _speechSynthesizer.speak(
        cleaned,
        voicePersona: _callSettings.voiceName,
        onStart: () {
          if (_isDisposed || token != _activeSpeechToken) return;
          if (_orbState != OrbState.speaking) {
            _orbState = OrbState.speaking;
            _safeNotify();
          }
        },
        onComplete: () {
          if (_isDisposed || token != _activeSpeechToken) return;
          _stopSpeechWavePulse();
          if (_demoStreamSub == null && _orbState == OrbState.speaking) {
            _audioAmplitude = 0.0;
            _orbState = _isSessionActive ? OrbState.listening : OrbState.idle;
            _safeNotify();
          }
        },
      ),
    );
    return true;
  }

  void _startSpeechWavePulse() {
    _speechWaveTimer?.cancel();
    _speechWaveStep = 0;
    _speechWaveTimer = Timer.periodic(const Duration(milliseconds: 90), (_) {
      if (_isDisposed || !_speechSynthesizer.isSpeaking || _isSpeakerMuted) {
        _stopSpeechWavePulse();
        return;
      }
      _speechWaveStep += 1;
      final phase = _speechWaveStep * 0.48;
      _audioAmplitude =
          (0.38 + 0.18 * math.sin(phase) + 0.08 * math.cos(phase * 1.9))
              .clamp(0.16, 0.72);
    });
  }

  void _stopSpeechWavePulse() {
    _speechWaveTimer?.cancel();
    _speechWaveTimer = null;
  }

  Future<void> _stopSynthesizedSpeech() async {
    _activeSpeechToken += 1;
    _stopSpeechWavePulse();
    await _speechSynthesizer.stop();
  }

  /// Toggles loudspeaker output mute. Immediately silences active speech.
  Future<void> toggleSpeakerMute() async {
    _isSpeakerMuted = !_isSpeakerMuted;
    if (_isSpeakerMuted) {
      await _stopSynthesizedSpeech();
      await _audioEngine.interruptPlayback();
      if (_demoStreamSub == null && _orbState == OrbState.speaking) {
        _audioAmplitude = 0.0;
        _orbState = _isSessionActive ? OrbState.listening : OrbState.idle;
      }
    } else {
      _speechSynthesizer.prime();
      unawaited(_audioEngine.unlockPlayback());
    }
    _safeNotify();
  }

  /// Replays a single spoken English sentence aloud on demand.
  Future<void> replayMessageVoice(String text) async {
    _speechSynthesizer.prime();
    unawaited(_audioEngine.unlockPlayback());
    final cleaned = text.trim();
    if (cleaned.isEmpty) return;
    if (_isSpeakerMuted) {
      _isSpeakerMuted = false;
    }
    await _stopSynthesizedSpeech();
    _beginSynthesizedSpeech(cleaned, startWaveImmediately: true);
    _safeNotify();
  }

  Future<void> interruptSpeaking() async {
    _advanceVoiceTurn();
    final prevDemoSub = _demoStreamSub;
    _demoStreamSub = null;
    await prevDemoSub?.cancel();
    await _stopSynthesizedSpeech();
    await _audioEngine.interruptPlayback();
    _finalizeStreamingTurns(interrupted: true);
    _audioAmplitude = 0.0;
    if (_isSessionActive) {
      _orbState = OrbState.listening;
    }
    _safeNotify();
  }

  void toggleMute() {
    _isMicMuted = !_isMicMuted;
    _audioEngine.setMuted(_isMicMuted);
    _safeNotify();
  }

  Future<void> setTextInputMode(bool enabled) async {
    _isTextInputMode = enabled;
    if (enabled) {
      _micRequest++;
      final stopped = _audioEngine.stopMicrophone();
      final previous = _micSub;
      _micSub = null;
      _safeNotify();
      await previous?.cancel();
      await stopped;
    } else if (_isSessionActive && !isDemoMode) {
      _isMicMuted = false;
      _audioEngine.setMuted(false);
      await _attachMicrophoneToLive();
    }
    _safeNotify();
  }

  /// Ends the active session, persists an episodic summary, crystallizes new
  /// long-term memories, and generates Native Polish upgrade cards.
  Future<SessionReflectionBundle?> endSession() =>
      _closingSession ??= _finishSession().whenComplete(() {
        _isFinalizingSession = false;
        _sessionSettings = null;
        _closingSession = null;
        _safeNotify();
      });

  Future<SessionReflectionBundle?> _finishSession() async {
    if (!_isSessionActive) return null;
    String? localSaveIssue;
    _callTimer.stop();
    final finishedAt = _clock();
    _sessionElapsed = _callTimer.elapsed;
    _micRequest++;
    final microphoneStopped = _audioEngine.stopMicrophone();
    _advanceVoiceTurn();

    _elapsedTimer?.cancel();
    _elapsedTimer = null;
    final prevDemoSub = _demoStreamSub;
    _demoStreamSub = null;
    await prevDemoSub?.cancel();
    await _stopSynthesizedSpeech();
    await _micSub?.cancel();
    _micSub = null;
    await _liveSub?.cancel();
    _liveSub = null;

    await microphoneStopped;
    await _audioEngine.interruptPlayback();
    await _liveService.disconnect();
    if (_useBackend) _resumption = null;

    _finalizeStreamingTurns(interrupted: true);

    final remainingSeconds = math.max(
      0,
      _sessionElapsed.inSeconds - _trackedProgressSecondsInSession,
    );
    if (remainingSeconds > 0) {
      try {
        await _recordProgressIncrement(addedSeconds: remainingSeconds);
      } catch (_) {
        localSaveIssue = '本机练习时长保存失败。';
      }
    }

    final startedAt = _sessionStartedAt ?? _clock();
    final durationSeconds = _sessionElapsed.inSeconds;
    final transcriptSnapshot = List<TranscriptTurn>.from(_memoryTurns);
    final userTurns = transcriptSnapshot.where((t) => t.isUser).toList();
    final floorWasNewlyMet = _floorJustMetInSession;

    _isSessionActive = false;
    _orbState = OrbState.idle;
    _audioAmplitude = 0.0;
    _connectionBanner = null;
    _micIssue = null;
    _isTextInputMode = false;
    _isFinalizingSession = userTurns.isNotEmpty;
    _safeNotify();

    if (_sessionStartedAt == null || userTurns.isEmpty) {
      return null;
    }

    final sessionId = _sessionId!;
    final episodeId = isDemoMode ? 'demo_ep_$sessionId' : 'ep_$sessionId';
    var episode = _demoEngine.buildDemoEpisode(
      live: !isDemoMode,
      episodeId: episodeId,
      transcript: transcriptSnapshot,
      startedAt: startedAt,
      durationSeconds: durationSeconds,
      memoriesCount: 0,
      polishCount: 0,
    );
    var savedOnBackend = 0;
    ConversationEpisode? pendingEpisode;
    List<MemoryItem> newMemories = const <MemoryItem>[];
    List<NativePolishCard> newPolishCards = const <NativePolishCard>[];
    List<BorrowedPhrase> sessionBorrowed = const <BorrowedPhrase>[];

    if (isDemoMode) {
      newMemories = _demoEngine.extractDemoMemories(
        transcript: transcriptSnapshot,
        existingMemories: _memories,
        sourceEpisodeId: episodeId,
      );
      newPolishCards = _demoEngine.generateDemoPolishCards(
        transcript: transcriptSnapshot,
      );
    } else {
      if (_useBackend) {
        try {
          final receipt = await _memoryBackend.finishWithReceipt(
            sessionId, transcriptSnapshot, _sessionVocab.map((v) => v.word),
            timing: (finishedAt: finishedAt, durationSeconds: durationSeconds),
            beforeSend: (digest) async {
              episode = episode.copyWith(pendingMemoryDigest: digest);
              pendingEpisode = episode;
              try {
                await _storage.upsertEpisode(episode);
              } catch (_) {
                // Still allow the live save if local storage is unavailable.
              }
            },
          );
          savedOnBackend = receipt.saved;
          episode = episode.copyWith(pendingMemoryDigest: '', limitedMemoryTurns: receipt.limitedTurns);
          if (receipt.limitedTurns > 0) {
            _lastError = '已保存 $savedOnBackend 条记忆，有 ${receipt.limitedTurns} 段发言未完整提取。';
          }
          if (savedOnBackend > 0) {
            _emitPulse(kind: MemoryPulseKind.memorySaved, title: '已保存 $savedOnBackend 条记忆', subtitle: '个人记忆库');
            if (_factsLoaded) {
              unawaited(refreshPersonalFacts(silent: true));
            }
          }
          if (_sharedVocab.isNotEmpty || _sessionVocab.isNotEmpty) {
            await _refreshSharedVocab();
          }
          if (transcriptSnapshot.any((turn) => !turn.isUser)) {
            try {
              sessionBorrowed = await _memoryBackend.listPendingBorrowed(
                sessionId: sessionId,
              );
              if (_borrowedLoaded) {
                unawaited(refreshPendingBorrowed(silent: true));
              }
            } catch (_) {
              // Borrowed-phrase lookup is best-effort after the session receipt commits.
            }
          }
        } catch (_) {
          _lastError = '本次后端记忆未确认保存，请检查个人记忆服务。';
        }
      } else {
        try {
          newMemories = await _restService.extractMemories(
            settings: _callSettings,
            transcript: transcriptSnapshot,
            existingMemories: _personalMemories,
            sourceEpisodeId: episodeId,
          );
        } catch (_) {
          _lastError = '本次记忆提取失败。';
        }
      }
      try {
        newPolishCards = await _restService.generateNativePolish(
          settings: _callSettings,
          transcript: transcriptSnapshot,
        );
      } catch (_) {
        _lastError ??= '本次表达润色暂不可用。';
      }
    }

    var storedMemories = 0;
    var storedCards = 0;
    try {
      for (final mem in newMemories) {
        await _storage.upsertMemory(mem);
        storedMemories++;
      }
      for (final card in newPolishCards) {
        await _storage.upsertPolishCard(card);
        storedCards++;
      }
    } catch (_) {
      localSaveIssue = '本机记忆或润色卡未全部保存。';
    }
    newMemories = newMemories.take(storedMemories).toList();
    newPolishCards = newPolishCards.take(storedCards).toList();

    episode = episode.copyWith(
      memoriesExtractedCount: newMemories.length + savedOnBackend,
      polishCardsCount: newPolishCards.length,
    );
    var historyEpisode = pendingEpisode ?? episode;
    try {
      await _storage.upsertEpisode(episode);
      historyEpisode = episode;
      _episodes = await _storage.loadEpisodes();
      _memories = await _storage.loadMemories();
      _polishCards = await _storage.loadPolishCards();
    } catch (_) {
      localSaveIssue = '本机通话记录未能完成更新。';
      _episodes = [historyEpisode, ..._episodes.where((e) => e.id != episode.id)];
    }
    if (localSaveIssue != null) _lastError = localSaveIssue;

    if (newMemories.isNotEmpty) {
      _emitPulse(
        kind: MemoryPulseKind.memorySaved,
        title: '已添加记忆',
        subtitle: newMemories.first.title,
      );
    }
    if (newPolishCards.isNotEmpty) {
      _emitPulse(
        kind: MemoryPulseKind.polishReady,
        title: '地道表达',
        subtitle: '新增 ${newPolishCards.length} 条建议',
      );
    }

    final vocabHits = transcriptSnapshot
        .expand((t) => t.highlightedVocab)
        .toSet()
        .toList(growable: false);

    final bundle = SessionReflectionBundle(
      episode: episode,
      extractedMemories: newMemories,
      generatedPolishCards: newPolishCards,
      vocabHits: vocabHits,
      floorNewlyMet: floorWasNewlyMet,
      borrowedPhrases: sessionBorrowed,
      localSaveIssue: localSaveIssue,
    );

    _lastReflection = bundle;
    return bundle;
  }

  // Start once per call, after typed input or a complete learner caption.
  void _beginPractice() {
    if (_sessionStartedAt != null || !_isSessionActive || _closingSession != null) return;
    _sessionStartedAt = _clock();
    _callTimer.start();
    _elapsedTimer?.cancel();
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_isDisposed || !_isSessionActive) return;
      _sessionElapsed = _callTimer.elapsed;

      // Flush incremental spoken seconds every 10s so floor goal celebrates live!
      final delta = _sessionElapsed.inSeconds - _trackedProgressSecondsInSession;
      if (delta >= 10) {
        _trackedProgressSecondsInSession = _sessionElapsed.inSeconds;
        unawaited(_recordProgressIncrement(addedSeconds: delta));
      } else {
        _safeNotify();
      }
    });
  }

  Future<void> _recordProgressIncrement({
    int addedSeconds = 0,
    int addedTurns = 0,
  }) async {
    await _ensureTodayProgressRecord();
    final key = DailyProgress.formatDateKey(_clock());
    final idx = _dailyProgress.indexWhere((d) => d.dateKey == key);
    if (idx < 0) return;

    final previous = _dailyProgress[idx];
    final updated = previous.withAddedActivity(
      addedSeconds: addedSeconds,
      addedTurns: addedTurns,
      floorMinutes: _settings.floorMinutes,
    );

    final nextList = List<DailyProgress>.from(_dailyProgress);
    nextList[idx] = updated;
    _dailyProgress = nextList;
    await _storage.upsertDailyProgress(updated);

    if (!previous.floorMet && updated.floorMet) {
      _celebrationCounter += 1;
      _floorJustMetInSession = true;
      _emitPulse(
        kind: MemoryPulseKind.floorMet,
        title: '今日达标',
        subtitle: '已连续练习 $currentStreakDays 天',
      );
    }

    _safeNotify();
  }

  Future<void> _creditVocabHits(List<VocabItem> hits) async {
    final fresh = hits.where((v) => _mentionedVocabIds.add(v.id)).toList();
    for (final hit in fresh) {
      final idx = _vocab.indexWhere((v) => v.id == hit.id);
      if (idx < 0) continue;
      final current = _vocab[idx];
      final nextCount = current.spokenCount + 1;
      final updated = current.copyWith(spokenCount: nextCount);
      _vocab = List.of(_vocab)..[idx] = updated;
      await _storage.upsertVocab(updated);

      _emitPulse(
        kind: MemoryPulseKind.vocabHit,
        title: '提到 ${updated.word}',
        subtitle: '累计 $nextCount 次',
      );
    }
    _safeNotify();
  }

  // --- Bilingual Bridge & Diagnostics ---

  Future<HowDoYouSayResult> askHowDoYouSay(String chinesePhrase) async {
    final trimmed = chinesePhrase.trim();
    if (trimmed.isEmpty) {
      return _demoEngine.howDoYouSayOffline('卡壳了');
    }
    if (isDemoMode) {
      return _demoEngine.howDoYouSayOffline(trimmed);
    }
    try {
      return await _restService.howDoYouSay(
        chinesePhrase: trimmed,
        settings: _callSettings,
      );
    } catch (_) {
      return _demoEngine.howDoYouSayOffline(trimmed);
    }
  }

  Future<ConnectionTestResult> testApiConnection({
    AppSettings? overrideSettings,
  }) {
    return _restService.testConnection(overrideSettings ?? _settings);
  }

  // --- Memory CRUD ---

  Future<MemoryItem> addMemory({
    required String title,
    required String content,
    required MemoryCategory category,
    bool pinned = false,
  }) async {
    final now = _clock();
    final item = MemoryItem(
      id: 'mem_${_uuid.v4()}',
      title: title.trim(),
      content: content.trim(),
      category: category,
      pinned: pinned,
      createdAt: now,
      updatedAt: now,
    );
    await _storage.upsertMemory(item);
    _memories = await _storage.loadMemories();
    _emitPulse(
      kind: MemoryPulseKind.memorySaved,
      title: '已保存记忆',
      subtitle: item.title,
    );
    _safeNotify();
    return item;
  }

  Future<void> updateMemory(MemoryItem item) async {
    final updated = item.copyWith(updatedAt: _clock());
    await _storage.upsertMemory(updated);
    _memories = await _storage.loadMemories();
    _safeNotify();
  }

  Future<void> togglePinMemory(String id) async {
    final idx = _memories.indexWhere((m) => m.id == id);
    if (idx < 0) return;
    final toggled = _memories[idx].copyWith(
      pinned: !_memories[idx].pinned,
      updatedAt: _clock(),
    );
    await _storage.upsertMemory(toggled);
    _memories = await _storage.loadMemories();
    _safeNotify();
  }

  Future<void> deleteMemory(String id) async {
    await _storage.deleteMemory(id);
    _memories = await _storage.loadMemories();
    _safeNotify();
  }

  // --- Personal Service Facts CRUD (/v1/facts) ---

  Future<void> refreshPersonalFacts({
    bool? includeWithdrawn,
    bool silent = false,
  }) async {
    if (!_usesSharedVocab) return;
    if (includeWithdrawn != null) {
      _includeWithdrawnFacts = includeWithdrawn;
    }
    final backend = _memoryBackend;
    final include = _includeWithdrawnFacts;
    if (!silent) {
      _isLoadingFacts = true;
      _factsError = null;
      _safeNotify();
    }
    try {
      final page = await backend.listFacts(
        limit: 25,
        includeWithdrawn: include,
      );
      if (backend != _memoryBackend || _isDisposed) return;
      _personalFacts = page.items;
      _factsNextCursor = page.next;
      _factsLoaded = true;
      _factsError = null;
    } catch (error) {
      if (backend != _memoryBackend || _isDisposed) return;
      if (!silent) {
        _factsError = MemoryHttpException.describeError(
          error,
          fallback: '无法读取个人记忆列表，请检查个人服务连接。',
        );
      }
    } finally {
      if (backend == _memoryBackend && !silent) {
        _isLoadingFacts = false;
      }
      _safeNotify();
    }
  }

  Future<void> loadMorePersonalFacts() async {
    final cursor = _factsNextCursor;
    if (!_usesSharedVocab || _isLoadingFacts || cursor == null) return;
    final backend = _memoryBackend;
    _isLoadingFacts = true;
    _factsError = null;
    _safeNotify();
    try {
      final page = await backend.listFacts(
        limit: 25,
        after: cursor,
        includeWithdrawn: _includeWithdrawnFacts,
      );
      if (backend != _memoryBackend || _isDisposed) return;
      final seen = {for (final f in _personalFacts) f.key};
      final merged = [
        ..._personalFacts,
        for (final f in page.items)
          if (seen.add(f.key)) f,
      ];
      _personalFacts = merged;
      _factsNextCursor = page.next;
      _factsLoaded = true;
    } catch (error) {
      if (backend != _memoryBackend || _isDisposed) return;
      _factsError = MemoryHttpException.describeError(
        error,
        fallback: '加载更多记忆失败，请稍后重试。',
      );
    } finally {
      if (backend == _memoryBackend) {
        _isLoadingFacts = false;
      }
      _safeNotify();
    }
  }

  Future<PersonalFact> loadPersonalFactDetail(String ref) {
    if (!_usesSharedVocab) {
      return Future<PersonalFact>.error(StateError('当前未连接个人记忆服务。'));
    }
    return _memoryBackend.getFact(ref);
  }

  Future<PersonalFactPage> loadPersonalFactHistory(
    String ref, {
    int limit = 25,
    DateTime? before,
  }) {
    if (!_usesSharedVocab) {
      return Future<PersonalFactPage>.error(StateError('当前未连接个人记忆服务。'));
    }
    return _memoryBackend.factHistory(ref, limit: limit, before: before);
  }

  Future<SharedCalls> loadSharedCalls({CallCursor? cursor}) async {
    if (!_usesSharedVocab) throw StateError('个人服务未连接');
    final backend = _memoryBackend;
    final page = await backend.sharedCalls(cursor: cursor);
    if (!_usesSharedVocab || backend != _memoryBackend) throw StateError('个人服务已切换');
    return page;
  }

  Future<SharedFloor> loadSharedFloor() async {
    if (!_usesSharedVocab) throw StateError('个人服务未连接');
    final backend = _memoryBackend;
    final floor = await backend.sharedFloor(settings.floorMinutes);
    if (!_usesSharedVocab || backend != _memoryBackend) throw StateError('个人服务已切换');
    return floor;
  }

  Future<void> createPersonalFact({
    required String subject,
    required String field,
    required String value,
    required String requestId,
  }) async {
    if (!_usesSharedVocab) throw StateError('当前未连接个人记忆服务。');
    final backend = _memoryBackend;
    final fact = await backend.createFact(
      subject: subject, field: field, value: value, requestId: requestId,
    );
    if (_isDisposed || backend != _memoryBackend) return;
    _personalFacts = [
      if (!fact.isWithdrawn || _includeWithdrawnFacts) fact,
      for (final row in _personalFacts)
        if (row.key != fact.key) row,
    ];
    _safeNotify();
  }

  Future<PersonalFact> patchPersonalFact(
    String ref, {
    required String? value,
    required String ifMatch,
  }) async {
    if (!_usesSharedVocab) {
      throw StateError('当前未连接个人记忆服务。');
    }
    final updated = await _memoryBackend.patchFact(
      ref,
      value: value,
      ifMatch: ifMatch,
    );
    if (_isDisposed) return updated;
    if (updated.isWithdrawn && !_includeWithdrawnFacts) {
      _personalFacts = _personalFacts
          .where((f) => f.key != updated.key && f.version != ref)
          .toList();
    } else {
      final idx = _personalFacts.indexWhere(
        (f) => f.key == updated.key || f.version == ref,
      );
      if (idx >= 0) {
        final next = List<PersonalFact>.from(_personalFacts);
        next[idx] = updated;
        _personalFacts = next;
      } else {
        _personalFacts = [updated, ..._personalFacts];
      }
    }
    _safeNotify();
    return updated;
  }

  Future<void> deletePersonalFact(
    String ref, {
    required String ifMatch,
    String? factKey,
  }) async {
    if (!_usesSharedVocab) {
      throw StateError('当前未连接个人记忆服务。');
    }
    await _memoryBackend.deleteFact(ref, ifMatch: ifMatch);
    if (_isDisposed) return;
    _personalFacts = _personalFacts
        .where((f) => f.version != ref && (factKey == null || f.key != factKey))
        .toList();
    _safeNotify();
  }

  // --- Vocabulary CRUD ---

  Future<void> refreshSharedVocab() => _refreshSharedVocab();

  Future<CatalogPage> searchVocabCatalog(
    String query, {
    int limit = 25,
    int offset = 0,
  }) {
    if (!_usesSharedVocab) {
      return Future<CatalogPage>.error(StateError('当前未连接个人记忆服务。'));
    }
    return _memoryBackend.searchCatalog(query, limit: limit, offset: offset);
  }

  Future<VocabExamplesPage> loadVocabExamples(
    String word, {
    int limit = 25,
    int offset = 0,
  }) {
    if (!_usesSharedVocab) {
      return Future<VocabExamplesPage>.error(StateError('当前未连接个人记忆服务。'));
    }
    return _memoryBackend.vocabExamples(word, limit: limit, offset: offset);
  }

  Future<List<VocabPracticeRecord>> loadVocabPractice(
    String word, {
    int limit = 25,
  }) {
    if (!_usesSharedVocab) {
      return Future<List<VocabPracticeRecord>>.error(StateError('当前未连接个人记忆服务。'));
    }
    return _memoryBackend.vocabPractice(word, limit: limit);
  }

  Future<BorrowedPhrasePage> loadSavedBorrowedForWord(
    String word, {
    int limit = 25,
    int offset = 0,
  }) {
    if (!_usesSharedVocab) {
      return Future<BorrowedPhrasePage>.error(StateError('当前未连接个人记忆服务。'));
    }
    return _memoryBackend.listSavedBorrowed(word, limit: limit, offset: offset);
  }

  Future<VocabExample> editVocabExample(
    String word,
    String exampleId, {
    required String sentence,
    required int revision,
  }) {
    if (!_usesSharedVocab) {
      return Future<VocabExample>.error(StateError('当前未连接个人记忆服务。'));
    }
    return _memoryBackend.editVocabExample(
      word,
      exampleId,
      sentence: sentence,
      revision: revision,
    );
  }

  Future<void> deleteVocabExample(String word, String exampleId, {required int revision}) {
    if (!_usesSharedVocab) {
      return Future<void>.error(StateError('当前未连接个人记忆服务。'));
    }
    return _memoryBackend.deleteVocabExample(word, exampleId, revision: revision);
  }

  Future<void> refreshPendingBorrowed({bool silent = false}) async {
    if (!_usesSharedVocab) return;
    final backend = _memoryBackend;
    if (!silent) {
      _isLoadingBorrowed = true;
      _safeNotify();
    }
    try {
      final items = await backend.listPendingBorrowed();
      if (backend != _memoryBackend || _isDisposed) return;
      _pendingBorrowed = items;
      _borrowedLoaded = true;
    } catch (_) {
      // Non-blocking: vocab list remains usable even if pending offers fail to load.
    } finally {
      if (backend == _memoryBackend && !silent) {
        _isLoadingBorrowed = false;
      }
      _safeNotify();
    }
  }

  Future<String> acceptBorrowedPhrase(String offerId) async {
    if (!_usesSharedVocab) {
      throw StateError('当前未连接个人记忆服务。');
    }
    final term = await _memoryBackend.acceptBorrowed(offerId);
    if (_isDisposed) return term;
    _pendingBorrowed = _pendingBorrowed
        .where((item) => item.id != offerId)
        .toList(growable: false);
    await _refreshSharedVocab();
    return term;
  }

  Future<void> dismissBorrowedPhrase(String offerId) async {
    if (!_usesSharedVocab) {
      throw StateError('当前未连接个人记忆服务。');
    }
    await _memoryBackend.dismissBorrowed(offerId);
    if (_isDisposed) return;
    _pendingBorrowed = _pendingBorrowed
        .where((item) => item.id != offerId)
        .toList(growable: false);
    _safeNotify();
  }

  Future<List<VocabReviewEntry>> loadVocabReviewQueue({int limit = 12}) {
    if (!_usesSharedVocab) {
      return Future<List<VocabReviewEntry>>.error(StateError('当前未连接个人记忆服务。'));
    }
    return _memoryBackend.reviewQueue(limit: limit);
  }

  Future<VocabReviewReceipt> submitVocabReview(
    String word,
    String reviewId, {
    required String rating,
    String? previousReview,
  }) {
    if (!_usesSharedVocab) {
      return Future<VocabReviewReceipt>.error(StateError('当前未连接个人记忆服务。'));
    }
    return _memoryBackend.submitReview(
      word,
      reviewId,
      rating: rating,
      previousReview: previousReview,
    );
  }

  Future<void> _refreshSharedVocab() async {
    if (!_usesSharedVocab || _isDisposed) return;
    final backend = _memoryBackend;
    final request = ++_vocabRequest;
    bool current() => request == _vocabRequest && backend == _memoryBackend && !_isDisposed;
    _loadingVocab = true;
    _vocabUnavailable = false;
    _safeNotify();
    try {
      final items = await backend.vocabularyTargets();
      if (current()) _sharedVocab = items;
    } catch (_) {
      if (current()) _vocabUnavailable = true;
    } finally {
      if (current()) {
        _loadingVocab = false;
        _safeNotify();
      }
    }
  }

  Future<VocabItem> addVocab({
    required String word,
    String phonetic = '',
    required String meaningZh,
    String exampleEn = '',
    bool activeToday = true,
  }) async {
    final item = VocabItem(
      id: 'voc_${_uuid.v4()}',
      word: word.trim(),
      phonetic: phonetic.trim(),
      meaningZh: meaningZh.trim(),
      exampleEn: exampleEn.trim().isEmpty
          ? 'Try weaving "${word.trim()}" naturally into your next chat.'
          : exampleEn.trim(),
      activeToday: activeToday,
      status: VocabStatus.queued,
      spokenCount: 0,
      createdAt: _clock(),
    );
    if (_usesSharedVocab) {
      final shared = await _memoryBackend.putVocabulary(item.copyWith(exampleEn: exampleEn.trim()));
      await _refreshSharedVocab();
      return shared;
    }
    await _storage.upsertVocab(item);
    _vocab = await _storage.loadVocab();
    _safeNotify();
    return item;
  }

  Future<void> updateVocab(VocabItem item) async {
    if (_usesSharedVocab) {
      await _memoryBackend.putVocabulary(item);
      await _refreshSharedVocab();
      return;
    }
    await _storage.upsertVocab(item);
    _vocab = await _storage.loadVocab();
    _safeNotify();
  }

  Future<void> toggleVocabActiveToday(String id) async {
    final items = vocab;
    final idx = items.indexWhere((v) => v.id == id);
    if (idx < 0) return;
    await updateVocab(items[idx].copyWith(activeToday: !items[idx].activeToday));
  }

  Future<void> cycleVocabStatus(String id) async {
    final items = vocab;
    final idx = items.indexWhere((v) => v.id == id);
    if (idx < 0) return;
    final current = items[idx];
    final nextStatus = switch (current.status) {
      VocabStatus.queued => VocabStatus.spokenInChat,
      VocabStatus.spokenInChat => VocabStatus.naturalized,
      VocabStatus.naturalized => VocabStatus.queued,
    };
    await updateVocab(current.copyWith(status: nextStatus));
  }

  Future<void> deleteVocab(String id) async {
    if (_usesSharedVocab) {
      final target = _sharedVocab.where((v) => v.id == id).firstOrNull;
      if (target != null) await _memoryBackend.deleteVocabulary(target.word);
      await _refreshSharedVocab();
      return;
    }
    await _storage.deleteVocab(id);
    _vocab = await _storage.loadVocab();
    _safeNotify();
  }

  // --- Native Polish CRUD ---

  Future<void> addPolishCard(NativePolishCard card) async {
    await _storage.upsertPolishCard(card);
    _polishCards = await _storage.loadPolishCards();
    _safeNotify();
  }

  Future<void> toggleSavePolishCard(String id) async {
    final idx = _polishCards.indexWhere((c) => c.id == id);
    if (idx < 0) return;
    final toggled = _polishCards[idx].copyWith(saved: !_polishCards[idx].saved);
    await _storage.upsertPolishCard(toggled);
    _polishCards = await _storage.loadPolishCards();
    _safeNotify();
  }

  Future<void> deletePolishCard(String id) async {
    await _storage.deletePolishCard(id);
    _polishCards = await _storage.loadPolishCards();
    _safeNotify();
  }

  // --- Settings & Data Management ---

  /// Passing no endpoint disconnects this device. Changes take effect after
  /// the secure write succeeds, so a failed rotation preserves the old pair.
  Future<void> configurePersonalService({String? url, String token = ''}) async {
    final store = _personalCredentials;
    if (store == null || !_isInitialized || _isDisposed || _isSessionActive ||
        _closingSession != null || _changingService) {
      throw StateError('请在通话与保存结束后更换个人服务。');
    }
    final origin = url == null ? '' : MemoryBackend.serviceOrigin(url);
    final bearer = token.trim();
    if (url != null && !RegExp(r'^[!-~]+$').hasMatch(bearer)) {
      throw const FormatException('请输入个人服务访问令牌。');
    }
    _changingService = true;
    final next = MemoryBackend(baseUrl: origin, token: bearer);
    try {
      if (url == null) {
        await store.clear();
      } else {
        await next.checkConnection();
        await store.write(origin, bearer);
      }
      if (_isDisposed) return;
      _memoryBackend.close();
      _memoryBackend = next;
      _useBackend = false;
      _sessionVocab = const [];
      _sharedVocab = [];
      _vocabRequest++;
      _loadingVocab = _vocabUnavailable = false;
      _pendingBorrowed = const <BorrowedPhrase>[];
      _borrowedLoaded = false;
      _personalFacts = <PersonalFact>[];
      _factsNextCursor = null;
      _factsLoaded = false;
      _factsError = null;
      _safeNotify();
      if (_usesSharedVocab) {
        await _refreshSharedVocab();
        await _reconcilePendingReceipts();
      }
    } finally {
      if (_memoryBackend != next) next.close();
      _changingService = false;
    }
  }

  Future<bool> updateSettings(AppSettings next) async {
    if (_settingsLoadFailed || _settingsSaving) return false;
    _settingsSaving = true;
    final previouslyDemo = _settings.isDemoModeEffective;
    try {
      await _storage.saveSettings(next);
    } catch (_) {
      _settingsError = '设备设置保存失败，请稍后重试。';
      _safeNotify();
      return false;
    } finally {
      _settingsSaving = false;
    }
    _settingsError = null;
    _settings = next;
    if (_memoryBackend.enabled && previouslyDemo && !next.isDemoModeEffective) {
      await _refreshSharedVocab();
    }
    _safeNotify();
    return true;
  }

  Future<void> toggleDarkMode() async {
    await updateSettings(_settings.copyWith(darkMode: !_settings.darkMode));
  }

  Future<void> clearSessionResumptionHandle() async {
    _resumption = null;
    await _storeResumption(null);
    _safeNotify();
  }

  bool get hasSeedData =>
      _memories.any((m) => m.id.startsWith('seed_')) ||
      _vocab.any((v) => v.id.startsWith('seed_')) ||
      _polishCards.any((p) => p.id.startsWith('seed_')) ||
      _episodes.any((e) => e.id.startsWith('seed_'));

  int get seedMemoryCount =>
      _memories.where((m) => m.id.startsWith('seed_')).length;

  int get seedVocabCount =>
      _vocab.where((v) => v.id.startsWith('seed_')).length;

  Future<void> clearSeedDataOnly() async {
    final seedMemIds = _memories
        .where((m) => m.id.startsWith('seed_'))
        .map((m) => m.id)
        .toList();
    final seedVocabIds = _vocab
        .where((v) => v.id.startsWith('seed_'))
        .map((v) => v.id)
        .toList();
    final seedPolishIds = _polishCards
        .where((p) => p.id.startsWith('seed_'))
        .map((p) => p.id)
        .toList();
    final seedEpisodeIds = _episodes
        .where((e) => e.id.startsWith('seed_'))
        .map((e) => e.id)
        .toList();

    final todayKey = DailyProgress.formatDateKey(_clock());
    final keptEpisodeDates = _episodes
        .where((e) => !e.id.startsWith('seed_'))
        .map((e) => DailyProgress.formatDateKey(e.startedAt))
        .toSet();
    final seedProgressDates = _dailyProgress
        .where(
          (d) => d.dateKey != todayKey && !keptEpisodeDates.contains(d.dateKey),
        )
        .map((d) => d.dateKey)
        .toList();

    for (final id in seedMemIds) {
      await _storage.deleteMemory(id);
    }
    for (final id in seedVocabIds) {
      await _storage.deleteVocab(id);
    }
    for (final id in seedPolishIds) {
      await _storage.deletePolishCard(id);
    }
    for (final id in seedEpisodeIds) {
      await _storage.deleteEpisode(id);
    }
    for (final dateKey in seedProgressDates) {
      await _storage.deleteDailyProgress(dateKey);
    }

    _memories = await _storage.loadMemories();
    _vocab = await _storage.loadVocab();
    _polishCards = await _storage.loadPolishCards();
    _episodes = await _storage.loadEpisodes();
    _dailyProgress = await _storage.loadDailyProgress();
    await _ensureTodayProgressRecord();
    _safeNotify();
  }

  Future<void> resetAllDataToSeed() async {
    await _storage.resetToSeedData(reference: _clock());
    _memories = await _storage.loadMemories();
    _vocab = await _storage.loadVocab();
    _polishCards = await _storage.loadPolishCards();
    _episodes = await _storage.loadEpisodes();
    _dailyProgress = await _storage.loadDailyProgress();
    await _ensureTodayProgressRecord();
    _safeNotify();
  }

  void _emitPulse({
    required MemoryPulseKind kind,
    required String title,
    required String subtitle,
  }) {
    if (_pulseController.isClosed) return;
    _pulseController.add(
      MemoryPulseEvent(
        id: 'pulse_${_uuid.v4()}',
        kind: kind,
        title: title,
        subtitle: subtitle,
        timestamp: _clock(),
      ),
    );
  }

  void _safeNotify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _advanceVoiceTurn();
    _elapsedTimer?.cancel();
    _speechWaveTimer?.cancel();
    unawaited(_demoStreamSub?.cancel());
    unawaited(_micSub?.cancel());
    unawaited(_liveSub?.cancel());
    unawaited(_ampSub?.cancel());
    _amplitude.dispose();
    _speechSynthesizer.dispose();
    unawaited(_liveService.dispose());
    unawaited(_audioEngine.dispose());
    _restService.dispose();
    _memoryBackend.close();
    unawaited(_storage.close());
    unawaited(_pulseController.close());
    super.dispose();
  }
}
