import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/services/memory_backend.dart';

void main() {
  test(
    'Android network security config matches Dart kLoopbackHttpHosts exactly',
    () {
      final mainXmlFile = File(
        'android/app/src/main/res/xml/vela_network_security_config.xml',
      );
      expect(mainXmlFile.existsSync(), isTrue);

      // Debug build must inherit main's policy rather than overriding it.
      final debugXmlFile = File(
        'android/app/src/debug/res/xml/vela_network_security_config.xml',
      );
      expect(debugXmlFile.existsSync(), isFalse);

      final xml = mainXmlFile.readAsStringSync();
      expect(
        xml,
        contains('<base-config cleartextTrafficPermitted="false" />'),
      );
      expect(xml, contains('<domain-config cleartextTrafficPermitted="true">'));

      final domains = RegExp(
        r'<domain\s+includeSubdomains="false">([^<]+)</domain>',
      ).allMatches(xml).map((m) => m.group(1)!.trim()).toSet();

      expect(domains, equals(kLoopbackHttpHosts));
      expect(domains, containsAll(<String>['127.0.0.1', 'localhost', '::1']));
    },
  );

  test(
    'Dart loopback rules reject remote cleartext HTTP and allow IPv4/IPv6 loopback',
    () {
      expect(
        () => MemoryBackend.serviceOrigin('http://example.com:56441'),
        throwsFormatException,
      );
      expect(
        () => const AppSettings(
          customHost: 'example.com:8080',
          useTls: false,
        ).geminiOrigin(),
        throwsFormatException,
      );

      for (final raw in <String>[
        'http://127.0.0.1:56441',
        'http://localhost:56441',
        'http://[::1]:56441',
      ]) {
        expect(MemoryBackend.serviceOrigin(raw), raw);
      }
      for (final host in <String>[
        '127.0.0.1:9000',
        'localhost:9000',
        '[::1]:9000',
      ]) {
        final origin = AppSettings(
          customHost: host,
          useTls: false,
        ).geminiOrigin();
        expect(origin.scheme, 'http');
        expect(kLoopbackHttpHosts.contains(origin.host), isTrue);
      }
    },
  );

  test(
    'MemoryBackend connects over real IPv4 and IPv6 loopback HTTP endpoints',
    () async {
      Future<void> verifyLoopback(InternetAddress addr, String urlHost) async {
        HttpServer server;
        try {
          server = await HttpServer.bind(addr, 0);
        } on SocketException {
          if (addr.type == InternetAddressType.IPv6) {
            return; // Host OS has IPv6 loopback disabled.
          }
          rethrow;
        }
        addTearDown(() => server.close(force: true));

        server.listen((req) async {
          expect(req.uri.path, '/v1/ready');
          expect(req.headers.value('authorization'), 'Bearer loopback-token');
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode(<String, bool>{
                'database': true,
                'extraction': true,
                'embedding': true,
              }),
            );
          await req.response.close();
        });

        final backend = MemoryBackend(
          baseUrl: 'http://$urlHost:${server.port}',
          token: 'loopback-token',
        );
        await backend.checkConnection();
      }

      await verifyLoopback(InternetAddress.loopbackIPv4, '127.0.0.1');
      await verifyLoopback(InternetAddress.loopbackIPv6, '[::1]');
    },
  );
}
