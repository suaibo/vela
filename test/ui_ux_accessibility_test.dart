import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lottie/lottie.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/main.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/screens/talk_screen.dart';
import 'package:vela/services/audio_engine.dart';
import 'package:vela/services/gemini_live_service.dart';
import 'package:vela/services/memory_backend.dart';
import 'package:vela/state/vela_controller.dart';
import 'package:vela/theme/vela_theme.dart';
import 'package:vela/widgets/tactile_button.dart';
import 'package:vela/widgets/vela_lottie_orb.dart';
import 'package:vela/widgets/vocab_review_sheet.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _SilentPlayer implements VelaPcmPlayer {
  @override
  Future<void> dispose() async {}
  @override
  Future<void> enqueuePcm24k(dynamic data) async {}
  @override
  Future<void> flush() async {}
  @override
  Future<void> interrupt() async {}
  @override
  Future<void> unlock() async {}
  @override
  Stream<double> get outputAmplitudeStream => const Stream.empty();
}

class _InstantWebSocketChannel implements WebSocketChannel {
  @override
  Future<void> get ready => Future<void>.value();
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;
  @override
  Stream<dynamic> get stream => const Stream<dynamic>.empty();
  @override
  WebSocketSink get sink => _NullSink();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NullSink implements WebSocketSink {
  @override
  void add(dynamic data) {}
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future<dynamic> addStream(Stream<dynamic> stream) async {}
  @override
  Future<dynamic> close([int? closeCode, String? closeReason]) async {}
  @override
  Future<dynamic> get done => Future<void>.value();
}

double _contrastRatio(Color fg, Color bg) {
  final l1 = fg.computeLuminance();
  final l2 = bg.computeLuminance();
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  group('WCAG AA Contrast Parity (Dark & Light)', () {
    for (final entry in {
      'Nocturne Dark': VelaPalette.nocturne,
      'Porcelain Light': VelaPalette.porcelain,
    }.entries) {
      test('${entry.key} meets >= 4.5:1 for primary, secondary, and muted inks on surface1 & surface2', () {
        final p = entry.value;
        for (final surface in [p.canvas, p.surface1, p.surface2]) {
          expect(
            _contrastRatio(p.inkPrimary, surface),
            greaterThanOrEqualTo(4.5),
            reason: '${entry.key} inkPrimary contrast failed',
          );
          expect(
            _contrastRatio(p.inkSecondary, surface),
            greaterThanOrEqualTo(4.5),
            reason: '${entry.key} inkSecondary contrast failed',
          );
          expect(
            _contrastRatio(p.inkMuted, surface),
            greaterThanOrEqualTo(4.5),
            reason: '${entry.key} inkMuted contrast failed',
          );
        }
        expect(
          _contrastRatio(Colors.white, p.dangerFill),
          greaterThanOrEqualTo(4.5),
          reason: '${entry.key} white-on-dangerFill contrast failed',
        );
        if (!p.isDark) {
          for (final surface in [p.surface1, p.surface2]) {
            expect(
              _contrastRatio(p.cyan, surface),
              greaterThanOrEqualTo(4.5),
              reason: 'Porcelain Light cyan contrast failed',
            );
            expect(
              _contrastRatio(p.jade, surface),
              greaterThanOrEqualTo(4.5),
              reason: 'Porcelain Light jade contrast failed',
            );
            expect(
              _contrastRatio(p.vermilion, surface),
              greaterThanOrEqualTo(4.5),
              reason: 'Porcelain Light vermilion contrast failed',
            );
          }
        }
      });
    }
  });

  group('Touch Targets, Keyboard Focus & Reduced Motion', () {
    testWidgets('VelaIconButton enforces minimum 44x44 touch target for compact visual icons', (
      WidgetTester tester,
    ) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: VelaTheme.dark(),
          home: Scaffold(
            body: Center(
              child: VelaIconButton(
                key: const ValueKey<String>('compact_icon'),
                icon: PhosphorIconsRegular.x,
                tooltip: 'Close',
                size: 34,
                onPressed: () => tapped = true,
              ),
            ),
          ),
        ),
      );

      final rect = tester.getRect(find.byKey(const ValueKey<String>('compact_icon')));
      expect(rect.width, greaterThanOrEqualTo(44.0));
      expect(rect.height, greaterThanOrEqualTo(44.0));

      await tester.tap(find.byKey(const ValueKey<String>('compact_icon')));
      expect(tapped, isTrue);
    });

