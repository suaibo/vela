import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/main.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/screens/memory_screen.dart';
import 'package:vela/screens/settings_screen.dart';
import 'package:vela/screens/talk_screen.dart';
import 'package:vela/screens/vocab_screen.dart';
import 'package:vela/services/audio_engine.dart';
import 'package:vela/services/demo_companion_engine.dart';
import 'package:vela/state/vela_controller.dart';
import 'package:vela/theme/vela_theme.dart';
import 'package:vela/widgets/vela_sailboat_stage.dart';

void main() {
  VelaController buildController() {
    return VelaController(
      storage: InMemoryVelaStorage(),
      audioEngine: VelaAudioEngine(player: _SilentPcmPlayer()),
      demoEngine: DemoCompanionEngine(chunkDelay: Duration.zero),
      clock: () => DateTime(2026, 12, 10, 21, 30),
    );
  }

  Future<void> pumpFrames(WidgetTester tester, {int count = 5}) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  testWidgets('switching tabs preserves mounted pages without rebuilding all four', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = buildController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(VelaApp(controller: controller));
    await pumpFrames(tester);
    const pages = [TalkScreen, MemoryScreen, VocabScreen, SettingsScreen];
    final states = [
      for (final type in pages) tester.state(find.byType(type, skipOffstage: false)),
    ];
    final rebuilds = <Type, int>{};
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      final type = element.widget.runtimeType;
      if (pages.contains(type)) {
        rebuilds.update(type, (count) => count + 1, ifAbsent: () => 1);
      }
    };
    try {
      for (final (index, id) in ['memory', 'vocab', 'studio', 'talk'].indexed) {
        await tester.tap(find.byKey(ValueKey('nav_tab_$id')));
        await pumpFrames(tester);
        expect(find.byType(pages[(index + 1) % pages.length]), findsOneWidget);
      }
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    for (final (index, type) in pages.indexed) {
      expect(tester.state(find.byType(type, skipOffstage: false)), same(states[index]));
    }
    debugPrint('four tab switches: $rebuilds');
    expect(rebuilds, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('60 audio frames update the boat without rebuilding the app', (tester) async {
    final samples = StreamController<double>();
    final controller = VelaController(
      storage: InMemoryVelaStorage(),
      audioEngine: VelaAudioEngine(player: _SilentPcmPlayer(samples.stream)),
    );
    addTearDown(samples.close);
    addTearDown(controller.dispose);
    await tester.pumpWidget(VelaApp(controller: controller));
    await pumpFrames(tester);
    var notifications = 0;
    var appUpdates = 0;
    controller.addListener(() => notifications++);
    final root = find.byType(MaterialApp);
    for (var i = 1; i <= 60; i++) {
      final before = tester.widget(root);
      samples.add(i / 60);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump();
      if (!identical(before, tester.widget(root))) appUpdates++;
      expect(controller.audioAmplitude, i / 60);
      final stage = tester.widget<VelaSailboatStage>(find.byType(VelaSailboatStage));
      expect(stage.amplitude.value, i / 60);
    }
    debugPrint('60 samples: notifications=$notifications appUpdates=$appUpdates');
    expect(notifications, 0);
    expect(appUpdates, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('small screen with gesture inset and keyboard keeps the call controls reachable', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 34);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewInsets);
    final controller = buildController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(VelaApp(controller: controller));
    await pumpFrames(tester);
    final dock = find.byKey(const ValueKey('talk_primary_cta'));
    final tab = find.byKey(const ValueKey('nav_tab_memory'));
    expect(tester.getBottomLeft(dock).dy, lessThan(tester.getTopLeft(tab).dy));
    await tester.tap(find.byKey(const ValueKey('talk_keyboard_toggle')));
    await pumpFrames(tester);
    tester.view.padding = const FakeViewPadding(top: 24);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await pumpFrames(tester);
    final input = find.byKey(const ValueKey('talk_composer_field'));
    await tester.enterText(input, 'I kept putting it off.');
    await tester.tap(find.byKey(const ValueKey('talk_send_button')));
    await pumpFrames(tester);
    expect(controller.isSessionActive, isTrue);
    final expand = find.byKey(const ValueKey('expand_transcript'));
    await tester.tap(expand);
    await pumpFrames(tester);
    expect(find.byKey(const ValueKey('fullscreen_transcript')), findsOneWidget);
    expect(input.hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('talk_end_call_btn')).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(expand);
    tester.view.resetViewInsets();
    await pumpFrames(tester);
    expect(find.byKey(const ValueKey('live_captions')), findsOneWidget);
    expect(controller.isSessionActive, isTrue);
    await tester.tap(expand);
    await pumpFrames(tester);
    await tester.tap(find.byKey(const ValueKey<String>('talk_end_call_btn')));
    await pumpFrames(tester);
    expect(controller.isSessionActive, isFalse);
    expect(find.byKey(const ValueKey('fullscreen_transcript')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('Vela V2 4-Tab & Constant-Height 3D Sailboat Stage Regression', () {
    testWidgets(
      'Mobile (390x844): constant 248px stage across Idle/Active, word card, overflow theme toggle, auto-hiding nav, and all 4 V2 tabs',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final controller = buildController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(VelaApp(controller: controller));
        await pumpFrames(tester, count: 6);
        expect(tester.takeException(), isNull);

        // 1. Sailboat stage present in Idle with exact 248px locked height and full 390px width
        final stageFinder = find.byKey(
          const ValueKey<String>('vela_sailboat_stage'),
        );
        expect(stageFinder, findsOneWidget);
        final idleStageRect = tester.getRect(stageFinder);
        expect(find.text('文字演示'), findsNothing);
        expect(find.text('今日词单'), findsOneWidget);
        expect(find.byKey(const ValueKey('talk_identity_pill')), findsOneWidget);
        expect(find.text('随时可以开始一段轻松的英语聊天'), findsOneWidget);
        expect(find.text('语音未配置'), findsNothing);
        expect(find.byKey(const ValueKey('talk_keyboard_toggle')), findsOneWidget);
        expect(find.text('开启语音'), findsOneWidget);
        for (final label in ['考后复盘', '日常吐槽', '练今日词', '用掉今日词', '随便聊聊', '海外搭话', 'How did your exam go?']) {
          expect(find.text(label), findsNothing);
        }
        expect(find.byKey(const ValueKey('talk_scenario_strip')), findsNothing);
        expect(find.textContaining('不用准备稿子'), findsNothing);
        expect(idleStageRect.height, closeTo(248.0, 0.5));
        expect(idleStageRect.width, closeTo(390.0, 0.5));
        expect(
          find.byKey(const ValueKey<String>('nav_tab_memory')),
          findsOneWidget,
        );

        // 2. Words remain available from the toolbar, off the idle stage.
        await tester.tap(find.byKey(const ValueKey('talk_words')));
        await pumpFrames(tester, count: 5);
        final activeWords = controller.activeTodayVocab;
        expect(activeWords, isNotEmpty);
        final firstWord = activeWords.first.word;
        final tagFinder = find.byKey(
          ValueKey<String>('idle_vocab_tag_$firstWord'),
        );
        await tester.ensureVisible(tagFinder);
        await tester.tap(tagFinder);
        await pumpFrames(tester, count: 4);
        expect(find.text('词条详情'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(tagFinder);
        await pumpFrames(tester, count: 3);
        expect(find.text('词条详情'), findsNothing);
        Navigator.of(tester.element(tagFinder)).pop();
        await pumpFrames(tester, count: 4);

        // 3. Overflow menu toggles theme from Dark (炭石) -> Light (白瓷)
        final initialDark = controller.settings.darkMode;
        await tester.tap(find.byKey(const ValueKey<String>('talk_more_menu')));
        await pumpFrames(tester, count: 4);
        expect(find.text('对话选项'), findsOneWidget);
        expect(find.text('文字演示'), findsOneWidget);
        expect(find.text('对话提示词'), findsOneWidget);
        expect(find.textContaining('光学水面'), findsNothing);
        await tester.tap(find.textContaining('切换至'));
        await pumpFrames(tester, count: 4);
        expect(controller.settings.darkMode, !initialDark);
        expect(tester.takeException(), isNull);

        // 4. Start session -> stage stays constant 248px & mobile bottom nav auto-hides
        final ctaFinder = find.byKey(const ValueKey<String>('talk_keyboard_toggle'));
        await tester.ensureVisible(ctaFinder);
        await tester.tap(ctaFinder);
        await pumpFrames(tester, count: 6);
        expect(controller.isSessionActive, isFalse);
        expect(find.byKey(const ValueKey('quick_starter_0')), findsNothing);
        final input = find.byKey(const ValueKey('talk_composer_field'));
        await tester.ensureVisible(input);
        await tester.enterText(input, 'I postponed my trip until Friday.');
        final send = find.byKey(const ValueKey('talk_send_button'));
        await tester.ensureVisible(send);
        await tester.tap(send);
        await pumpFrames(tester, count: 6);
        expect(controller.isSessionActive, isTrue);
        expect(
          tester.getRect(stageFinder).height,
          closeTo(248.0, 0.5),
        );
        expect(
          find.byKey(const ValueKey<String>('nav_tab_memory')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);

        final activeRect = tester.getRect(stageFinder);
        expect(activeRect.top, lessThan(idleStageRect.top - 24));
        expect(activeRect.bottom, inInclusiveRange(390, 470));
        final captions = find.byKey(const ValueKey('live_captions'));
        expect(tester.getTopLeft(captions).dy, greaterThanOrEqualTo(activeRect.bottom));
        await tester.tap(find.byKey(const ValueKey('expand_transcript')));
        await pumpFrames(tester);
        expect(find.byKey(const ValueKey('fullscreen_transcript')), findsOneWidget);
        expect(stageFinder, findsNothing);
        expect(find.text('I postponed my trip until Friday.'), findsOneWidget);
        final endBtn = find.byKey(const ValueKey<String>('talk_end_call_btn'));
        expect(endBtn.hitTestable(), findsOneWidget);
        expect(tester.getRect(endBtn).width, greaterThanOrEqualTo(44.0));
        expect(tester.getRect(endBtn).height, greaterThanOrEqualTo(44.0));
        expect(find.byKey(const ValueKey('talk_composer_field')), findsOneWidget);
        await tester.binding.handlePopRoute();
        await pumpFrames(tester);
        expect(controller.isSessionActive, isTrue);
        expect(stageFinder, findsOneWidget);
        expect(find.byKey(const ValueKey('fullscreen_transcript')), findsNothing);

        // 5. End the text session and check navigation returns.
        expect(controller.currentTranscript.length, greaterThanOrEqualTo(2));
        expect(controller.currentTranscript.first.text, 'I postponed my trip until Friday.');
        expect(controller.currentTranscript.last.text, isNot(contains('exam')));

        await tester.ensureVisible(endBtn);
        await tester.tap(endBtn);
        await pumpFrames(tester, count: 6);
        await tester.ensureVisible(find.text('完成'));
        await tester.tap(find.text('完成'));
        await pumpFrames(tester, count: 5);
        expect(
          find.byKey(const ValueKey<String>('nav_tab_memory')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // 6. Visit Memory sub-tabs: single-user mode shows Vela 记得 / 通话记录 and hides unconfigured 云端事实.
        await tester.pump(const Duration(seconds: 4));
        await tester.tap(find.byKey(const ValueKey<String>('nav_tab_memory')));
        await pumpFrames(tester, count: 4);
        expect(find.text('Vela 记得'), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('mem_subtab_facts')), findsNothing);
        final offstageBoat = find.byType(VelaSailboatStage, skipOffstage: false);
        expect(TickerMode.of(tester.element(offstageBoat)), isFalse);
        await tester.tap(find.byKey(const ValueKey<String>('mem_subtab_logbook')));
        await pumpFrames(tester, count: 3);
        expect(tester.takeException(), isNull);

        // 7. Visit Vocab sub-tabs: single-user mode shows 今日词单 / 地道表达 and hides unconfigured 待收表达.
        await tester.tap(find.byKey(const ValueKey<String>('nav_tab_vocab')));
        await pumpFrames(tester, count: 4);
        expect(find.text('今日词单'), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('vocab_subtab_borrowed')), findsNothing);
        await tester.tap(find.byKey(const ValueKey<String>('vocab_subtab_polish')));
        await pumpFrames(tester, count: 3);
        expect(tester.takeException(), isNull);

        // 8. Visit Studio -> 1-frame 白瓷 / 炭石 toggle + Voice drill-down sheet
        await tester.tap(find.byKey(const ValueKey<String>('nav_tab_studio')));
        await pumpFrames(tester, count: 4);
        expect(find.text('白瓷'), findsOneWidget);
        expect(find.text('炭石'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey<String>('theme_btn_dark')));
        await tester.pump();
        expect(controller.settings.darkMode, isTrue);

        await tester.tap(find.byKey(const ValueKey<String>('studio_row_voice')));
        await pumpFrames(tester, count: 4);
        expect(find.byKey(const ValueKey<String>('voice_chip_Zephyr')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey<String>('voice_chip_Zephyr')));
        await pumpFrames(tester, count: 3);
        expect(controller.settings.voiceName, 'Zephyr');
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'VelaSailboatStage respects disableAnimations reduced-motion preference cleanly in Light theme',
      (WidgetTester tester) async {
        final controller = buildController();
        addTearDown(controller.dispose);
        await controller.initialize();
        await controller.updateSettings(
          controller.settings.copyWith(darkMode: false),
        );

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              disableAnimations: true,
            ),
            child: MaterialApp(
              theme: VelaTheme.light(),
              home: VelaApp(controller: controller),
            ),
          ),
        );
        await pumpFrames(tester, count: 4);
        expect(
          find.byKey(const ValueKey<String>('vela_sailboat_stage')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'Idle unified dock focuses composer on tap, keeps >=44px targets, hides clipped status pill on 360x640, and protects top bar under 1.5x Live & long companion names',
      (WidgetTester tester) async {
        // 1. 390x844 Demo mode: all 5 idle controls >= 44px height; tapping fake input immediately focuses composer;
        // tapping voice status pill opens Live setup sheet.
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.view.resetPadding();
        });

        final controller = buildController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(VelaApp(controller: controller));
        await pumpFrames(tester, count: 6);
        expect(tester.takeException(), isNull);

        for (final key in const [
          'talk_words',
          'talk_voice_status_pill',
          'talk_keyboard_toggle',
          'talk_primary_cta',
        ]) {
          final rect = tester.getRect(find.byKey(ValueKey<String>(key)));
          expect(
            rect.height,
            greaterThanOrEqualTo(44.0),
            reason: '$key height should be >= 44px',
          );
        }
        final howToSayRect = tester.getRect(
          find.ancestor(
            of: find.text('How to say?'),
            matching: find.byType(Container),
          ).first,
        );
        expect(howToSayRect.height, greaterThanOrEqualTo(44.0));

        // Tapping '语音未配置' opens the voice config sheet without starting a call.
        await tester.tap(find.byKey(const ValueKey<String>('talk_voice_status_pill')));
        await pumpFrames(tester, count: 4);
        expect(find.text('Gemini API Key'), findsOneWidget);
        expect(controller.isSessionActive, isFalse);
        Navigator.of(tester.element(find.text('Gemini API Key'))).pop();
        await pumpFrames(tester, count: 4);

        // Tapping fake input placeholder swaps to composer AND focuses it immediately.
        await tester.tap(find.byKey(const ValueKey<String>('talk_keyboard_toggle')));
        await pumpFrames(tester, count: 4);
        final focusedField = FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<TextField>();
        expect(focusedField?.key, const ValueKey<String>('talk_composer_field'));

        // Exit text mode back to idle dock cleanly.
        await tester.tap(find.bySemanticsLabel('返回语音模式'));
        await pumpFrames(tester, count: 4);
        expect(find.byKey(const ValueKey<String>('talk_keyboard_toggle')), findsOneWidget);

        // 2. Small screen 360x640 with 34px bottom inset: voice status pill hides instead of clipping.
        tester.view.physicalSize = const Size(360, 640);
        tester.view.padding = const FakeViewPadding(top: 24, bottom: 34);
        await pumpFrames(tester, count: 4);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey<String>('talk_voice_status_pill')), findsNothing);

        // 3. Desktop 1280x800: idle composer matches maxWidth 520 of unified dock.
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.padding = FakeViewPadding.zero;
        await pumpFrames(tester, count: 4);
        await tester.tap(find.byKey(const ValueKey<String>('talk_keyboard_toggle')));
        await pumpFrames(tester, count: 4);
        final composerFieldRect = tester.getRect(
          find.byKey(const ValueKey<String>('talk_composer_field')),
        );
        expect(composerFieldRect.width, lessThanOrEqualTo(520.0));
        await tester.tap(find.bySemanticsLabel('返回语音模式'));
        await pumpFrames(tester, count: 4);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        // 4. Live mode at 1.5x text scale (390x844) & long companionName (360x800): zero overflow, words intact.
        tester.view.physicalSize = const Size(390, 844);
        final liveController = buildController();
        addTearDown(liveController.dispose);
        await liveController.initialize();
        await liveController.updateSettings(
          liveController.settings.copyWith(
            apiKey: 'local-test',
            preferDemoMode: false,
          ),
        );
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              textScaler: TextScaler.linear(1.5),
            ),
            child: VelaApp(controller: liveController),
          ),
        );
        await pumpFrames(tester, count: 5);
        expect(tester.takeException(), isNull);
        expect(find.text('Gemini Live'), findsNothing);
        expect(find.text('开始说话'), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('talk_voice_status_pill')), findsNothing);
        expect(
          tester.getRect(find.byKey(const ValueKey<String>('talk_words'))).width,
          greaterThanOrEqualTo(110.0),
        );
        expect(
          tester.getRect(find.byKey(const ValueKey<String>('talk_more_menu'))).width,
          greaterThanOrEqualTo(44.0),
        );

        await liveController.updateSettings(
          liveController.settings.copyWith(
            companionName: 'My Super Long English Companion Name',
          ),
        );
        tester.view.physicalSize = const Size(360, 800);
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(360, 800)),
            child: VelaApp(controller: liveController),
          ),
        );
        await pumpFrames(tester, count: 5);
        expect(tester.takeException(), isNull);
        expect(
          tester.getRect(find.byKey(const ValueKey<String>('talk_words'))).width,
          greaterThanOrEqualTo(90.0),
        );
        expect(
          tester.getRect(find.byKey(const ValueKey<String>('talk_more_menu'))).width,
          greaterThanOrEqualTo(44.0),
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'single-user Memory & Vocab mark seed records, hide unconfigured cloud sub-tabs, and clear only seed items',
      (WidgetTester tester) async {
        final controller = buildController();
        addTearDown(controller.dispose);
        await controller.initialize();
        await controller.addMemory(
          title: '我自己的周报习惯',
          content: '每周五下午写英文周报总结。',
          category: MemoryCategory.goalsAndHabits,
          pinned: true,
        );
        await controller.addVocab(
          word: 'follow through',
          meaningZh: '坚持到底',
          activeToday: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: VelaTheme.light(),
            home: Scaffold(body: MemoryScreen(controller: controller)),
          ),
        );
        await pumpFrames(tester, count: 4);

        expect(find.byKey(const ValueKey<String>('mem_subtab_facts')), findsNothing);
        expect(find.byKey(const ValueKey<String>('memory_seed_clear_bar')), findsOneWidget);
        expect(find.text('关于你的习惯与偏好'), findsOneWidget);
        expect(find.text('存储模式'), findsNothing);
        expect(find.text('示例'), findsWidgets);
        expect(find.text('我自己的周报习惯'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('memory_last_talk_card')),
          260,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const ValueKey<String>('memory_last_talk_card')), findsOneWidget);
        expect(find.text('对话示例'), findsOneWidget);
        expect(find.textContaining(' · 04:20'), findsOneWidget);
        expect(find.text('上次聊到'), findsNothing);
        expect(find.text('查看通话记录'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('memory_seed_clear_btn')),
          -260,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const ValueKey<String>('memory_seed_clear_btn')));
        await pumpFrames(tester, count: 4);

        expect(controller.hasSeedData, isFalse);
        expect(find.byKey(const ValueKey<String>('memory_seed_clear_bar')), findsNothing);
        expect(find.text('我自己的周报习惯'), findsOneWidget);
        expect(controller.memories.length, 1);

        await tester.pumpWidget(
          MaterialApp(
            theme: VelaTheme.light(),
            home: Scaffold(body: VocabScreen(controller: controller)),
          ),
        );
        await pumpFrames(tester, count: 4);

        expect(find.byKey(const ValueKey<String>('vocab_subtab_borrowed')), findsNothing);
        expect(find.text('开聊第一场后开始记录'), findsOneWidget);
        expect(find.text('还没在对话中用过'), findsOneWidget);
        expect(find.text('follow through'), findsOneWidget);
        expect(find.text('示例'), findsNothing);
        expect(controller.vocab.length, 1);
      },
    );
  });
}

class _SilentPcmPlayer implements VelaPcmPlayer {
  _SilentPcmPlayer([this.outputAmplitudeStream = const Stream<double>.empty()]);
  @override
  Future<void> dispose() async {}

  @override
  Future<void> enqueuePcm24k(Uint8List pcmBytes) async {}

  @override
  Future<void> flush() async {}

  @override
  Future<void> interrupt() async {}

  @override
  final Stream<double> outputAmplitudeStream;

  @override
  Future<void> unlock() async {}
}
