import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';

class _LottieAssetSpec {
  const _LottieAssetSpec({
    required this.fileName,
    required this.width,
    required this.height,
    required this.frames,
    required this.durationMs,
    required this.minLayers,
  });

  final String fileName;
  final double width;
  final double height;
  final double frames;
  final int durationMs;
  final int minLayers;

  String get path => 'assets/animations/$fileName';
}

const _specs = <_LottieAssetSpec>[
  _LottieAssetSpec(
    fileName: 'vela_orb_idle.json',
    width: 400,
    height: 400,
    frames: 240,
    durationMs: 4000,
    minLayers: 8,
  ),
  _LottieAssetSpec(
    fileName: 'vela_orb_listening.json',
    width: 400,
    height: 400,
    frames: 120,
    durationMs: 2000,
    minLayers: 8,
  ),
  _LottieAssetSpec(
    fileName: 'vela_orb_speaking.json',
    width: 400,
    height: 400,
    frames: 120,
    durationMs: 2000,
    minLayers: 11,
  ),
  _LottieAssetSpec(
    fileName: 'vela_memory_pulse.json',
    width: 280,
    height: 280,
    frames: 150,
    durationMs: 2500,
    minLayers: 13,
  ),
  _LottieAssetSpec(
    fileName: 'vela_streak_spark.json',
    width: 240,
    height: 240,
    frames: 120,
    durationMs: 2000,
    minLayers: 10,
  ),
  _LottieAssetSpec(
    fileName: 'vela_wave_ribbon.json',
    width: 320,
    height: 80,
    frames: 90,
    durationMs: 1500,
    minLayers: 12,
  ),
  _LottieAssetSpec(
    fileName: 'vela_empty_orbit.json',
    width: 280,
    height: 280,
    frames: 240,
    durationMs: 4000,
    minLayers: 6,
  ),
];

void main() {
  group('Vela Lottie Composition Parsing & Canvas Sweep', () {
    for (final spec in _specs) {
      test('${spec.fileName} parses cleanly with 0 warnings and draws all frames', () async {
        final file = File(spec.path);
        expect(file.existsSync(), isTrue, reason: 'Missing asset: ${spec.path}');

        final bytes = await file.readAsBytes();
        expect(bytes, isNotEmpty);

        final composition = await LottieComposition.fromBytes(bytes);
        expect(composition, isNotNull);
        expect(composition.duration.inMilliseconds, greaterThan(0));
        expect(composition.duration.inMilliseconds, equals(spec.durationMs));
        expect(composition.frameRate, closeTo(60.0, 0.01));
        expect(composition.durationFrames, closeTo(spec.frames, 0.02));
        expect(composition.bounds.width, closeTo(spec.width, 0.01));
        expect(composition.bounds.height, closeTo(spec.height, 0.01));
        expect(composition.layers, isNotEmpty);
        expect(composition.layers.length, greaterThanOrEqualTo(spec.minLayers));
        expect(
          composition.warnings,
          isEmpty,
          reason: 'Unexpected Lottie warnings in ${spec.fileName}: ${composition.warnings}',
        );

        // Exercise real Canvas drawing across 13 progress points covering 0%..100%
        final drawable = LottieDrawable(composition);
        final rect = Rect.fromLTWH(0, 0, spec.width, spec.height);
        for (var step = 0; step <= 12; step++) {
          final progress = step / 12.0;
          drawable.setProgress(progress);
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder, rect);
          drawable.draw(canvas, rect);
          final picture = recorder.endRecording();
          picture.dispose();
        }
      });
    }
  });

  group('Vela Lottie Widget Multi-Frame Rendering', () {
    for (final spec in _specs) {
      testWidgets('${spec.fileName} renders smoothly via Lottie.memory across multiple frames', (tester) async {
        final bytes = File(spec.path).readAsBytesSync();
        LottieComposition? loaded;
        final warnings = <String>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: const Color(0xFF0B0F1A),
              body: Center(
                child: SizedBox(
                  width: spec.width,
                  height: spec.height,
                  child: Lottie.memory(
                    bytes,
                    repeat: true,
                    animate: true,
                    frameRate: FrameRate.max,
                    backgroundLoading: false,
                    onLoaded: (comp) => loaded = comp,
                    onWarning: warnings.add,
                  ),
                ),
              ),
            ),
          ),
        );

        // Allow MemoryLottie Future microtask to resolve and build the Lottie widget
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull);
        expect(loaded, isNotNull, reason: '${spec.fileName} failed to trigger onLoaded');
        expect(warnings, isEmpty, reason: 'Warnings during widget render: $warnings');
        expect(find.byType(Lottie), findsOneWidget);

        // Pump 10 distinct frames across a full loop & past the loop seam
        final stepMs = (spec.durationMs / 8).round();
        for (var i = 0; i < 10; i++) {
          await tester.pump(Duration(milliseconds: stepMs));
          expect(
            tester.takeException(),
            isNull,
            reason: 'Render exception on frame step $i of ${spec.fileName}',
          );
        }
      });
    }
  });
}
