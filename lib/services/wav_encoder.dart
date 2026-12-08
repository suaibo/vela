import 'dart:math' as math;
import 'dart:typed_data';

/// Pure Dart PCM16 → RIFF/WAV encoder and acoustic RMS amplitude estimator.
abstract final class WavEncoder {
  static const int wavHeaderBytes = 44;

  /// Wraps raw signed little-endian PCM16 bytes in a standard 44-byte RIFF/WAVE
  /// container header (defaults to Gemini Live's 24kHz mono 16-bit output).
  static Uint8List encodePcm16(
    Uint8List pcmBytes, {
    int sampleRate = 24000,
    int channels = 1,
    int bitsPerSample = 16,
  }) {
    final byteRate = sampleRate * channels * (bitsPerSample ~/ 8);
    final blockAlign = channels * (bitsPerSample ~/ 8);
    final dataLength = pcmBytes.length;
    final riffChunkSize = 36 + dataLength;

    final out = Uint8List(wavHeaderBytes + dataLength);
    final header = ByteData.sublistView(out, 0, wavHeaderBytes);

    // "RIFF" chunk descriptor
    out[0] = 0x52; // R
    out[1] = 0x49; // I
    out[2] = 0x46; // F
    out[3] = 0x46; // F
    header.setUint32(4, riffChunkSize, Endian.little);
    // "WAVE" format
    out[8] = 0x57; // W
    out[9] = 0x41; // A
    out[10] = 0x56; // V
    out[11] = 0x45; // E

    // "fmt " sub-chunk
    out[12] = 0x66; // f
    out[13] = 0x6D; // m
    out[14] = 0x74; // t
    out[15] = 0x20; // ' '
    header.setUint32(16, 16, Endian.little); // PCM subchunk1 size
    header.setUint16(20, 1, Endian.little); // AudioFormat = 1 (PCM)
    header.setUint16(22, channels, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, byteRate, Endian.little);
    header.setUint16(32, blockAlign, Endian.little);
    header.setUint16(34, bitsPerSample, Endian.little);

    // "data" sub-chunk
    out[36] = 0x64; // d
    out[37] = 0x61; // a
    out[38] = 0x74; // t
    out[39] = 0x61; // a
    header.setUint32(40, dataLength, Endian.little);

    out.setRange(wavHeaderBytes, wavHeaderBytes + dataLength, pcmBytes);
    return out;
  }

  /// Computes a normalized `0.0..1.0` perceptual RMS amplitude from signed
  /// little-endian 16-bit PCM audio frames for driving the Vela Voice Orb.
  static double computeNormalizedRms(Uint8List pcm16Bytes) {
    final sampleCount = pcm16Bytes.length ~/ 2;
    if (sampleCount == 0) return 0.0;

    final view = ByteData.sublistView(pcm16Bytes);
    double sumSquares = 0.0;
    for (var i = 0; i < sampleCount; i++) {
      final sample = view.getInt16(i * 2, Endian.little) / 32768.0;
      sumSquares += sample * sample;
    }

    final rms = math.sqrt(sumSquares / sampleCount);
    // Apply gentle speech-range gain so normal conversational voice moves smoothly
    // across 0.15..0.92 instead of hugging the floor.
    final boosted = math.pow(rms * 3.2, 0.75).toDouble();
    return boosted.clamp(0.0, 1.0);
  }
}
