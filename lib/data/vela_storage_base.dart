import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/vela_models.dart';
import 'personal_service_credentials.dart';
import 'vela_seed_data.dart';

/// Platform-agnostic persistent memory & state storage contract for Vela.
abstract class VelaStorage {
  /// Human-readable label shown in Settings telemetry.
  String get storageBackendLabel;

  Future<void> initialize();

  Future<bool> isSeeded();
  Future<void> markSeeded();

  Future<List<MemoryItem>> loadMemories();
  Future<void> upsertMemory(MemoryItem item);
  Future<void> deleteMemory(String id);

  Future<List<VocabItem>> loadVocab();
  Future<void> upsertVocab(VocabItem item);
  Future<void> deleteVocab(String id);

  Future<List<NativePolishCard>> loadPolishCards();
  Future<void> upsertPolishCard(NativePolishCard card);
  Future<void> deletePolishCard(String id);

  Future<List<ConversationEpisode>> loadEpisodes();
  Future<void> upsertEpisode(ConversationEpisode episode);
  Future<void> confirmEpisodeMemory(ConversationEpisode expected, int saved, int limitedTurns);
  Future<void> deleteEpisode(String id);

  Future<List<DailyProgress>> loadDailyProgress();
  Future<void> upsertDailyProgress(DailyProgress progress);
  Future<void> deleteDailyProgress(String dateKey);

  Future<AppSettings> loadSettings();
  Future<void> saveSettings(AppSettings settings);

  Future<String?> loadSessionResumptionHandle();
  Future<void> saveSessionResumptionHandle(String? handle);

  Future<void> clearAllEntities();

  /// Populates initial companion memories, vocab, polish cards, episodes, and
  /// streak history once on first launch.
  Future<void> seedIfEmpty({DateTime? reference}) async {
    if (await isSeeded()) return;
    final existingMemories = await loadMemories();
    final existingVocab = await loadVocab();
    if (existingMemories.isEmpty && existingVocab.isEmpty) {
      await _writeSeedData(reference: reference);
    }
    await markSeeded();
  }

  /// Resets domain records back to curated seed data (preserving API settings).
  Future<void> resetToSeedData({DateTime? reference}) async {
    await clearAllEntities();
    await _writeSeedData(reference: reference);
    await markSeeded();
  }

  Future<void> _writeSeedData({DateTime? reference}) async {
    for (final item in VelaSeedData.memories(reference)) {
      await upsertMemory(item);
    }
    for (final item in VelaSeedData.vocab(reference)) {
      await upsertVocab(item);
    }
    for (final item in VelaSeedData.polishCards(reference)) {
      await upsertPolishCard(item);
    }
    for (final item in VelaSeedData.episodes(reference)) {
      await upsertEpisode(item);
    }
    for (final item in VelaSeedData.dailyProgress(reference)) {
      await upsertDailyProgress(item);
    }
  }

  Future<void> close();
}

/// Cross-platform JSON persistence powered by [SharedPreferences].
/// Used natively on Web and Desktop (Windows/macOS/Linux), and as a resilient
/// fallback if SQLite is unavailable.
class SharedPreferencesVelaStorage extends VelaStorage {
  SharedPreferencesVelaStorage({SharedPreferences? preferences, this.protectedSettings})
    : _prefs = preferences;

  final ProtectedAppSettings? protectedSettings;

  static const String _kSeeded = 'vela_seeded_v1';
  static const String _kMemories = 'vela_memories_v1';
  static const String _kVocab = 'vela_vocab_v1';
  static const String _kPolish = 'vela_polish_cards_v1';
  static const String _kEpisodes = 'vela_episodes_v1';
  static const String _kDailyProgress = 'vela_daily_progress_v1';
  static const String _kSettings = 'vela_settings_v1';
  static const String _kResumptionHandle = 'vela_session_resumption_handle_v1';

  SharedPreferences? _prefs;

  @override
  String get storageBackendLabel => 'SharedPreferences JSON';

  Future<SharedPreferences> _ensurePrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  @override
  Future<void> initialize() async {
    await _ensurePrefs();
  }

  @override
  Future<bool> isSeeded() async {
    final prefs = await _ensurePrefs();
    return prefs.getBool(_kSeeded) ?? false;
  }

