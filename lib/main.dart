import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart';

import 'screens/home_shell.dart';
import 'data/personal_service_credentials.dart';
import 'state/vela_controller.dart';
import 'theme/vela_theme.dart';
import 'widgets/vela_voyage_marks.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const VelaApp(offerFirstRun: true));
}

/// Root Vela application hosting Nocturne Ceramic & Porcelain Editorial themes
/// and the persistent [VelaController] lifecycle.
class VelaApp extends StatefulWidget {
  const VelaApp({
    super.key,
    this.controller,
    this.offerFirstRun = false,
  });

  /// Optional external controller for deterministic widget tests.
  final VelaController? controller;
  final bool offerFirstRun;

  @override
  State<VelaApp> createState() => _VelaAppState();
}

class _VelaAppState extends State<VelaApp> {
  late final VelaController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    final nativePersonal = !kIsWeb && (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.windows);
    _controller = widget.controller ?? VelaController(
      personalCredentials: nativePersonal ? const PersonalServiceCredentials() : null,
    );
    _isDark = _controller.settings.darkMode;
    _ready = _controller.isInitialized;
    _controller.addListener(_syncRoot);
    _controller.initialize();
  }

  late bool _isDark;
  late bool _ready;

  void _syncRoot() {
    final dark = _controller.settings.darkMode;
    final ready = _controller.isInitialized;
    if (dark == _isDark && ready == _ready) return;
    setState(() {
      _isDark = dark;
      _ready = ready;
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_syncRoot);
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(
      _isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    );
    return MaterialApp(
      title: 'Vela — Speaking Companion',
      debugShowCheckedModeBanner: false,
      theme: VelaTheme.light(),
      darkTheme: VelaTheme.dark(),
      themeMode: _isDark ? ThemeMode.dark : ThemeMode.light,
      themeAnimationDuration: Duration.zero,
      home: _ready
          ? HomeShell(controller: _controller, offerFirstRun: widget.offerFirstRun)
          : const _VelaHydrationView(),
    );
  }
}

class _VelaHydrationView extends StatelessWidget {
  const _VelaHydrationView();

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    return Scaffold(
      backgroundColor: p.canvas,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const VelaHarborEmptyMark(size: 92),
            const SizedBox(height: 16),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'VELA',
                  style: TextStyle(
                    fontFamily: VelaFonts.sans,
                    fontFamilyFallback: VelaFonts.cjkFallback,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2.2,
                    color: p.inkPrimary,
                  ),
                ),
                const SizedBox(width: 7),
                Container(
                  width: 7.5,
                  height: 7.5,
                  decoration: BoxDecoration(
                    color: p.vermilion,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'PREPARING HARBOR…',
              style: VelaTheme.mono(
                color: p.inkMuted,
                fontSize: 10.5,
                letterSpacing: 1.0,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
