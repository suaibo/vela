import 'dart:convert';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/vela_models.dart';

const _storage = FlutterSecureStorage(
  aOptions: AndroidOptions(storageNamespace: 'vela_personal'),
);

/// One protected entry keeps an endpoint and its bearer token together.
class PersonalServiceCredentials {
  const PersonalServiceCredentials();

  static const _key = 'vela_personal_service_v1';

  Future<({String url, String token})?> read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return null;
    final data = jsonDecode(raw) as Map<String, dynamic>;
    return (url: data['url'] as String, token: data['token'] as String);
  }

  Future<void> write(String url, String token) => _storage.write(
    key: _key,
    value: jsonEncode({'url': url, 'token': token}),
  );

  Future<void> clear() {
    // An explicitly disconnected debug build must not revive its bundled
    // development credentials on the next launch.
    if (kDebugMode && const String.fromEnvironment('VELA_MEMORY_TOKEN').isNotEmpty) {
      return write('', '');
    }
    return _storage.delete(key: _key);
  }
}

/// Migrate the whole connection configuration so the key always reopens
/// with the host and TLS mode the user saved alongside it.
class ProtectedAppSettings {
  const ProtectedAppSettings();

  static const _key = 'vela_app_settings_v1';

  Future<AppSettings?> read() async {
    final raw = await _storage.read(key: _key);
    return raw == null ? null : _decode(raw);
  }

  Future<void> save(AppSettings settings) => _storage.write(
    key: _key,
    value: jsonEncode(settings.toJson(includeApiKey: true)),
  );

  Future<AppSettings> load(String? legacy, Future<void> Function() clearLegacy) async {
    final current = await read();
    if (legacy == null) return current ?? const AppSettings();
    final settings = current ?? _decodeLegacy(legacy);
    if (current == null) await save(settings);
    await clearLegacy();
    return settings;
  }

  static AppSettings _decode(String raw) =>
      AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);

  static AppSettings _decodeLegacy(String raw) {
    try {
      final data = jsonDecode(raw);
      if (data is Map<String, dynamic>) return AppSettings.fromJson(data);
    } on FormatException {
      // The old stores treated malformed JSON as default settings.
    }
    return const AppSettings();
  }
}