  @override
  Future<void> markSeeded() async {
    final prefs = await _ensurePrefs();
    await prefs.setBool(_kSeeded, true);
  }

  List<Map<String, dynamic>> _readJsonList(SharedPreferences prefs, String key) {
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {
      // Corrupted cache entry; return empty list safely.
    }
    return <Map<String, dynamic>>[];
  }

  Future<void> _writeJsonList(
    SharedPreferences prefs,
    String key,
    List<Map<String, dynamic>> items,
  ) async {
    await prefs.setString(key, jsonEncode(items));
  }

  @override
  Future<List<MemoryItem>> loadMemories() async {
    final prefs = await _ensurePrefs();
    final list = _readJsonList(prefs, _kMemories)
        .map(MemoryItem.fromJson)
        .toList();
    list.sort(_compareMemories);
    return list;
  }

  @override
  Future<void> upsertMemory(MemoryItem item) async {
    final prefs = await _ensurePrefs();
    final items = await loadMemories();
    final index = items.indexWhere((m) => m.id == item.id);
    if (index >= 0) {
      items[index] = item;
    } else {
      items.add(item);
    }
    items.sort(_compareMemories);
    await _writeJsonList(
      prefs,
      _kMemories,
      items.map((e) => e.toJson()).toList(growable: false),
    );
  }

  @override
  Future<void> deleteMemory(String id) async {
    final prefs = await _ensurePrefs();
    final items = await loadMemories();
    items.removeWhere((m) => m.id == id);
    await _writeJsonList(
      prefs,
      _kMemories,
      items.map((e) => e.toJson()).toList(growable: false),
    );
  }

  @override
  Future<List<VocabItem>> loadVocab() async {
    final prefs = await _ensurePrefs();
    final list = _readJsonList(prefs, _kVocab).map(VocabItem.fromJson).toList();
    list.sort(_compareVocab);
    return list;
  }

  @override
  Future<void> upsertVocab(VocabItem item) async {
    final prefs = await _ensurePrefs();
    final items = await loadVocab();
    final index = items.indexWhere((v) => v.id == item.id);
    if (index >= 0) {
      items[index] = item;
    } else {
      items.add(item);
    }
    items.sort(_compareVocab);
    await _writeJsonList(
      prefs,
      _kVocab,
      items.map((e) => e.toJson()).toList(growable: false),
    );
  }

  @override
  Future<void> deleteVocab(String id) async {
    final prefs = await _ensurePrefs();
    final items = await loadVocab();
    items.removeWhere((v) => v.id == id);
    await _writeJsonList(
      prefs,
      _kVocab,
      items.map((e) => e.toJson()).toList(growable: false),
    );
  }

