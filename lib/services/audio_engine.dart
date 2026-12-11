import 'dart:async';
import 'dart:typed_data';

import 'package:record/record.dart';

import 'audio_player_base.dart';
import 'audio_player_web.dart'
    if (dart.library.io) 'audio_player_io.dart'
    as platform_player;
import 'wav_encoder.dart';

export 'audio_player_base.dart';
export 'wav_encoder.dart';

/// Unified cross-platform voice I/O engine for Vela:
/// - Streams 16kHz mono PCM16 microphone input via `record`
/// - Computes smooth normalized `0.0..1.0` RMS amplitude for the Voice Orb
/// - Plays Gemini Live 24kHz mono PCM16 output via Web Audio API or `audioplayers`
class VelaAudioEngine {
  VelaAudioEngine({VelaPcmPlayer? player, AudioRecorder? recorder})
    : _player = player ?? platform_player.createPlatformPcmPlayer(),
      _recorder = recorder {
    _playerAmpSub = _player.outputAmplitudeStream.listen((amp) {
      if (!_amplitudeController.isClosed) {
        _amplitudeController.add(amp);
      }
    });
  }

  final VelaPcmPlayer _player;
  AudioRecorder? _recorder;

  final StreamController<Uint8List> _micPcmController =
      StreamController<Uint8List>.broadcast();
  final StreamController<double> _amplitudeController =
      StreamController<double>.broadcast();

  StreamSubscription<Uint8List>? _micSub;
  StreamSubscription<double>? _playerAmpSub;

  bool _isRecording = false;
  bool _permissionDenied = false;
  int _micGeneration = 0;
  Future<void> _recorderIdle = Future<void>.value();
  bool _isMuted = false;
  bool _disposed = false;
  double _smoothedMicAmp = 0.0;

  Stream<Uint8List> get micPcmStream => _micPcmController.stream;
  Stream<double> get amplitudeStream => _amplitudeController.stream;
  bool get isRecording => _isRecording;
  bool get permissionDenied => _permissionDenied;
  bool get isMuted => _isMuted;

  /// Unlocks audio playback (must be called during a user interaction on Web).
  Future<void> unlockPlayback() => _player.unlock();

  /// Checks microphone permission safely without crashing headless/test environments.
  Future<bool> hasMicPermission() async {
    if (_disposed) return false;
    try {
      _recorder ??= AudioRecorder();
      return await _recorder!.hasPermission();
    } catch (_) {
      return false;
    }
  }

  Future<T> _withRecorder<T>(Future<T> Function() action) {
    final operation = _recorderIdle.then((_) => action());
    _recorderIdle = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  /// Starts streaming 16kHz mono PCM16 audio from the microphone.
  /// Returns `true` if microphone capture started cleanly.
  Future<bool> startMicrophone() async {
    if (_disposed) return false;
    if (_isRecording) return true;

    final generation = _micGeneration;
    _permissionDenied = false;
    try {
      final recorder = _recorder ??= AudioRecorder();
      final permitted = await recorder.hasPermission();
      if (generation != _micGeneration) return false;
      if (!permitted) {
        _permissionDenied = true;
        return false;
      }
      return await _withRecorder(() async {
        if (generation != _micGeneration) return false;
        if (_isRecording) return true;

        const config = RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          echoCancel: true,
          autoGain: true,
          noiseSuppress: true,
        );

        final stream = await recorder.startStream(config);
        if (generation != _micGeneration) {
          return false; // Queued stop owns cleanup.
        }
        _isRecording = true;
        void captureEnded() {
          if (generation != _micGeneration || !_isRecording || _disposed) return;
          _isRecording = false;
          _micPcmController.addError(StateError('Microphone stream stopped'));
        }

        _micSub = stream.listen(
          (Uint8List chunk) {
            if (generation != _micGeneration || _isMuted || chunk.isEmpty) {
              return;
            }
            if (!_micPcmController.isClosed) {
              _micPcmController.add(chunk);
            }
            final rawAmp = WavEncoder.computeNormalizedRms(chunk);
            // Exponential moving average for fluid visual Orb response.
            _smoothedMicAmp = (_smoothedMicAmp * 0.45) + (rawAmp * 0.55);
            if (!_amplitudeController.isClosed) {
              _amplitudeController.add(_smoothedMicAmp);
            }
          },
          onError: (_) => captureEnded(),
          onDone: captureEnded,
          cancelOnError: true,
        );
        return true;
      });
    } catch (_) {
      return false;
    }
  }

  void setMuted(bool muted) {
    _isMuted = muted;
    if (muted && !_amplitudeController.isClosed) {
      _smoothedMicAmp = 0.0;
      _amplitudeController.add(0.0);
    }
  }

  Future<void> stopMicrophone() {
    _micGeneration++;
    _isRecording = false;
    _smoothedMicAmp = 0.0;
    return _withRecorder(() async {
      await _micSub?.cancel();
      _micSub = null;
      try {
        final recorder = _recorder;
        if (recorder != null && await recorder.isRecording()) {
          await recorder.stop();
        }
      } catch (_) {}
      if (!_amplitudeController.isClosed) {
        _amplitudeController.add(0.0);
      }
    });
  }

  Future<void> playOutputPcm24k(Uint8List pcmBytes) {
    return _player.enqueuePcm24k(pcmBytes);
  }

  Future<void> flushOutput() => _player.flush();

  Future<void> interruptPlayback() => _player.interrupt();

  Future<void> dispose() async {
    _disposed = true;
    await stopMicrophone();
    await _playerAmpSub?.cancel();
    await _player.dispose();
    try {
      await _recorder?.dispose();
    } catch (_) {}
    await _micPcmController.close();
    await _amplitudeController.close();
  }
}
