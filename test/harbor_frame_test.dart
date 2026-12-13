import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vela/theme/vela_theme.dart';
import 'package:vela/widgets/vela_sailboat_stage.dart';

void main() {
  testWidgets('poster stays tappable until ready and returns on failure', (
    tester,
  ) async {
    var posterTaps = 0;
    var liveTaps = 0;
    Future<void> show({bool ready = false, bool failed = false}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: VelaTheme.dark(),
          home: Center(
            child: SizedBox(
              width: 390,
              height: 248,
              child: VelaHarborFrame(
                ready: ready,
                onTap: () => posterTaps++,
                live: failed
                    ? null
                    : GestureDetector(
                        onTap: () => liveTaps++,
                        child: const ColoredBox(color: Colors.teal),
                      ),
              ),
            ),
          ),
        ),
      );
    }

    final frame = find.byType(VelaHarborFrame);
    final poster = find.byType(Image);
    double opacity() => tester
        .widget<AnimatedOpacity>(
          find.descendant(of: frame, matching: find.byType(AnimatedOpacity)),
        )
        .opacity;
    await show();
    expect(tester.getSize(poster), const Size(390, 248));
    expect(tester.widget<Image>(poster).fit, BoxFit.fitHeight);
    expect(
      tester.widget<Image>(poster).image,
      const AssetImage('assets/stage/harbor-dark.png'),
    );
    await tester.pump(const Duration(seconds: 3));
    expect(opacity(), 1);
    await tester.tap(frame);
    expect(posterTaps, 1);
    await show(ready: true);
    await tester.pump(const Duration(milliseconds: 250));
    expect(opacity(), 0);
    await tester.tap(frame);
    expect(liveTaps, 1);
    await show(failed: true);
    expect(opacity(), 1);
    await tester.tap(frame);
    expect(posterTaps, 2);
    expect(tester.getSize(frame), const Size(390, 248));
  });

  testWidgets('light poster uses a centered crop on a wide display', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: VelaTheme.light(),
        home: const Center(
          child: SizedBox(width: 800, height: 276, child: VelaHarborFrame()),
        ),
      ),
    );
    final image = find.byType(Image);
    expect(
      t.widget<Image>(image).image,
      const AssetImage('assets/stage/harbor-light.png'),
    );
    expect(t.getSize(image).height, 276);
    expect(t.getSize(image).width, closeTo(540 * 276 / 248, .01));
    expect(t.getCenter(image), t.getCenter(find.byType(VelaHarborFrame)));
  });
}
