import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:vela/theme/vela_theme.dart';
import 'package:vela/widgets/tactile_button.dart';
import 'package:vela/widgets/vela_lottie_orb.dart';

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
  });
}
