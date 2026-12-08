import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'audio_player_base.dart';
import 'wav_encoder.dart';

VelaPcmPlayer createPlatformPcmPlayer() => WebAudioPcmPlayer();

/// Low-latency Web Audio API streaming PCM16 (24kHz mono) player using
/// `dart:js_interop` and `package:web`. Wrapped defensively so browser
/// autoplay gates never throw unhandled exceptions.
class WebAudioPcmPlayer implements VelaPcmPlayer {
  static const int _sampleRate = 24000;

  web.AudioContext? _context;
  double _nextStartTime = 0.0;
  final Set<web.AudioBufferSourceNode> _activeSources =
      <web.AudioBufferSourceNode>{};
  final StreamController<double> _amplitudeController =
      StreamController<double>.broadcast();
  bool _disposed = false;

  @override
  Stream<double> get outputAmplitudeStream => _amplitudeController.stream;

  web.AudioContext? _ensureContext() {
    if (_disposed) return null;
    if (_context != null) return _context;
    try {
      _context = web.AudioContext();
      return _context;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> unlock() async {
    // Execute context creation, 1-sample silent buffer trigger, and resume()
    // strictly synchronously BEFORE any await so Chrome/Edge/Safari capture
    // the originating user click gesture immediately.
    final ctx = _ensureContext();
    if (ctx == null) return;
    try {
      final silentBuffer = ctx.createBuffer(1, 1, _sampleRate);
      final silentSource = ctx.createBufferSource();
      silentSource.buffer = silentBuffer;
      silentSource.connect(ctx.destination);
      silentSource.start(0);

      if (ctx.state == 'suspended') {
        final resumePromise = ctx.resume();
        await resumePromise.toDart;
      }
    } catch (_) {
      // Safe no-op if called outside a browser user gesture.
    }
  }

  @override
  Future<void> enqueuePcm24k(Uint8List pcmBytes) async {
    if (_disposed || pcmBytes.length < 2) return;
    final ctx = _ensureContext();
    if (ctx == null) return;

    try {
      if (ctx.state == 'suspended') {
        await ctx.resume().toDart;
      }

      final sampleCount = pcmBytes.length ~/ 2;
      if (sampleCount == 0) return;

      final view = ByteData.sublistView(pcmBytes);
      final float32 = Float32List(sampleCount);
      for (var i = 0; i < sampleCount; i++) {
        float32[i] = view.getInt16(i * 2, Endian.little) / 32768.0;
      }

      final buffer = ctx.createBuffer(1, sampleCount, _sampleRate);
      buffer.copyToChannel(float32.toJS, 0);

      final source = ctx.createBufferSource();
      source.buffer = buffer;
      source.connect(ctx.destination);

      final now = ctx.currentTime;
      final startTime = math.max(now + 0.015, _nextStartTime);
      _nextStartTime = startTime + buffer.duration;

      _activeSources.add(source);
      source.onended = ((web.Event _) {
        _activeSources.remove(source);
        if (_activeSources.isEmpty && !_amplitudeController.isClosed) {
          _amplitudeController.add(0.0);
        }
      }).toJS;

      source.start(startTime);

      if (!_amplitudeController.isClosed) {
        _amplitudeController.add(WavEncoder.computeNormalizedRms(pcmBytes));
      }
    } catch (_) {
      // Never crash Web runtime if browser denies audio playback.
    }
  }

  @override
  Future<void> flush() async {}

  @override
  Future<void> interrupt() async {
    for (final source in _activeSources.toList()) {
      try {
        source.stop();
        source.disconnect();
      } catch (_) {}
    }
    _activeSources.clear();
    _nextStartTime = _context?.currentTime ?? 0.0;
    if (!_amplitudeController.isClosed) {
      _amplitudeController.add(0.0);
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await interrupt();
    final ctx = _context;
    _context = null;
    try {
      if (ctx != null && ctx.state != 'closed') {
        await ctx.close().toDart;
      }
    } catch (_) {}
    await _amplitudeController.close();
  }
}
