import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage_windows/flutter_secure_storage_windows.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:vela/data/personal_service_credentials.dart';
import 'package:vela/data/vela_storage.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
