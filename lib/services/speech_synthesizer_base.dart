import 'package:flutter/foundation.dart';

/// Platform-abstracted spoken English voice synthesizer used for Studio Demo,
/// REST text chat replies, and single-sentence replay.
abstract class VelaSpeechSynthesizer {
  /// True when the active runtime exposes native speech synthesis (e.g. Web Speech API).
  bool get isSupported;

  /// True while an utterance is actively being spoken.
  bool get isSpeaking;

  /// Must be called synchronously inside a user tap/gesture handler to warm up
  /// browser voice lists and unlock audio playback permissions.
  void prime();

  /// Speaks [text] aloud using a natural English voice matched to [voicePersona].
  Future<void> speak(
    String text, {
    required String voicePersona,
    double rate = 1.0,
    VoidCallback? onStart,
    VoidCallback? onComplete,
  });

  /// Immediately cancels any ongoing or queued speech output.
  Future<void> stop();

  void dispose();
}