  @override
  Future<List<NativePolishCard>> loadPolishCards() async {
    final prefs = await _ensurePrefs();
    final list = _readJsonList(prefs, _kPolish)
        .map(NativePolishCard.fromJson)
        .toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<void> upsertPolishCard(NativePolishCard card) async {
    final prefs = await _ensurePrefs();
    final items = await loadPolishCards();
    final index = items.indexWhere((c) => c.id == card.id);
    if (index >= 0) {
      items[index] = card;
    } else {
      items.add(card);
    }
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    await _writeJsonList(
      prefs,
      _kPolish,
      items.map((e) => e.toJson()).toList(growable: false),
    );
  }

  @override
  Future<void> deletePolishCard(String id) async {
    final prefs = await _ensurePrefs();
    final items = await loadPolishCards();
    items.removeWhere((c) => c.id == id);
    await _writeJsonList(
      prefs,
      _kPolish,
      items.map((e) => e.toJson()).toList(growable: false),
    );
  }

  @override
  Future<List<ConversationEpisode>> loadEpisodes() async {
    final prefs = await _ensurePrefs();
    return _episodesFrom(prefs);
  }

  List<ConversationEpisode> _episodesFrom(SharedPreferences prefs) {
    final list = _readJsonList(prefs, _kEpisodes)
        .map(ConversationEpisode.fromJson)
        .toList();
    list.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return list;
  }

  @override
  Future<void> upsertEpisode(ConversationEpisode episode) async {
    final prefs = await _ensurePrefs();
    final items = _episodesFrom(prefs);
    final index = items.indexWhere((e) => e.id == episode.id);
    if (index >= 0) {
      items[index] = episode;
    } else {
      items.add(episode);
    }
    items.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    await _writeJsonList(
      prefs,
      _kEpisodes,
      items.map((e) => e.toJson()).toList(growable: false),
    );
  }

  @override
  Future<void> deleteEpisode(String id) async {
    final prefs = await _ensurePrefs();
    final items = _episodesFrom(prefs);
    items.removeWhere((e) => e.id == id);
    await _writeJsonList(
      prefs,
      _kEpisodes,
      items.map((e) => e.toJson()).toList(growable: false),
    );
  }

  @override
  Future<void> confirmEpisodeMemory(ConversationEpisode expected, int saved, int limitedTurns) async {
    final prefs = await _ensurePrefs();
    final items = _episodesFrom(prefs);
    final index = items.indexWhere((e) => e.id == expected.id && e.pendingMemoryDigest == expected.pendingMemoryDigest);
    if (index < 0) return;
    items[index] = items[index].copyWith(
      memoriesExtractedCount: saved, limitedMemoryTurns: limitedTurns, pendingMemoryDigest: '',
    );
    await _writeJsonList(prefs, _kEpisodes, items.map((e) => e.toJson()).toList());
  }

  @override
  Future<List<DailyProgress>> loadDailyProgress() async {
    final prefs = await _ensurePrefs();
    final list = _readJsonList(prefs, _kDailyProgress)
        .map(DailyProgress.fromJson)
        .toList();
    list.sort((a, b) => a.dateKey.compareTo(b.dateKey));
    return list;
  }

  @override
  Future<void> upsertDailyProgress(DailyProgress progress) async {
    final prefs = await _ensurePrefs();
    final items = await loadDailyProgress();
    final index = items.indexWhere((d) => d.dateKey == progress.dateKey);
    if (index >= 0) {
      items[index] = progress;
    } else {
      items.add(progress);
    }
    items.sort((a, b) => a.dateKey.compareTo(b.dateKey));
    await _writeJsonList(
      prefs,
      _kDailyProgress,
      items.map((e) => e.toJson()).toList(growable: false),
    );
  }

  @override
  Future<void> deleteDailyProgress(String dateKey) async {
    final prefs = await _ensurePrefs();
    final items = await loadDailyProgress();
    items.removeWhere((d) => d.dateKey == dateKey);
    await _writeJsonList(
      prefs,
      _kDailyProgress,
      items.map((e) => e.toJson()).toList(growable: false),
    );
  }

  @override
  Future<AppSettings> loadSettings() async {
    final prefs = await _ensurePrefs();
    final raw = prefs.getString(_kSettings);
    final secure = protectedSettings;
    if (secure != null) return secure.load(raw, removeLegacySettings);
    if (raw == null || raw.isEmpty) return const AppSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return AppSettings.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      // Return defaults if malformed.
    }
    return const AppSettings();
  }

  Future<String?> legacySettings() async => (await _ensurePrefs()).getString(_kSettings);

  Future<void> removeLegacySettings() async {
    final prefs = await _ensurePrefs();
    if (!await prefs.remove(_kSettings)) {
      await prefs.reload();
      throw StateError('无法清除旧版设置。');
    }
  }

  @override
  Future<void> saveSettings(AppSettings settings) async {
    final secure = protectedSettings;
    if (secure != null) return secure.save(settings);
    final prefs = await _ensurePrefs();
    await prefs.setString(_kSettings, jsonEncode(settings.toJson(includeApiKey: true)));
  }

  @override
  Future<String?> loadSessionResumptionHandle() async {
    final prefs = await _ensurePrefs();
    final handle = prefs.getString(_kResumptionHandle);
    return (handle == null || handle.isEmpty) ? null : handle;
  }

  @override
  Future<void> saveSessionResumptionHandle(String? handle) async {
    final prefs = await _ensurePrefs();
    if (handle == null || handle.isEmpty) {
      await prefs.remove(_kResumptionHandle);
    } else {
      await prefs.setString(_kResumptionHandle, handle);
    }
  }

  @override
  Future<void> clearAllEntities() async {
    final prefs = await _ensurePrefs();
    await prefs.remove(_kMemories);
    await prefs.remove(_kVocab);
    await prefs.remove(_kPolish);
    await prefs.remove(_kEpisodes);
    await prefs.remove(_kDailyProgress);
    await prefs.remove(_kSeeded);
  }

