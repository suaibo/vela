import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'speech_synthesizer_base.dart';

VelaSpeechSynthesizer createPlatformSpeechSynthesizer() =>
    WebSpeechSynthesizer();

/// Native browser Web Speech API (`window.speechSynthesis`) engine hardened for
/// Windows 11 Chrome/Edge (including mainland China networks where cloud voices
/// like `Google US English` fail silently without a proxy).
class WebSpeechSynthesizer implements VelaSpeechSynthesizer {
  static const Set<String> _malePersonas = <String>{
    'puck',
    'fenrir',
    'charon',
  };

  /// Curated local-first female English voices (Windows SAPI / macOS / Edge).
  static const List<String> _preferredLocalFemaleVoices = <String>[
    'microsoft aria',
    'microsoft jenny',
    'microsoft emma',
    'microsoft zira',
    'samantha',
    'karen',
    'victoria',
  ];

  /// Curated local-first male English voices (Windows SAPI / macOS / Edge).
  static const List<String> _preferredLocalMaleVoices = <String>[
    'microsoft guy',
    'microsoft andrew',
    'microsoft ryan',
    'microsoft david',
    'microsoft mark',
    'daniel',
    'alex',
  ];

  /// Cloud fallback voice names used ONLY when the OS exposes zero local English voices.
  static const List<String> _preferredCloudFemaleVoices = <String>[
    'google us english',
    'google uk english female',
  ];

  static const List<String> _preferredCloudMaleVoices = <String>[
    'google uk english male',
    'google us english',
  ];

  List<web.SpeechSynthesisVoice> _cachedVoices = <web.SpeechSynthesisVoice>[];

  // Strong reference retained until onend/onerror/stop to prevent Chrome GC
  // from dropping SpeechSynthesisUtterance event callbacks mid-sentence.
  web.SpeechSynthesisUtterance? _activeUtterance;
  Timer? _cancelDelayTimer;
  Timer? _safetyTimer;
  int _generation = 0;
  bool _voicesHooked = false;
  bool _isSpeaking = false;
  bool _disposed = false;

  web.SpeechSynthesis? _getSynth() {
    if (_disposed) return null;
    try {
      return web.window.speechSynthesis;
    } catch (_) {
      return null;
    }
  }

  @override
  bool get isSupported => _getSynth() != null;

  @override
  bool get isSpeaking => _isSpeaking;

  void _refreshVoices() {
    final synth = _getSynth();
    if (synth == null) return;
    try {
      _cachedVoices = synth.getVoices().toDart;
    } catch (_) {}
  }

  @override
  void prime() {
    final synth = _getSynth();
    if (synth == null) return;
    try {
      if (!_voicesHooked) {
        _voicesHooked = true;
        synth.onvoiceschanged = ((web.Event _) {
          _refreshVoices();
        }).toJS;
      }
      _refreshVoices();
      if (!synth.speaking) {
        synth.resume();
      }
    } catch (_) {}
  }

  web.SpeechSynthesisVoice? _matchFromPool(
    List<web.SpeechSynthesisVoice> pool,
    List<String> preferredNames,
  ) {
    if (pool.isEmpty) return null;

    // 1. Named persona preference
    for (final target in preferredNames) {
      for (final voice in pool) {
        if (voice.name.toLowerCase().contains(target)) {
          return voice;
        }
      }
    }

    // 2. en-US
    for (final voice in pool) {
      final lang = voice.lang.toLowerCase().replaceAll('_', '-');
      if (lang == 'en-us' || lang.startsWith('en-us-')) {
        return voice;
      }
    }

    // 3. en-GB
    for (final voice in pool) {
      final lang = voice.lang.toLowerCase().replaceAll('_', '-');
      if (lang == 'en-gb' || lang.startsWith('en-gb-')) {
        return voice;
      }
    }

    // 4. Any English voice
    for (final voice in pool) {
      final lang = voice.lang.toLowerCase();
      if (lang == 'en' || lang.startsWith('en-') || lang.startsWith('en_')) {
        return voice;
      }
    }

    return null;
  }

  /// Priority 1: Local OS SAPI/AVSpeech English voices (`localService == true`)
  /// so Windows Chrome in China speaks instantaneously without proxy failures.
  /// Priority 2: Remote/cloud English voices ONLY when no local voice exists.
  web.SpeechSynthesisVoice? _pickBestVoice(String voicePersona) {
    if (_cachedVoices.isEmpty) {
      _refreshVoices();
    }
    if (_cachedVoices.isEmpty) return null;

    final isMale = _malePersonas.contains(voicePersona.trim().toLowerCase());

    final localVoices = _cachedVoices
        .where((v) => v.localService)
        .toList(growable: false);
    final localMatch = _matchFromPool(
      localVoices,
      isMale ? _preferredLocalMaleVoices : _preferredLocalFemaleVoices,
    );
    if (localMatch != null) return localMatch;

    final remoteVoices = _cachedVoices
        .where((v) => !v.localService)
        .toList(growable: false);
    return _matchFromPool(
      remoteVoices,
      isMale ? _preferredCloudMaleVoices : _preferredCloudFemaleVoices,
    );
  }