    testWidgets('TactilePress activates via keyboard Enter when focused', (
      WidgetTester tester,
    ) async {
      var count = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: VelaTheme.dark(),
          home: Scaffold(
            body: Center(
              child: TactilePress(
                semanticLabel: 'Action item',
                onTap: () => count++,
                child: const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Trigger'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(count, 1);
    });

    testWidgets('VelaSafeLottie pauses animation when disableAnimations is enabled', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            theme: VelaTheme.dark(),
            home: const Scaffold(
              body: Center(
                child: VelaSafeLottie(
                  assetPath: VelaAnimations.orbIdle,
                  width: 80,
                  height: 80,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final lottie = tester.widget<Lottie>(find.byType(Lottie));
      expect(lottie.animate, isFalse);
      expect(lottie.repeat, isFalse);
    });

    testWidgets('VelaLottieOrb renders all 6 states cleanly in normal and reduced motion', (
      WidgetTester tester,
    ) async {
      for (final reduce in [false, true]) {
        for (final orbState in OrbState.values) {
          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(disableAnimations: reduce),
              child: MaterialApp(
                theme: VelaTheme.dark(),
                home: Scaffold(
                  body: Center(
                    child: VelaLottieOrb(
                      state: orbState,
                      amplitude: 0.42,
                      size: 180,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 60));
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('TalkScreen opens directly to Live or text without a topic picker', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = VelaController(
        storage: InMemoryVelaStorage(),
        audioEngine: VelaAudioEngine(player: _SilentPlayer()),
        liveService: GeminiLiveService(
          channelFactory: (_) => _InstantWebSocketChannel(),
        ),
      );
      await controller.initialize();
      await controller.updateSettings(
        controller.settings.copyWith(
          apiKey: 'local-test',
          preferDemoMode: false,
          enableSessionResumption: false,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: VelaTheme.dark(),
          home: Scaffold(body: TalkScreen(controller: controller)),
        ),
      );
      await tester.pump(const Duration(milliseconds: 80));

      expect(find.text('开始说话'), findsOneWidget);
      expect(find.byKey(const ValueKey('talk_scenario_strip')), findsNothing);
      expect(find.textContaining('exam'), findsNothing);

      // A Live call and its text mode use the same session.
      await controller.startSession(voiceEnabled: false, playGreeting: false);
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.byKey(const ValueKey<String>('talk_scenario_strip')), findsNothing);

      await controller.setTextInputMode(true);
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.byKey(const ValueKey('talk_scenario_strip')), findsNothing);
      expect(find.byKey(const ValueKey('quick_starter_0')), findsNothing);
      expect(find.byKey(const ValueKey('talk_composer_field')), findsOneWidget);
      expect(controller.isSessionActive, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets(
      'HomeShell shows pending borrowed badge on desktop/mobile and stays overflow-free on 375px portrait & landscape',
      (WidgetTester tester) async {
        http.Response jsonResp(Object body) => http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );

        final client = MockClient((req) async {
          if (req.method == 'GET' && req.url.path == '/v1/vocab/targets') {
            return jsonResp({'items': [], 'next_offset': null});
          }
          if (req.method == 'GET' && req.url.path == '/v1/vocab/borrowed') {
            return jsonResp({
              'items': [
                {
                  'id': 'offer-nav-1',
                  'session_id': 'sess-1',
                  'offered_at': '2026-12-10T08:00:00+00:00',
                  'fragment': 'stay on track',
                  'term': 'stay on track',
                  'saved': false,
                  'role': 'assistant',
                },
              ],
            });
          }
          if (req.method == 'GET' && req.url.path == '/v1/vocab/review') {
            return jsonResp({'items': []});
          }
          if (req.method == 'GET' && req.url.path == '/v1/facts') {
            return jsonResp({'items': [], 'next_cursor': null});
          }
          return http.Response('', 404);
        });

        final controller = VelaController(
          storage: InMemoryVelaStorage(),
          audioEngine: VelaAudioEngine(player: _SilentPlayer()),
          memoryBackend: MemoryBackend(
            baseUrl: 'http://127.0.0.1:8787',
            token: 'test-token',
            client: client,
          ),
        );
        await controller.initialize();
        await controller.updateSettings(
          controller.settings.copyWith(apiKey: 'synthetic', preferDemoMode: false),
        );
        await controller.refreshPendingBorrowed();

        // 1. Small phone portrait (375x812)
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(VelaApp(controller: controller));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 60));
        }
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey<String>('nav_vocab_dot')), findsOneWidget);

        // 2. Mobile landscape (844x390 -> desktop rail breakpoint)
        tester.view.physicalSize = const Size(844, 390);
        await tester.pumpWidget(VelaApp(controller: controller));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 60));
        }
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey<String>('sidebar_vocab_badge')),
          findsOneWidget,
        );

        // 3. Empty review sheet renders AE emptyOrbit asset cleanly
        await tester.pumpWidget(
          MaterialApp(
            theme: VelaTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () =>
                      showVocabReviewSheet(context, controller: controller),
                  child: const Text('Open Review'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Review'));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 60));
        }
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey<String>('review_empty_ae_orbit')),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
        await tester.pump();
      },
    );

    testWidgets(
      'All 4 tabs satisfy labeledTapTargetGuideline and render cleanly at 1.5x text scale',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final controller = VelaController(
          storage: InMemoryVelaStorage(),
          audioEngine: VelaAudioEngine(player: _SilentPlayer()),
        );
        await controller.initialize();

        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                textScaler: TextScaler.linear(1.5),
              ),
              child: VelaApp(controller: controller),
            ),
          );
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 60));
          }
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

          for (final key in const [
            'nav_tab_memory',
            'nav_tab_vocab',
            'nav_tab_studio',
          ]) {
            await tester.tap(find.byKey(ValueKey<String>(key)));
            for (var i = 0; i < 5; i++) {
              await tester.pump(const Duration(milliseconds: 60));
            }
            final err = tester.takeException();
            expect(err, isNull, reason: 'tab=$key failed: $err');
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          }
        } finally {
          handle.dispose();
        }

        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
        await tester.pump();
      },
    );
  });
}
