import 'dart:async';
import 'dart:collection';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

import 'audio_player_base.dart';
import 'wav_encoder.dart';

VelaPcmPlayer createPlatformPcmPlayer() =>
    Platform.isAndroid ? AndroidStreamPcmPlayer() : IoAudioPcmPlayer();

/// Android low-latency gapless 24kHz mono PCM16 streaming player backed by
/// native `AudioTrack` (`MODE_STREAM`) via [MethodChannel], with safe fallback
/// to [IoAudioPcmPlayer] when the native channel is unavailable (e.g. unit tests).
class AndroidStreamPcmPlayer implements VelaPcmPlayer {
  AndroidStreamPcmPlayer({
    MethodChannel? channel,
    VelaPcmPlayer? fallback,
  }) : _channel = channel ?? const MethodChannel('com.vela.speak.vela/pcm_player'),
       _fallback = fallback;

  final MethodChannel _channel;
  VelaPcmPlayer? _fallback;
  bool _useFallback = false;
  bool _disposed = false;
  Timer? _idleAmpTimer;

  final StreamController<double> _amplitudeController =
      StreamController<double>.broadcast();

  VelaPcmPlayer _ensureFallback() => _fallback ??= IoAudioPcmPlayer();

  @override
  Stream<double> get outputAmplitudeStream => _useFallback
      ? _ensureFallback().outputAmplitudeStream
      : _amplitudeController.stream;

  @override
  Future<void> unlock() async {
    if (_disposed) return;
    if (_useFallback) {
      await _ensureFallback().unlock();
      return;
    }
    try {
      await _channel.invokeMethod<void>('unlock');
    } on MissingPluginException {
      _useFallback = true;
      await _ensureFallback().unlock();
    } catch (_) {
      _useFallback = true;
      await _ensureFallback().unlock();
    }
  }

  @override
  Future<void> enqueuePcm24k(Uint8List pcmBytes) async {
    if (_disposed || pcmBytes.isEmpty) return;
    if (_useFallback) {
      await _ensureFallback().enqueuePcm24k(pcmBytes);
      return;
    }
    if (!_amplitudeController.isClosed) {
      _amplitudeController.add(WavEncoder.computeNormalizedRms(pcmBytes));
    }
    _idleAmpTimer?.cancel();
    _idleAmpTimer = Timer(const Duration(milliseconds: 320), () {
      if (!_disposed && !_amplitudeController.isClosed) {
        _amplitudeController.add(0.0);
      }
    });
    try {
      await _channel.invokeMethod<void>('write', pcmBytes);
    } on MissingPluginException {
      _useFallback = true;
      await _ensureFallback().enqueuePcm24k(pcmBytes);
    } catch (_) {
      _useFallback = true;
      await _ensureFallback().enqueuePcm24k(pcmBytes);
    }
  }

  @override
  Future<void> flush() async {
    if (_disposed) return;
    if (_useFallback) {
      await _ensureFallback().flush();
      return;
    }
    try {
      await _channel.invokeMethod<void>('flush');
    } catch (_) {}
  }

  @override
  Future<void> interrupt() async {
    _idleAmpTimer?.cancel();
    if (!_amplitudeController.isClosed) {
      _amplitudeController.add(0.0);
    }
    if (_disposed) return;
    if (_useFallback) {
      await _ensureFallback().interrupt();
      return;
    }
    try {
      await _channel.invokeMethod<void>('interrupt');
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _idleAmpTimer?.cancel();
    if (_useFallback) {
      await _fallback?.dispose();
    } else {
      try {
        await _channel.invokeMethod<void>('dispose');
      } catch (_) {}
    }
    await _amplitudeController.close();
  }
}

/// Native IO (Android / iOS / Windows / macOS / Linux) 24kHz PCM16 player.
/// Batches incoming micro-chunks into smooth WAV segments and plays them
/// sequentially through `audioplayers` with barge-in interrupt support.
class IoAudioPcmPlayer implements VelaPcmPlayer {
  IoAudioPcmPlayer({AudioPlayer? player}) : _player = player;