  @override
  Future<void> close() async {}
}

/// Pure in-memory storage backend for deterministic unit & widget tests.
class InMemoryVelaStorage extends VelaStorage {
  bool _seeded = false;
  final Map<String, MemoryItem> _memories = <String, MemoryItem>{};
  final Map<String, VocabItem> _vocab = <String, VocabItem>{};
  final Map<String, NativePolishCard> _polish = <String, NativePolishCard>{};
  final Map<String, ConversationEpisode> _episodes =
      <String, ConversationEpisode>{};
  final Map<String, DailyProgress> _daily = <String, DailyProgress>{};
  AppSettings _settings = const AppSettings();
  String? _resumptionHandle;

  @override
  String get storageBackendLabel => 'In-Memory';

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> isSeeded() async => _seeded;

  @override
  Future<void> markSeeded() async {
    _seeded = true;
  }

  @override
  Future<List<MemoryItem>> loadMemories() async {
    final list = _memories.values.toList();
    list.sort(_compareMemories);
    return list;
  }

  @override
  Future<void> upsertMemory(MemoryItem item) async {
    _memories[item.id] = item;
  }

  @override
  Future<void> deleteMemory(String id) async {
    _memories.remove(id);
  }

  @override
  Future<List<VocabItem>> loadVocab() async {
    final list = _vocab.values.toList();
    list.sort(_compareVocab);
    return list;
  }

  @override
  Future<void> upsertVocab(VocabItem item) async {
    _vocab[item.id] = item;
  }

  @override
  Future<void> deleteVocab(String id) async {
    _vocab.remove(id);
  }

  @override
  Future<List<NativePolishCard>> loadPolishCards() async {
    final list = _polish.values.toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<void> upsertPolishCard(NativePolishCard card) async {
    _polish[card.id] = card;
  }

  @override
  Future<void> deletePolishCard(String id) async {
    _polish.remove(id);
  }

  @override
  Future<List<ConversationEpisode>> loadEpisodes() async {
    final list = _episodes.values.toList();
    list.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return list;
  }

  @override
  Future<void> upsertEpisode(ConversationEpisode episode) async {
    _episodes[episode.id] = episode;
  }

  @override
  Future<void> confirmEpisodeMemory(ConversationEpisode expected, int saved, int limitedTurns) async {
    final current = _episodes[expected.id];
    if (current == null || current.pendingMemoryDigest != expected.pendingMemoryDigest) return;
    _episodes[expected.id] = current.copyWith(
      memoriesExtractedCount: saved, limitedMemoryTurns: limitedTurns, pendingMemoryDigest: '',
    );
  }

  @override
  Future<void> deleteEpisode(String id) async {
    _episodes.remove(id);
  }

  @override
  Future<List<DailyProgress>> loadDailyProgress() async {
    final list = _daily.values.toList();
    list.sort((a, b) => a.dateKey.compareTo(b.dateKey));
    return list;
  }

  @override
  Future<void> upsertDailyProgress(DailyProgress progress) async {
    _daily[progress.dateKey] = progress;
  }

  @override
  Future<void> deleteDailyProgress(String dateKey) async {
    _daily.remove(dateKey);
  }

  @override
  Future<AppSettings> loadSettings() async => _settings;

  @override
  Future<void> saveSettings(AppSettings settings) async {
    _settings = settings;
  }

  @override
  Future<String?> loadSessionResumptionHandle() async => _resumptionHandle;

  @override
  Future<void> saveSessionResumptionHandle(String? handle) async {
    _resumptionHandle = (handle == null || handle.isEmpty) ? null : handle;
  }

  @override
  Future<void> clearAllEntities() async {
    _memories.clear();
    _vocab.clear();
    _polish.clear();
    _episodes.clear();
    _daily.clear();
    _seeded = false;
  }

  @override
  Future<void> close() async {}
}

int _compareMemories(MemoryItem a, MemoryItem b) {
  if (a.pinned != b.pinned) {
    return a.pinned ? -1 : 1;
  }
  return b.updatedAt.compareTo(a.updatedAt);
}

int _compareVocab(VocabItem a, VocabItem b) {
  if (a.activeToday != b.activeToday) {
    return a.activeToday ? -1 : 1;
  }
  return b.createdAt.compareTo(a.createdAt);
}
