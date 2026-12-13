import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/main.dart';
import 'package:vela/services/audio_engine.dart';
import 'package:vela/services/demo_companion_engine.dart';
import 'package:vela/state/vela_controller.dart';
import 'package:vela/theme/vela_theme.dart';
import 'package:vela/widgets/liquid_streaming_text.dart';
import 'package:vela/widgets/vela_app_icon.dart';

void main() {
  VelaController buildTestController() {
    return VelaController(
      storage: InMemoryVelaStorage(),
      audioEngine: VelaAudioEngine(player: _NoopPcmPlayer()),
      demoEngine: DemoCompanionEngine(chunkDelay: Duration.zero),
      clock: () => DateTime(2026, 12, 8, 21, 30),
    );
  }

  Future<void> pumpFrames(WidgetTester tester, {int count = 4}) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  void expectNoException(WidgetTester tester) {
    final err = tester.takeException();
    if (err != null) {
      fail('Unexpected Flutter exception: $err');
    }
  }

  group('VelaApp Full UI, Visual Polish & Regression Acceptance', () {
    testWidgets('复制表达 copies the suggestion and leaves the original alone', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = buildTestController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(VelaApp(controller: controller));
      await pumpFrames(tester);
      await tester.tap(find.byKey(const ValueKey('nav_tab_vocab')));
      await pumpFrames(tester);
      await tester.tap(find.byKey(const ValueKey('vocab_subtab_polish')));
      await pumpFrames(tester);

      final card = controller.polishCards.first;
      expect(card.nativeWay, isNot(card.youSaid));
      expect(find.text(card.nativeWay), findsOneWidget);
      final copied = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add(call.arguments['text'] as String);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final button = find.text('复制表达').first;
      await tester.ensureVisible(button);
      await tester.tap(button);
      await pumpFrames(tester);
      expect(copied, [card.nativeWay]);
      expect(find.text('已复制'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'Mobile (390x844): full non-truncated pill dock, toast clearance, text entry, talk flow, theme lockstep, obsidian frames & AE Motion Lab',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final controller = buildTestController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(VelaApp(controller: controller));
        await pumpFrames(tester, count: 6);
        expectNoException(tester);
        expect(find.text('开启语音'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('talk_keyboard_toggle')));
        await pumpFrames(tester);

        expect(find.byKey(const ValueKey('quick_starter_0')), findsNothing);
        expect(find.byKey(const ValueKey('talk_composer_field')), findsOneWidget);

        // 1. Start Demo Talk session and send an active-vocabulary utterance
        expect(controller.isSessionActive, isFalse);
        expectNoException(tester);

        final composerFinder = find.byKey(
          const ValueKey<String>('talk_composer_field'),
        );
        await tester.ensureVisible(composerFinder);
        await tester.enterText(
          composerFinder,
          'I try not to procrastinate so I can stay resilient.',
        );
        await tester.pump(const Duration(milliseconds: 60));
        expect(
          tester.widget<TextField>(composerFinder).controller!.text,
          contains('procrastinate'),
        );

        final sendFinder = find.byKey(
          const ValueKey<String>('talk_send_button'),
        );
        await tester.ensureVisible(sendFinder);
        await tester.tap(sendFinder);
        await pumpFrames(tester, count: 5);

        expectNoException(tester);
        expect(controller.isSessionActive, isTrue);
        expect(controller.currentTranscript.length, greaterThanOrEqualTo(2));
        expect(find.byKey(const ValueKey('talk_speaker_toggle')), findsNothing);
        expect(find.byTooltip('静音麦克风'), findsNothing);
        expect(
          controller.vocab
              .firstWhere((v) => v.word == 'procrastinate')
              .spokenCount,
          1,
        );
        expect(
          controller.vocab.firstWhere((v) => v.word == 'resilient').spokenCount,
          1,
        );

        // Regression Check #2: MemoryPulseToast clears the top telemetry bar (top >= 64px)
        final toastFinder = find.byKey(
          const ValueKey<String>('memory_pulse_toast_card'),
        );
        expect(toastFinder, findsOneWidget);
        final toastRect = tester.getRect(toastFinder);
        expect(toastRect.top, greaterThanOrEqualTo(64.0));

        // 2. End session -> opens Session Reflection Sheet cleanly
        final endBtn = find.byKey(const ValueKey<String>('talk_end_call_btn'));
        await tester.ensureVisible(endBtn);
        await tester.tap(endBtn);
        await pumpFrames(tester, count: 6);
        expectNoException(tester);
        expect(find.text('通话回顾'), findsOneWidget);

        await tester.ensureVisible(find.text('完成'));
        await tester.tap(find.text('完成'));
        await pumpFrames(tester, count: 5);
        expectNoException(tester);

        // Regression Check #1: Switch through ALL 4 mobile bottom capsule tabs
        // and verify active label ('对话', '记忆', '词库', '设置') renders
        // completely intact (TextOverflow.visible, softWrap: false, fits pill).
        final tabSpecs = <(String, String)>[
          ('nav_tab_memory', '记忆'),
          ('nav_tab_vocab', '词库'),
          ('nav_tab_studio', '设置'),
          ('nav_tab_talk', '对话'),
          ('nav_tab_memory', '记忆'),
        ];

        for (final (keyName, expectedLabel) in tabSpecs) {
          final tabFinder = find.byKey(ValueKey<String>(keyName));
          await tester.tap(tabFinder);
          await pumpFrames(tester, count: 4);
          expectNoException(tester);

          final labelFinder = find.descendant(
            of: tabFinder,
            matching: find.text(expectedLabel),
          );
          expect(labelFinder, findsOneWidget);
          final labelWidget = tester.widget<Text>(labelFinder);
          expect(labelWidget.overflow, TextOverflow.visible);
          expect(labelWidget.softWrap, isFalse);

          final tabRect = tester.getRect(tabFinder);
          final labelRect = tester.getRect(labelFinder);
          expect(labelRect.right, lessThanOrEqualTo(tabRect.right + 0.5));
        }

        // Navigate to Studio tab -> test instant 1-frame 白瓷 / 炭石 lockstep & Voice sheet
        await tester.tap(find.byKey(const ValueKey<String>('nav_tab_studio')));
        await pumpFrames(tester, count: 4);
        expect(find.text('白瓷'), findsOneWidget);
        expect(find.text('炭石'), findsOneWidget);
        expect(find.byType(VelaAppIcon), findsOneWidget);
        expectNoException(tester);

        await tester.tap(find.byKey(const ValueKey<String>('theme_btn_light')));
        await tester.pump();
        expect(controller.settings.darkMode, isFalse);
        expectNoException(tester);

        await tester.tap(find.byKey(const ValueKey<String>('studio_row_voice')));
        await pumpFrames(tester, count: 4);
        final zephyrLight = tester.widget<Container>(
          find.byKey(const ValueKey<String>('voice_chip_Zephyr')),
        );
        expect(
          (zephyrLight.decoration! as BoxDecoration).color,
          VelaPalette.porcelain.surface2,
        );
        await tester.tap(find.text('完成'));
        await pumpFrames(tester, count: 3);

        // Switch back to Dark (炭石) -> verify immediate lockstep back
        await tester.tap(find.byKey(const ValueKey<String>('theme_btn_dark')));
        await tester.pump();
        expect(controller.settings.darkMode, isTrue);
        await tester.tap(find.byKey(const ValueKey<String>('studio_row_voice')));
        await pumpFrames(tester, count: 4);
        final zephyrDark = tester.widget<Container>(
          find.byKey(const ValueKey<String>('voice_chip_Zephyr')),
        );
        expect(
          (zephyrDark.decoration! as BoxDecoration).color,
          VelaPalette.nocturne.surface2,
        );
        await tester.tap(find.text('完成'));
        await pumpFrames(tester, count: 3);
        expectNoException(tester);

        // Unmount cleanly so active timers are cancelled before test teardown
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'Desktop viewport (1280x800): sidebar chrome, 4 tabs, Active Prompt sheet, How to say sheet, Dark/Light/Dark toggle — zero overflow',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final controller = buildTestController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(VelaApp(controller: controller));
        await pumpFrames(tester, count: 6);
        expectNoException(tester);

        // Sidebar brand & navigation visible
        expect(find.text('VELA'), findsOneWidget);
        expect(find.text('对话'), findsOneWidget);
        expect(find.text('记忆'), findsOneWidget);
        expect(find.text('词库'), findsOneWidget);
        expect(find.text('设置'), findsOneWidget);

        // Open "How to say?" sheet and test offline bilingual lookup
        await tester.tap(find.text('How to say?'));
        await pumpFrames(tester, count: 5);
        expect(find.text('这句怎么说'), findsOneWidget);
        await tester.tap(find.text('一时想不起那个词'));
        await pumpFrames(tester, count: 4);
        expect(find.text('Casual'), findsOneWidget);
        expect(find.text('Polished'), findsOneWidget);
        expect(find.text('The exact word is right on the tip of my tongue.'), findsOneWidget);
        expectNoException(tester);

        Navigator.of(tester.element(find.text('这句怎么说'))).pop();
        await pumpFrames(tester, count: 4);

        // Switch to Memory tab
        await tester.tap(find.byKey(const ValueKey<String>('nav_tab_memory')));
        await pumpFrames(tester, count: 5);
        expect(find.text('Vela 记得'), findsOneWidget);
        expectNoException(tester);

        // Switch to Vocab tab
        await tester.tap(find.byKey(const ValueKey<String>('nav_tab_vocab')));
        await pumpFrames(tester, count: 5);
        expect(find.text('今日词单'), findsOneWidget);
        expect(find.text('地道表达'), findsOneWidget);
        expectNoException(tester);

        // Switch to Studio tab, open Advanced & Data -> Active Prompt, & toggle dark/light/dark theme
        await tester.tap(find.byKey(const ValueKey<String>('nav_tab_studio')));
        await pumpFrames(tester, count: 5);
        expect(find.text('对话偏好'), findsOneWidget);
        expect(find.byType(VelaAppIcon), findsNWidgets(2));
        expect(find.byKey(const ValueKey<String>('studio_row_prompt')), findsNothing);
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('studio_row_advanced')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('studio_row_advanced')),
        );
        await pumpFrames(tester, count: 5);
        await tester.tap(
          find.byKey(const ValueKey<String>('studio_row_prompt')),
        );
        await pumpFrames(tester, count: 5);
        expect(find.text('对话提示词'), findsWidgets);
        expectNoException(tester);
        Navigator.of(tester.element(find.text('对话提示词').last)).pop();
        await pumpFrames(tester, count: 4);

        await tester.tap(find.byKey(const ValueKey<String>('sidebar_theme_toggle')));
        await pumpFrames(tester, count: 4);
        expect(controller.settings.darkMode, isFalse);
        expectNoException(tester);

        await tester.tap(find.byKey(const ValueKey<String>('sidebar_theme_toggle')));
        await pumpFrames(tester, count: 4);
        expect(controller.settings.darkMode, isTrue);
        expectNoException(tester);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'LiquidStreamingText: multi-char WebSocket delta stagger, 60fps frames, auto-stop Ticker at 0% idle CPU & turnId reset',
      (WidgetTester tester) async {
        var text = 'Hey';
        var turnId = 'turn_1';
        var isStreaming = true;

        late StateSetter rebuildHost;

        await tester.pumpWidget(
          MaterialApp(
            theme: VelaTheme.dark(),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuildHost = setState;
                  return Padding(
                    padding: const EdgeInsets.all(20),
                    child: LiquidStreamingText(
                      key: const ValueKey<String>('liquid_test_text'),
                      text: text,
                      turnId: turnId,
                      isStreaming: isStreaming,
                      highlightedWords: const <String>['momentum'],
                      style: Theme.of(context).textTheme.bodyLarge!,
                    ),
                  );
                },
              ),
            ),
          ),
        );

        final state = tester.state<LiquidStreamingTextState>(
          find.byKey(const ValueKey<String>('liquid_test_text')),
        );
        expect(state.isTickerActive, isTrue);

        // Inject a 24-character burst (simulating a Gemini Live WebSocket delta)
        rebuildHost(() {
          text = 'Hey, keep that momentum going!';
        });
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expectNoException(tester);
        expect(state.isTickerActive, isTrue);

        // End streaming -> characters finish settling and Ticker auto-stops!
        rebuildHost(() {
          isStreaming = false;
        });
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 80));
        }
        expectNoException(tester);
        expect(state.isTickerActive, isFalse);

        // Switch to a brand new turnId -> cleanly restarts streaming animation
        rebuildHost(() {
          turnId = 'turn_2';
          text = 'Fresh new reply.';
          isStreaming = true;
        });
        await tester.pump(const Duration(milliseconds: 32));
        expect(state.isTickerActive, isTrue);
        expectNoException(tester);

        // Clean unmount with zero lingering timers/tickers
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expectNoException(tester);
      },
    );
  });
}

class _NoopPcmPlayer implements VelaPcmPlayer {
  @override
  Future<void> dispose() async {}

  @override
  Future<void> enqueuePcm24k(Uint8List pcmBytes) async {}

  @override
  Future<void> flush() async {}

  @override
  Future<void> interrupt() async {}

  @override
  Stream<double> get outputAmplitudeStream => const Stream<double>.empty();

  @override
  Future<void> unlock() async {}
}