  // ~200ms at 24kHz mono 16-bit = 9600 bytes for glitch-free chunk playback.
  static const int _targetChunkBytes = 9600;

  AudioPlayer? _player;
  final BytesBuilder _pendingBuffer = BytesBuilder(copy: false);
  final Queue<Uint8List> _wavQueue = Queue<Uint8List>();
  final StreamController<double> _amplitudeController =
      StreamController<double>.broadcast();

  StreamSubscription<void>? _completeSub;
  Timer? _flushTimer;
  bool _isPlaying = false;
  bool _initialized = false;
  bool _disposed = false;

  @override
  Stream<double> get outputAmplitudeStream => _amplitudeController.stream;

  Future<void> _ensureInitialized() async {
    if (_initialized || _disposed) return;
    _initialized = true;
    try {
      _player ??= AudioPlayer();
      await _player!.setReleaseMode(ReleaseMode.stop);
      _completeSub = _player!.onPlayerComplete.listen((_) {
        _isPlaying = false;
        _playNext();
      });
    } catch (_) {
      // Safe fallback in headless test environments where platform plugins are absent.
      _player = null;
    }
  }

  @override
  Future<void> unlock() async {
    await _ensureInitialized();
  }

  @override
  Future<void> enqueuePcm24k(Uint8List pcmBytes) async {
    if (_disposed || pcmBytes.isEmpty) return;
    await _ensureInitialized();

    _pendingBuffer.add(pcmBytes);
    if (!_amplitudeController.isClosed) {
      _amplitudeController.add(WavEncoder.computeNormalizedRms(pcmBytes));
    }

    if (_pendingBuffer.length >= _targetChunkBytes) {
      _flushTimer?.cancel();
      _enqueueBufferedPcm();
    } else {
      _flushTimer?.cancel();
      _flushTimer = Timer(const Duration(milliseconds: 140), () {
        if (!_disposed && _pendingBuffer.isNotEmpty) {
          _enqueueBufferedPcm();
        }
      });
    }
  }

  void _enqueueBufferedPcm() {
    if (_pendingBuffer.isEmpty) return;
    final rawPcm = _pendingBuffer.takeBytes();
    final wav = WavEncoder.encodePcm16(rawPcm, sampleRate: 24000);
    _wavQueue.add(wav);
    if (!_isPlaying) {
      _playNext();
    }
  }

  Future<void> _playNext() async {
    if (_disposed || _isPlaying) return;
    if (_wavQueue.isEmpty) {
      if (!_amplitudeController.isClosed) {
        _amplitudeController.add(0.0);
      }
      return;
    }

    final player = _player;
    if (player == null) {
      _wavQueue.clear();
      return;
    }

    _isPlaying = true;
    final nextWav = _wavQueue.removeFirst();
    try {
      await player.play(BytesSource(nextWav, mimeType: 'audio/wav'));
    } catch (_) {
      _isPlaying = false;
      if (!_amplitudeController.isClosed) {
        _amplitudeController.add(0.0);
      }
    }
  }

  @override
  Future<void> flush() async {
    _flushTimer?.cancel();
    if (_pendingBuffer.isNotEmpty) {
      _enqueueBufferedPcm();
    }
  }

  @override
  Future<void> interrupt() async {
    _flushTimer?.cancel();
    _pendingBuffer.clear();
    _wavQueue.clear();
    _isPlaying = false;
    try {
      await _player?.stop();
    } catch (_) {}
    if (!_amplitudeController.isClosed) {
      _amplitudeController.add(0.0);
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _flushTimer?.cancel();
    await interrupt();
    await _completeSub?.cancel();
    try {
      await _player?.dispose();
    } catch (_) {}
    await _amplitudeController.close();
  }
}