  @override
  Future<void> speak(
    String text, {
    required String voicePersona,
    double rate = 1.0,
    VoidCallback? onStart,
    VoidCallback? onComplete,
  }) async {
    final cleaned = text.trim();
    if (_disposed || cleaned.isEmpty) {
      onComplete?.call();
      return;
    }

    final synth = _getSynth();
    if (synth == null) {
      onComplete?.call();
      return;
    }

    final gen = ++_generation;
    _cancelDelayTimer?.cancel();
    _cancelDelayTimer = null;
    _safetyTimer?.cancel();
    _safetyTimer = null;
    _activeUtterance = null;

    final completer = Completer<void>();
    var finished = false;
    var didRetryDefault = false;

    void finish() {
      if (finished) return;
      finished = true;
      if (_generation == gen) {
        _cancelDelayTimer?.cancel();
        _cancelDelayTimer = null;
        _safetyTimer?.cancel();
        _safetyTimer = null;
        _activeUtterance = null;
        _isSpeaking = false;
      }
      onComplete?.call();
      if (!completer.isCompleted) {
        completer.complete();
      }
    }

    void dispatchUtterance({required bool useSystemDefaultOnly}) {
      if (_disposed || _generation != gen) {
        finish();
        return;
      }
      try {
        final utterance = web.SpeechSynthesisUtterance(cleaned);
        utterance.lang = 'en-US';
        utterance.rate = rate.clamp(0.7, 1.4);
        utterance.pitch = 1.0;
        utterance.volume = 1.0;

        web.SpeechSynthesisVoice? selectedVoice;
        if (!useSystemDefaultOnly) {
          selectedVoice = _pickBestVoice(voicePersona);
          if (selectedVoice != null) {
            utterance.voice = selectedVoice;
            if (selectedVoice.lang.isNotEmpty) {
              utterance.lang = selectedVoice.lang;
            }
          }
        }

        final isCloudVoice =
            selectedVoice != null && !selectedVoice.localService;

        _activeUtterance = utterance;
        _isSpeaking = true;

        utterance.onstart = ((web.Event _) {
          if (_generation == gen && !_disposed) {
            onStart?.call();
          }
        }).toJS;

        utterance.onend = ((web.Event _) {
          finish();
        }).toJS;

        utterance.onerror = ((web.Event _) {
          // If a cloud voice failed (e.g. Google US English blocked without proxy),
          // automatically fall back once to system default en-US voice.
          if (isCloudVoice && !didRetryDefault && _generation == gen) {
            didRetryDefault = true;
            dispatchUtterance(useSystemDefaultOnly: true);
            return;
          }
          finish();
        }).toJS;

        // Safety timeout so headless/muted environments never hang OrbState.speaking.
        _safetyTimer?.cancel();
        final timeoutMs = (cleaned.length * 140).clamp(6000, 35000);
        _safetyTimer = Timer(Duration(milliseconds: timeoutMs), finish);

        synth.speak(_activeUtterance!);
        synth.resume();
      } catch (_) {
        finish();
      }
    }

    try {
      prime();

      // Windows Chromium quirk: calling synth.cancel() right before synth.speak()
      // when nothing is speaking can silently swallow the first utterance!
      // Only cancel when actually speaking/pending, then yield 45ms before speaking.
      final needsCancel = synth.speaking || synth.pending;
      if (needsCancel) {
        synth.cancel();
        _isSpeaking = true;
        _cancelDelayTimer = Timer(const Duration(milliseconds: 45), () {
          dispatchUtterance(useSystemDefaultOnly: false);
        });
      } else {
        dispatchUtterance(useSystemDefaultOnly: false);
      }
    } catch (_) {
      finish();
    }

    return completer.future;
  }

  @override
  Future<void> stop() async {
    _generation += 1;
    _cancelDelayTimer?.cancel();
    _cancelDelayTimer = null;
    _safetyTimer?.cancel();
    _safetyTimer = null;
    _activeUtterance = null;
    _isSpeaking = false;
    final synth = _getSynth();
    if (synth == null) return;
    try {
      if (synth.speaking || synth.pending) {
        synth.cancel();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _generation += 1;
    _cancelDelayTimer?.cancel();
    _cancelDelayTimer = null;
    _safetyTimer?.cancel();
    _safetyTimer = null;
    _activeUtterance = null;
    _isSpeaking = false;
    try {
      final synth = web.window.speechSynthesis;
      if (synth.speaking || synth.pending) {
        synth.cancel();
      }
    } catch (_) {}
  }
}
