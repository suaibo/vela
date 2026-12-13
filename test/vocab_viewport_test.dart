import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/screens/vocab_screen.dart';
import 'package:vela/state/vela_controller.dart';
import 'package:vela/theme/vela_theme.dart';

class _Shelf extends VelaController {
  _Shelf() : super(storage: InMemoryVelaStorage());

  int reads = 0;
  final words = List.generate(
    300,
    (i) => VocabItem(
      id: 'item_$i',
      word: 'word$i',
      phonetic: '',
      meaningZh: '释义 $i',
      exampleEn: '',
      activeToday: i < 3,
      status: VocabStatus.queued,
      spokenCount: 0,
      createdAt: DateTime.utc(2026),
    ),
  );

  @override
  List<VocabItem> get vocab {
    reads++;
    return List.unmodifiable(words);
  }
}

void main() {
  testWidgets('reopen legacy counts as mentions, never sessions', (t) async {
    final storage = InMemoryVelaStorage();
    await storage.markSeeded();
    await storage.upsertVocab(VocabItem(
      id: 'local', word: 'put off', phonetic: '', meaningZh: '推迟',
      exampleEn: 'Never put off a decision.', activeToday: true, status: VocabStatus.queued,
      spokenCount: 3, createdAt: DateTime.utc(2026),
    ));
    final c = VelaController(storage: storage);
    addTearDown(c.dispose);
    await c.initialize();
    await t.pumpWidget(MaterialApp(
      theme: VelaTheme.light(), home: Scaffold(body: VocabScreen(controller: c)),
    ));
    expect(find.text('本机提及 3 次'), findsOneWidget);
    expect(find.text('例句 · Never put off a decision.'), findsOneWidget);
    expect(find.text('我用过 3 场'), findsNothing);
  });

  testWidgets('large shelf builds visible rows and reaches the final detail', (
    t,
  ) async {
    final c = _Shelf();
    addTearDown(c.dispose);
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        theme: VelaTheme.light(),
        home: Scaffold(body: VocabScreen(controller: c)),
      ),
    );
    final rows = find.byWidgetPredicate((widget) {
      final key = widget.key;
      return key is ValueKey<String> &&
          key.value.startsWith('vocab_detail_word');
    }, skipOffstage: false);
    final count = rows.evaluate().length;
    debugPrint('300 words: mounted=$count copies=${c.reads}');
    expect(count, inInclusiveRange(1, 25));
    expect(c.reads, lessThan(8));
    final scroll = t
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    for (var i = 0; i < 5; i++) {
      scroll.jumpTo(scroll.maxScrollExtent);
      await t.pump();
    }
    final last = find.byKey(const ValueKey<String>('vocab_detail_word299'));
    expect(last, findsOneWidget);
    await t.tap(last);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('word299'), findsAtLeastNWidgets(2));
    await t.pumpWidget(const SizedBox.shrink());
  });
}
