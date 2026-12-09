import 'dart:convert';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// One protected entry keeps an endpoint and its bearer token together.
class PersonalServiceCredentials {
  const PersonalServiceCredentials();

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(storageNamespace: 'vela_personal'),
  );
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
