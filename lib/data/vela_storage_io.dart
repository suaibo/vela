import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/vela_models.dart';
import 'personal_service_credentials.dart';
import 'vela_storage_base.dart';

/// Native IO platform factory:
/// - Android / iOS: Real SQLite (`vela_memory.db`) via `sqflite` with automatic
///   fallback to [SharedPreferencesVelaStorage] if initialization fails.
/// - Windows / macOS / Linux (without sqflite_ffi): seamlessly uses
///   [SharedPreferencesVelaStorage] for zero-crash desktop persistence.
VelaStorage createPlatformStorage() {
  final secure = Platform.isAndroid || Platform.isWindows ? const ProtectedAppSettings() : null;
  if (Platform.isAndroid || Platform.isIOS) {
    return SqfliteVelaStorage(protectedSettings: secure);
  }
  return SharedPreferencesVelaStorage(protectedSettings: secure);
}

/// Persistent SQLite storage engine (`vela_memory.db`) for mobile platforms.
class SqfliteVelaStorage extends VelaStorage {
  SqfliteVelaStorage({this.protectedSettings});

  final ProtectedAppSettings? protectedSettings;
  late final _preferences = SharedPreferencesVelaStorage(protectedSettings: protectedSettings);
  static const String _dbName = 'vela_memory.db';
  static const int _dbVersion = 2;

  static const String _kSeeded = 'seeded_v1';
  static const String _kSettings = 'settings_v1';
  static const String _kResumptionHandle = 'session_resumption_handle_v1';

  Database? _db;
  SharedPreferencesVelaStorage? _fallback;

  @override
  String get storageBackendLabel => _fallback != null
      ? 'SharedPreferences JSON (Fallback)'
      : 'SQLite (vela_memory.db)';

