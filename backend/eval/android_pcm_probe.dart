// Run as an Android profile entry point in an isolated QA application.
// Uses synthetic silence only. No microphone, network or user data.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:vela/services/audio_player_io.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final status = ValueNotifier<String>('Testing AudioTrack…');
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: ValueListenableBuilder<String>(
          valueListenable: status,
          builder: (_, value, child) => Text(value),
        ),
      ),
    ),
  );
  const channel = MethodChannel('com.vela.speak.vela/pcm_player');
  final player = AndroidStreamPcmPlayer();
  Future<Map<String, dynamic>> stats() async =>
      (await channel.invokeMapMethod<String, dynamic>('stats'))!;
  try {
    await player.unlock();
    await channel.invokeMethod<void>('resetStats');
    await player.enqueuePcm24k(Uint8List(96000));
    await Future<void>.delayed(const Duration(milliseconds: 140));
    await player.interrupt();
    await Future<void>.delayed(const Duration(milliseconds: 240));
    final stopped = await stats();
    await player.enqueuePcm24k(Uint8List(28800));
    await Future<void>.delayed(const Duration(milliseconds: 950));
    final resumed = await stats();
    final ok = stopped['queuedBytes'] == 0 &&
        stopped['writtenMs'] > 0 &&
        stopped['writtenMs'] < 2000 &&
        resumed['queuedBytes'] == 0 &&
        resumed['playedMs'] == 600;
    status.value = '${ok ? "PASS" : "FAIL"}\nStop: $stopped\nResume: $resumed';
  } catch (error) {
    status.value = 'FAIL: $error';
  } finally {
    await player.dispose();
  }
}
