import 'speech_synthesizer_base.dart';
import 'speech_synthesizer_web.dart'
    if (dart.library.io) 'speech_synthesizer_io.dart' as platform_tts;

export 'speech_synthesizer_base.dart';

/// Creates the platform-appropriate [VelaSpeechSynthesizer]:
/// - Web (Chrome / Edge / Safari): native browser `window.speechSynthesis`
/// - Native IO (Android / iOS / Windows): safe no-op (Gemini Live plays 24kHz PCM)
VelaSpeechSynthesizer createPlatformSpeechSynthesizer() =>
    platform_tts.createPlatformSpeechSynthesizer();