  @override
  Future<void> initialize() async {
    if (_db != null || _fallback != null) return;
    try {
      final dbDir = await getDatabasesPath();
      final dbPath = p.join(dbDir, _dbName);
      _db = await openDatabase(
        dbPath,
        version: _dbVersion,
        onCreate: _onCreate,
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await db.execute("ALTER TABLE episodes ADD COLUMN pending_memory_digest TEXT NOT NULL DEFAULT ''");
            await db.execute('ALTER TABLE episodes ADD COLUMN limited_memory_turns INTEGER NOT NULL DEFAULT 0');
          }
        },
      );
    } catch (_) {
      _fallback = _preferences;
      await _fallback!.initialize();
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE memories (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        content TEXT NOT NULL,
        category TEXT NOT NULL,
        pinned INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        source_episode_id TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE vocab (
        id TEXT PRIMARY KEY,
        word TEXT NOT NULL,
        phonetic TEXT NOT NULL,
        meaning_zh TEXT NOT NULL,
        example_en TEXT NOT NULL,
        active_today INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL,
        spoken_count INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE polish_cards (
        id TEXT PRIMARY KEY,
        you_said TEXT NOT NULL,
        native_way TEXT NOT NULL,
        why_better TEXT NOT NULL,
        saved INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE episodes (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        summary TEXT NOT NULL,
        mood_tag TEXT NOT NULL,
        started_at TEXT NOT NULL,
        duration_seconds INTEGER NOT NULL DEFAULT 0,
        turn_count INTEGER NOT NULL DEFAULT 0,
        memories_extracted_count INTEGER NOT NULL DEFAULT 0,
        polish_cards_count INTEGER NOT NULL DEFAULT 0,
        pending_memory_digest TEXT NOT NULL DEFAULT '',
        limited_memory_turns INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE daily_progress (
        date_key TEXT PRIMARY KEY,
        spoken_seconds INTEGER NOT NULL DEFAULT 0,
        turns_count INTEGER NOT NULL DEFAULT 0,
        floor_met INTEGER NOT NULL DEFAULT 0,
        full_flow_met INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE kv_store (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
  }

  Future<Database?> _ensureDb() async {
    if (_db == null && _fallback == null) {
      await initialize();
    }
    return _db;
  }

  Future<String?> _getKv(Database db, String key) async {
    final rows = await db.query(
      'kv_store',
      columns: <String>['value'],
      where: 'key = ?',
      whereArgs: <Object>[key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value']?.toString();
  }

  Future<void> _setKv(Database db, String key, String value) async {
    await db.insert(
      'kv_store',
      <String, Object?>{'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> _deleteKv(Database db, String key) async {
    await db.delete(
      'kv_store',
      where: 'key = ?',
      whereArgs: <Object>[key],
    );
  }

  @override
  Future<bool> isSeeded() async {
    final db = await _ensureDb();
    if (db == null) return _fallback!.isSeeded();
    return (await _getKv(db, _kSeeded)) == '1';
  }

  @override
  Future<void> markSeeded() async {
    final db = await _ensureDb();
    if (db == null) {
      await _fallback!.markSeeded();
      return;
    }
    await _setKv(db, _kSeeded, '1');
  }

  @override
  Future<List<MemoryItem>> loadMemories() async {
    final db = await _ensureDb();
    if (db == null) return _fallback!.loadMemories();
    final rows = await db.query(
      'memories',
      orderBy: 'pinned DESC, updated_at DESC',
    );
    return rows.map((row) {
      return MemoryItem(
        id: row['id'].toString(),
        title: row['title'].toString(),
        content: row['content'].toString(),
        category: MemoryCategory.fromName(row['category']?.toString()),
        pinned: (row['pinned'] as int? ?? 0) != 0,
        createdAt: DateTime.tryParse(row['created_at'].toString()) ??
            DateTime.now(),
        updatedAt: DateTime.tryParse(row['updated_at'].toString()) ??
            DateTime.now(),
        sourceEpisodeId: row['source_episode_id']?.toString(),
      );
    }).toList();
  }

  @override
  Future<void> upsertMemory(MemoryItem item) async {
    final db = await _ensureDb();
    if (db == null) {
      await _fallback!.upsertMemory(item);
      return;
    }
    await db.insert(
      'memories',
      <String, Object?>{
        'id': item.id,
        'title': item.title,
        'content': item.content,
        'category': item.category.name,
        'pinned': item.pinned ? 1 : 0,
        'created_at': item.createdAt.toIso8601String(),
        'updated_at': item.updatedAt.toIso8601String(),
        'source_episode_id': item.sourceEpisodeId,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteMemory(String id) async {
    final db = await _ensureDb();
    if (db == null) {
      await _fallback!.deleteMemory(id);
      return;
    }
    await db.delete('memories', where: 'id = ?', whereArgs: <Object>[id]);
  }

  @override
  Future<List<VocabItem>> loadVocab() async {
    final db = await _ensureDb();
    if (db == null) return _fallback!.loadVocab();
    final rows = await db.query(
      'vocab',
      orderBy: 'active_today DESC, created_at DESC',
    );
    return rows.map((row) {
      return VocabItem(
        id: row['id'].toString(),
        word: row['word'].toString(),
        phonetic: row['phonetic'].toString(),
        meaningZh: row['meaning_zh'].toString(),
        exampleEn: row['example_en'].toString(),
        activeToday: (row['active_today'] as int? ?? 0) != 0,
        status: VocabStatus.fromName(row['status']?.toString()),
        spokenCount: (row['spoken_count'] as int?) ?? 0,
        createdAt: DateTime.tryParse(row['created_at'].toString()) ??
            DateTime.now(),
      );
    }).toList();
  }

  @override
  Future<void> upsertVocab(VocabItem item) async {
    final db = await _ensureDb();
    if (db == null) {
      await _fallback!.upsertVocab(item);
      return;
    }
    await db.insert(
      'vocab',
      <String, Object?>{
        'id': item.id,
        'word': item.word,
        'phonetic': item.phonetic,
        'meaning_zh': item.meaningZh,
        'example_en': item.exampleEn,
        'active_today': item.activeToday ? 1 : 0,
        'status': item.status.name,
        'spoken_count': item.spokenCount,
        'created_at': item.createdAt.toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteVocab(String id) async {
    final db = await _ensureDb();
    if (db == null) {
      await _fallback!.deleteVocab(id);
      return;
    }
    await db.delete('vocab', where: 'id = ?', whereArgs: <Object>[id]);
  }

  @override
  Future<List<NativePolishCard>> loadPolishCards() async {
    final db = await _ensureDb();
    if (db == null) return _fallback!.loadPolishCards();
    final rows = await db.query('polish_cards', orderBy: 'created_at DESC');
    return rows.map((row) {
      return NativePolishCard(
        id: row['id'].toString(),
        youSaid: row['you_said'].toString(),
        nativeWay: row['native_way'].toString(),
        whyBetter: row['why_better'].toString(),
        saved: (row['saved'] as int? ?? 0) != 0,
        createdAt: DateTime.tryParse(row['created_at'].toString()) ??
            DateTime.now(),
      );
    }).toList();
  }

  @override
  Future<void> upsertPolishCard(NativePolishCard card) async {
    final db = await _ensureDb();
    if (db == null) {
      await _fallback!.upsertPolishCard(card);
      return;
    }
    await db.insert(
      'polish_cards',
      <String, Object?>{
        'id': card.id,
        'you_said': card.youSaid,
        'native_way': card.nativeWay,
        'why_better': card.whyBetter,
        'saved': card.saved ? 1 : 0,
        'created_at': card.createdAt.toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deletePolishCard(String id) async {
    final db = await _ensureDb();
    if (db == null) {
      await _fallback!.deletePolishCard(id);
      return;
    }
    await db.delete('polish_cards', where: 'id = ?', whereArgs: <Object>[id]);
  }

  @override
  Future<List<ConversationEpisode>> loadEpisodes() async {
    final db = await _ensureDb();
    if (db == null) return _fallback!.loadEpisodes();
    final rows = await db.query('episodes', orderBy: 'started_at DESC');
    return rows.map((row) {
      return ConversationEpisode(
        id: row['id'].toString(),
        title: row['title'].toString(),
        summary: row['summary'].toString(),
        moodTag: row['mood_tag'].toString(),
        startedAt: DateTime.tryParse(row['started_at'].toString()) ??
            DateTime.now(),
        durationSeconds: (row['duration_seconds'] as int?) ?? 0,
        turnCount: (row['turn_count'] as int?) ?? 0,
        memoriesExtractedCount: (row['memories_extracted_count'] as int?) ?? 0,
        polishCardsCount: (row['polish_cards_count'] as int?) ?? 0,
        pendingMemoryDigest: row['pending_memory_digest'] as String,
        limitedMemoryTurns: row['limited_memory_turns'] as int,
      );
    }).toList();
  }

  @override
  Future<void> upsertEpisode(ConversationEpisode episode) async {
    final db = await _ensureDb();
    if (db == null) {
      await _fallback!.upsertEpisode(episode);
      return;
    }
    await db.insert(
      'episodes',
      <String, Object?>{
        'id': episode.id,
        'title': episode.title,
        'summary': episode.summary,
        'mood_tag': episode.moodTag,
        'started_at': episode.startedAt.toIso8601String(),
        'duration_seconds': episode.durationSeconds,
        'turn_count': episode.turnCount,
        'memories_extracted_count': episode.memoriesExtractedCount,
        'polish_cards_count': episode.polishCardsCount,
        'pending_memory_digest': episode.pendingMemoryDigest,
        'limited_memory_turns': episode.limitedMemoryTurns,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteEpisode(String id) async {
    final db = await _ensureDb();
    if (db == null) {
      await _fallback!.deleteEpisode(id);
      return;
    }
    await db.delete('episodes', where: 'id = ?', whereArgs: <Object>[id]);
  }

  @override
  Future<void> confirmEpisodeMemory(ConversationEpisode expected, int saved, int limitedTurns) async {
    final db = await _ensureDb();
    if (db == null) return _fallback!.confirmEpisodeMemory(expected, saved, limitedTurns);
    await db.update('episodes', {
      'memories_extracted_count': saved, 'limited_memory_turns': limitedTurns, 'pending_memory_digest': '',
    }, where: 'id = ? AND pending_memory_digest = ?', whereArgs: [expected.id, expected.pendingMemoryDigest]);
  }

  @override
  Future<List<DailyProgress>> loadDailyProgress() async {
    final db = await _ensureDb();
    if (db == null) return _fallback!.loadDailyProgress();
    final rows = await db.query('daily_progress', orderBy: 'date_key ASC');
    return rows.map((row) {
      return DailyProgress(
        dateKey: row['date_key'].toString(),
        spokenSeconds: (row['spoken_seconds'] as int?) ?? 0,
        turnsCount: (row['turns_count'] as int?) ?? 0,
        floorMet: (row['floor_met'] as int? ?? 0) != 0,
        fullFlowMet: (row['full_flow_met'] as int? ?? 0) != 0,
      );
    }).toList();
  }

  @override
  Future<void> upsertDailyProgress(DailyProgress progress) async {
    final db = await _ensureDb();
    if (db == null) {
      await _fallback!.upsertDailyProgress(progress);
      return;
    }
    await db.insert(
      'daily_progress',
      <String, Object?>{
        'date_key': progress.dateKey,
        'spoken_seconds': progress.spokenSeconds,
        'turns_count': progress.turnsCount,
        'floor_met': progress.floorMet ? 1 : 0,
        'full_flow_met': progress.fullFlowMet ? 1 : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteDailyProgress(String dateKey) async {
    final db = await _ensureDb();
    if (db == null) {
      await _fallback!.deleteDailyProgress(dateKey);
      return;
    }
    await db.delete(
      'daily_progress',
      where: 'date_key = ?',
      whereArgs: <Object>[dateKey],
    );
  }

  @override
  Future<AppSettings> loadSettings() async {
    final db = await _ensureDb();
    if (db == null) return _fallback!.loadSettings();
    final raw = await _getKv(db, _kSettings);
    final secure = protectedSettings;
    if (secure != null) {
      final fallback = await _preferences.legacySettings();
      return secure.load(raw ?? fallback, () async {
        if (raw != null) await _deleteKv(db, _kSettings);
        if (fallback != null) await _preferences.removeLegacySettings();
      });
    }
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

  @override
  Future<void> saveSettings(AppSettings settings) async {
    final secure = protectedSettings;
    if (secure != null) return secure.save(settings);
    final db = await _ensureDb();
    if (db == null) {
      await _fallback!.saveSettings(settings);
      return;
    }
    await _setKv(db, _kSettings, jsonEncode(settings.toJson(includeApiKey: true)));
  }

  @override
  Future<String?> loadSessionResumptionHandle() async {
    final db = await _ensureDb();
    if (db == null) return _fallback!.loadSessionResumptionHandle();
    final value = await _getKv(db, _kResumptionHandle);
    return (value == null || value.isEmpty) ? null : value;
  }

  @override
  Future<void> saveSessionResumptionHandle(String? handle) async {
    final db = await _ensureDb();
    if (db == null) {
      await _fallback!.saveSessionResumptionHandle(handle);
      return;
    }
    if (handle == null || handle.isEmpty) {
      await _deleteKv(db, _kResumptionHandle);
    } else {
      await _setKv(db, _kResumptionHandle, handle);
    }
  }

  @override
  Future<void> clearAllEntities() async {
    final db = await _ensureDb();
    if (db == null) {
      await _fallback!.clearAllEntities();
      return;
    }
    await db.delete('memories');
    await db.delete('vocab');
    await db.delete('polish_cards');
    await db.delete('episodes');
    await db.delete('daily_progress');
    await _deleteKv(db, _kSeeded);
  }

  @override
  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
    await _fallback?.close();
  }
}
