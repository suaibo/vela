import 'dart:io';

import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vela/data/vela_licenses.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/screens/licenses_screen.dart';
import 'package:vela/screens/settings_screen.dart';
import 'package:vela/services/audio_engine.dart';
import 'package:vela/state/vela_controller.dart';
import 'package:vela/theme/vela_theme.dart';

class _NoopPlayer implements VelaPcmPlayer {
  @override
  Stream<double> get outputAmplitudeStream => const Stream<double>.empty();
  @override
  Future<void> dispose() async {}
  @override
  Future<void> enqueuePcm24k(Uint8List pcmBytes) async {}
  @override
  Future<void> flush() async {}
  @override
  Future<void> interrupt() async {}
  @override
  Future<void> unlock() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('kVelaAppVersion stays synchronized with pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*([^\s+#]+)',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull);
    expect(kVelaAppVersion, match!.group(1));
  });

  test(
    'bundled LICENSE and THIRD_PARTY_NOTICES.md contain required notices',
    () async {
      final notices = await loadBundledNotices();
      expect(notices.mitLicense, contains('MIT License'));
      expect(notices.mitLicense, contains('Copyright (c) 2026 suaibo'));

      expect(notices.thirdPartyNotices, contains('Three.js'));
      expect(notices.thirdPartyNotices, contains('Copyright 2010-2024 Three.js Authors'));
      expect(notices.thirdPartyNotices, contains('JetBrains Mono'));
      expect(notices.thirdPartyNotices, contains('Plus Jakarta Sans'));
      expect(
        notices.thirdPartyNotices,
        contains('SIL OPEN FONT LICENSE Version 1.1'),
      );
      expect(notices.thirdPartyNotices, contains('ECDICT'));
      expect(notices.thirdPartyNotices, contains('GeoNames'));
    },
  );

  test(
    'registerVelaThirdPartyLicenses exposes bundled assets in LicenseRegistry idempotently',
    () async {
      registerVelaThirdPartyLicenses();
      registerVelaThirdPartyLicenses();

      final entries = await LicenseRegistry.licenses.toList();
      expect(hasRegisteredLicensePackage(entries, 'Vela'), isTrue);
      expect(hasRegisteredLicensePackage(entries, 'Three.js'), isTrue);
      expect(hasRegisteredLicensePackage(entries, 'JetBrains Mono'), isTrue);
      expect(hasRegisteredLicensePackage(entries, 'Plus Jakarta Sans'), isTrue);
      expect(
        hasRegisteredLicensePackage(entries, 'Third-Party Notices'),
        isTrue,
      );

      final threeEntries = entries
          .where((e) => e.packages.contains('Three.js'))
          .toList();
      expect(threeEntries.length, 1);
      final threeText = threeEntries.single.paragraphs
          .map((p) => p.text)
          .join('\n');
      expect(threeText, contains('The MIT License'));
      expect(threeText, contains('three.js authors'));

      final jbEntries = entries
          .where((e) => e.packages.contains('JetBrains Mono'))
          .toList();
      expect(jbEntries.length, 1);
      final jbText = jbEntries.single.paragraphs.map((p) => p.text).join('\n');
      expect(jbText, contains('SIL OPEN FONT LICENSE Version 1.1'));
    },
  );

  testWidgets(
    'SettingsScreen opens About Vela and Open Source Licenses cleanly on portrait and landscape',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = VelaController(
        storage: InMemoryVelaStorage(),
        audioEngine: VelaAudioEngine(player: _NoopPlayer()),
      );
      addTearDown(controller.dispose);
      await controller.initialize();

      // Portrait 390x844
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpWidget(
        MaterialApp(
          theme: VelaTheme.dark(),
          home: Scaffold(body: SettingsScreen(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();

      final aboutRow = find.byKey(const ValueKey<String>('studio_row_about'));
      await tester.scrollUntilVisible(aboutRow, 160);
      expect(aboutRow, findsOneWidget);

      await tester.tap(aboutRow);
      await tester.pumpAndSettle();
      expect(find.text('关于 Vela'), findsWidgets);
      expect(find.text('v$kVelaAppVersion · MIT License'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('about_row_licenses')),
        findsOneWidget,
      );

      // Navigate into VelaLicensesScreen
      await tester.tap(find.byKey(const ValueKey<String>('about_row_licenses')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.byType(VelaLicensesScreen), findsOneWidget);

      final docText = tester.widget<SelectableText>(
        find.byKey(const ValueKey<String>('license_document_text')),
      );
      expect(docText.data, contains('SIL OPEN FONT LICENSE Version 1.1'));
      expect(docText.data, contains('Three.js'));

      // Switch to MIT license tab
      await tester.tap(find.byKey(const ValueKey<String>('license_tab_mit')));
      await tester.pumpAndSettle();
      final mitText = tester.widget<SelectableText>(
        find.byKey(const ValueKey<String>('license_document_text')),
      );
      expect(mitText.data, contains('Copyright (c) 2026 suaibo'));

      // Open Flutter LicensePage from VelaLicensesScreen
      await tester.tap(
        find.byKey(const ValueKey<String>('licenses_open_flutter_registry')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(LicensePage), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tear down LicensePage before testing landscape About Vela sheet
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      // Landscape 844x390 overflow check for About Vela sheet
      tester.view.physicalSize = const Size(844, 390);
      await tester.pumpWidget(
        MaterialApp(
          theme: VelaTheme.dark(),
          home: Scaffold(body: SettingsScreen(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(aboutRow, 160);
      await tester.tap(aboutRow);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('about_row_licenses')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
