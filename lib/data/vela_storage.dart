import 'vela_storage_base.dart';
import 'vela_storage_web.dart'
    if (dart.library.io) 'vela_storage_io.dart' as platform_storage;

export 'vela_seed_data.dart';
export 'vela_storage_base.dart';

/// Creates the optimal persistent [VelaStorage] implementation for the active
/// platform:
/// - Android / iOS: SQLite (`vela_memory.db`) via `sqflite`
/// - Web & Desktop: `SharedPreferences` JSON persistence (zero `dart:io` crash)
VelaStorage createPlatformVelaStorage() =>
    platform_storage.createPlatformStorage();
