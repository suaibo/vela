import 'package:flutter/foundation.dart';

import 'speech_synthesizer_base.dart';

VelaSpeechSynthesizer createPlatformSpeechSynthesizer() =>
    NoopSpeechSynthesizer();

/// Safe no-op speech synthesizer for native IO builds where Gemini Live
/// streams native 24kHz PCM audio directly through [VelaAudioEngine].
class NoopSpeechSynthesizer implements VelaSpeechSynthesizer {
  @override
  bool get isSupported => false;

  @override
  bool get isSpeaking => false;

  @override
  void prime() {}

  @override
  Future<void> speak(
    String text, {
    required String voicePersona,
    double rate = 1.0,
    VoidCallback? onStart,
    VoidCallback? onComplete,
  }) async {
    onComplete?.call();
  }

  @override
  Future<void> stop() async {}

  @override
  void dispose() {}
}
