import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vela/data/vela_storage.dart';
import 'package:vela/models/vela_models.dart';
import 'package:vela/screens/memory_screen.dart';
import 'package:vela/state/vela_controller.dart';
import 'package:vela/theme/vela_theme.dart';

void main() {
  for (final history in [false, true]) {
    testWidgets(
      'long ${history ? "history" : "memory"} list builds nearby rows and reaches the end',
      (tester) async {
        final storage = InMemoryVelaStorage();
        await storage.markSeeded();
        for (var i = 0; i < 100; i++) {
          final date = DateTime(2026, 12, 11).subtract(Duration(days: i));
          if (history) {
            await storage.upsertEpisode(
              ConversationEpisode(
                id: 'e$i',
                title: 'Row $i',
                summary: 'I kept putting it off.',
                moodTag: '',
                startedAt: date,
                durationSeconds: 90,
                turnCount: 3,
                memoriesExtractedCount: 1,
                polishCardsCount: 0,
              ),
            );
          } else {
            await storage.upsertMemory(
              MemoryItem(
                id: 'm$i',
                title: 'Row $i',
                content: '我想用英语聊通勤。',
                category: MemoryCategory.goalsAndHabits,
                pinned: i < 2,
                createdAt: date,
                updatedAt: date,
              ),
            );
          }
        }
        final c = VelaController(storage: storage);
        addTearDown(c.dispose);
        await c.initialize();
        await tester.pumpWidget(
          MaterialApp(
            theme: VelaTheme.light(),
            home: Scaffold(body: MemoryScreen(controller: c)),
          ),
        );
        if (history) {
          await tester.tap(find.byKey(const ValueKey('mem_subtab_logbook')));
          await tester.pumpAndSettle();
        }
        expect(find.text('Row 0'), findsOneWidget);
        final count = find.textContaining('Row ').evaluate().length;
        debugPrint('initial rows: $count/100');
        expect(count, lessThan(20));
        await tester.scrollUntilVisible(
          find.text('Row 99'),
          440,
          scrollable: find.byType(Scrollable).first,
          maxScrolls: 50,
        );
        await tester.pumpAndSettle();
        expect(find.text('Row 99').hitTestable(), findsOneWidget);
        expect(find.text('Row 0'), findsNothing);
      },
    );
  }
}
