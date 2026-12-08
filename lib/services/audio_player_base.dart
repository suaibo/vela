import 'dart:typed_data';

/// Platform-abstracted 24kHz mono PCM16 audio output player for Gemini Live.
abstract class VelaPcmPlayer {
  /// Unlocks audio output context (important for browser autoplay policies).
  Future<void> unlock();

  /// Enqueues raw little-endian 24kHz mono signed PCM16 bytes for playback.
  Future<void> enqueuePcm24k(Uint8List pcmBytes);

  /// Flushes any buffered trailing PCM bytes at end of an AI turn.
  Future<void> flush();

  /// Immediately halts active and queued playback (e.g. user barge-in).
  Future<void> interrupt();

  /// Stream of normalized `0.0..1.0` output amplitude for Orb animation.
  Stream<double> get outputAmplitudeStream;

  Future<void> dispose();
}
