import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage_windows/flutter_secure_storage_windows.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vela/data/personal_service_credentials.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/services/memory_backend.dart';
import 'package:vela/state/vela_controller.dart';

class _TestDirectory extends PathProviderPlatform {
  _TestDirectory(this.path);
  final String path;
  @override
  Future<String> getApplicationSupportPath() async => path;
}

class _LocalHttp extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = (_) => 'DIRECT';
}

class _InterruptedVault extends ProtectedAppSettings {
  AppSettings? stored;
  bool locked = false;
  bool writeFails = false;

  @override
  Future<AppSettings?> read() async {
    if (locked) throw StateError('locked');
    return stored;
  }

  @override
  Future<void> save(AppSettings value) async {
    if (locked || writeFails) throw StateError('write failed');
    stored = value;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an interrupted migration retries cleanup and a cleared key wins over an old copy', () async {
    final vault = _InterruptedVault()..writeFails = true;
    final old = jsonEncode({'apiKey': 'old-fixture', 'customHost': 'old.example'});
    var cleared = false;
    Future<void> clear() async { cleared = true; }
    await expectLater(vault.load(old, clear), throwsStateError);
    expect(cleared, isFalse);
    vault.writeFails = false;
    await expectLater(vault.load(old, () async => throw StateError('cleanup interrupted')), throwsStateError);
    expect(vault.stored?.apiKey, 'old-fixture');
    await vault.save(vault.stored!.copyWith(apiKey: '', customHost: 'new.example'));
    final recovered = await vault.load(old, clear);
    expect(cleared, isTrue);
    expect(recovered.apiKey, isEmpty);
    expect(recovered.customHost, 'new.example');
    expect(recovered.toJson(), isNot(contains('apiKey')));
  });

  test('a locked store starts offline and prevents an edit overwriting existing credentials', () async {
    SharedPreferences.setMockInitialValues({});
    final vault = _InterruptedVault()
      ..stored = const AppSettings(apiKey: 'fixture-existing')
      ..locked = true;
    final c = VelaController(storage: SharedPreferencesVelaStorage(protectedSettings: vault));
    addTearDown(c.dispose);
    await c.initialize();
    expect(c.isInitialized, isTrue);
    expect(c.settings.apiKey, isEmpty);
    expect(c.settingsError, isNotNull);
    expect(await c.updateSettings(c.settings.copyWith(darkMode: false)), isFalse);
    expect(vault.stored?.apiKey, 'fixture-existing');
  });

  test('Windows migrates the old Gemini key to DPAPI and reopens the saved host, then clears it', () async {
    final dir = await Directory.systemTemp.createTemp('vela-gemini-dpapi-');
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestDirectory(dir.path);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    FlutterSecureStorageWindows.registerWith();
    addTearDown(() async {
      debugDefaultTargetPlatformOverride = null;
      PathProviderPlatform.instance = previous;
      await dir.delete(recursive: true);
    });
    const key = 'synthetic-gemini-migration-canary';
    const ordinary = 'vela_settings_v1';
    SharedPreferences.setMockInitialValues({
      ordinary: jsonEncode({'apiKey': key, 'customHost': 'fixture.invalid', 'darkMode': false}),
    });
    final prefs = await SharedPreferences.getInstance();
    SharedPreferencesVelaStorage open() => SharedPreferencesVelaStorage(
      preferences: prefs, protectedSettings: const ProtectedAppSettings(),
    );
    final migrated = await open().loadSettings();
    expect(migrated.apiKey, key);
    expect(migrated.customHost, 'fixture.invalid');
    expect(migrated.darkMode, isFalse);
    expect(migrated.preferDemoMode, isFalse);
    expect(prefs.containsKey(ordinary), isFalse);
    expect(jsonEncode(migrated.toJson()), isNot(contains(key)));
    final file = (await dir.list().where((f) => f is File).toList()).single as File;
    expect(latin1.decode(await file.readAsBytes()), isNot(contains(key)));
    expect(await open().loadSettings(), migrated);
    await open().saveSettings(migrated.copyWith(apiKey: ''));
    expect((await open().loadSettings()).apiKey, isEmpty);
    expect(prefs.containsKey(ordinary), isFalse);
  }, skip: !Platform.isWindows);

  test('personal service accepts only an HTTPS origin or loopback HTTP', () {
    expect(MemoryBackend.serviceOrigin(' https://device.example/ '), 'https://device.example');
    expect(MemoryBackend.serviceOrigin('http://[::1]:8888'), 'http://[::1]:8888');
    for (final value in ['http://device.example', 'https://a@device.example',
      'https://device.example/?token=x', 'https://device.example/path', 'https://device.example/#detail']) {
      expect(() => MemoryBackend.serviceOrigin(value), throwsFormatException);
    }
  });

  test('Windows secure credentials survive restart, rotation, rejection and removal', () async {
    final dir = await Directory.systemTemp.createTemp('vela-credential-test-');
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestDirectory(dir.path);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    FlutterSecureStorageWindows.registerWith();
    addTearDown(() async {
      debugDefaultTargetPlatformOverride = null;
      PathProviderPlatform.instance = previous;
      await dir.delete(recursive: true);
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final url = 'http://127.0.0.1:${server.port}';
      var valid = 'personal-test-before-rotation';
      var reads = 0;
      server.listen((request) async {
        if (request.headers.value(HttpHeaders.authorizationHeader) != 'Bearer $valid') {
          request.response.statusCode = 401;
        } else if (request.uri.path == '/v1/ready') {
          request.response.write('{"database":true,"extraction":true,"embedding":true}');
        } else if (request.uri.path == '/v1/vocab/targets') {
          reads++;
          request.response.write('{"items":[],"next":null}');
        } else {
          request.response.statusCode = 404;
        }
        await request.response.close();
      });
      const secure = PersonalServiceCredentials();
      Future<VelaController> open() async {
        final local = InMemoryVelaStorage();
        final c = VelaController(storage: local, personalCredentials: secure);
        await c.initialize();
        await c.updateSettings(c.settings.copyWith(apiKey: 'mock-google', preferDemoMode: false));
        return c;
      }
      final first = await open();
      expect(first.personalServiceUrl, isEmpty);
      await first.configurePersonalService(url: url, token: valid);
      expect(reads, 1);
      final encrypted = (await dir.list().where((f) => f is File).toList()).single as File;
      expect(latin1.decode(await encrypted.readAsBytes()), isNot(contains(valid)));
      first.dispose();

      final second = await open();
      expect(second.personalServiceUrl, url);
      expect(reads, 2);
      await expectLater(second.configurePersonalService(url: url, token: 'wrong'), throwsStateError);
      expect((await secure.read())?.token, valid);
      valid = 'personal-test-after-rotation';
      await second.configurePersonalService(url: url, token: valid);
      expect((await secure.read())?.token, valid);
      second.dispose();

      final third = await open();
      expect(reads, 4);
      await third.configurePersonalService();
      expect(third.personalServiceUrl, isEmpty);
      expect(await secure.read(), isNull);
      third.dispose();
      final fourth = await open();
      expect(fourth.personalServiceUrl, isEmpty);
      expect(reads, 4);
      fourth.dispose();
    }, _LocalHttp());
  }, skip: !Platform.isWindows);
}
