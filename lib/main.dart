import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart';

import 'screens/home_shell.dart';
import 'data/personal_service_credentials.dart';
import 'data/vela_licenses.dart';
import 'state/vela_controller.dart';
import 'theme/vela_theme.dart';
import 'widgets/vela_sailboat_stage.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  registerVelaThirdPartyLicenses();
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
    registerVelaThirdPartyLicenses();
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
    // Mirror TalkScreen's idle viewport, including its 44px toolbar.
    final desktop = MediaQuery.sizeOf(context).width >= 768;
    return Scaffold(
      backgroundColor: context.vela.canvas,
      body: Padding(
        padding: EdgeInsets.only(left: desktop ? 240 : 0),
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.only(
              top: desktop ? 62 : 52,
              bottom: desktop ? 24 : 86,
            ),
            child: Center(
              child: SizedBox(
                height: desktop ? 276 : 248,
                width: double.infinity,
                child: const VelaHarborFrame(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
