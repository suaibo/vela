import 'dart:convert';

import 'package:flutter/foundation.dart'
    show TargetPlatform, ValueListenable, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/vela_models.dart';
import '../theme/vela_theme.dart';
import 'vela_stage_asset_server.dart';

/// Constant-height 3-layer 3D Sailboat Stage ("三层纵深实景帆船舞台"):
/// - Layer 1 (Foreground): 1024px matte woven-sailcloth 3D yacht + teak deck + rigging + mirror water
/// - Layer 2 (Midground): 512px fractured volcanic basalt harbor cliffs framing the channel
/// - Layer 3 (Far Sky): Velvety twilight sea-mist sky + Opal 4-point L->R drifting starfield
///
/// Renders via hardware-accelerated local Three.js r170 WebGL2 (`WebViewWidget`)
/// on Android/iOS, with the same pre-rendered idle frame during loading and on
/// desktop, Web, reduced-motion, and headless widget tests.
class VelaSailboatStage extends StatefulWidget {
  const VelaSailboatStage({
    super.key,
    required this.orbState,
    required this.amplitude,
    required this.isActiveSession,
    required this.isDesktop,
    this.wordInfusedToken = 0,
    this.statusLabel,
    this.onTap,
    this.semanticLabel,
  });

  final OrbState orbState;
  final ValueListenable<double> amplitude;
  final bool isActiveSession;
  final bool isDesktop;

  /// Increment whenever a target vocabulary word naturally surfaces in chat
  /// to trigger the pale-gold bioluminescent water ripple.
  final int wordInfusedToken;

  /// Optional quiet status caption rendered along the bottom water edge during
  /// active voice sessions (e.g. "Vela 正在回应", "正在收听…").
  final String? statusLabel;

  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  State<VelaSailboatStage> createState() => _VelaSailboatStageState();
}

class _VelaSailboatStageState extends State<VelaSailboatStage>
    with WidgetsBindingObserver {
  bool _tabActive = true;
  bool _foreground = true;
  bool _reduceMotion = false;
  bool _started = false;
  bool get _visible => _tabActive && _foreground && !_reduceMotion;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_foreground == active) return;
    _foreground = active;
    _pushStateToWeb(force: true);
  }

  WebViewController? _webController;
  bool _webReady = false;
  bool _webFailed = false;
  bool? _lastSentDark;
  String? _lastSentMode;
  int _lastSentDropToken = 0;
  int _lastVoicePushMs = 0;

  bool get _canUseNativeWebGL {
    if (kIsWeb) return false;
    final mobile =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (!mobile) return false;
    return WebViewPlatform.instance != null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    widget.amplitude.addListener(_onVoice);
  }

  void _onVoice() {
    if (_visible && _webReady && !_webFailed) _pushStateToWeb();
  }

  @override
  void dispose() {
    widget.amplitude.removeListener(_onVoice);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _initWebView() async {
    final baseUri = await VelaStageAssetServer.ensureStarted();
    if (!mounted) return;
    if (baseUri == null) {
      setState(() => _webFailed = true);
      return;
    }

    try {
      final isDark = context.vela.isDark;
      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(
          isDark ? VelaPalette.nocturne.canvas : VelaPalette.porcelain.canvas,
        )
        ..addJavaScriptChannel(
          'VelaStageChannel',
          onMessageReceived: (JavaScriptMessage msg) {
            if (!mounted) return;
            if (msg.message == 'ready') {
              setState(() => _webReady = true);
              _pushStateToWeb(force: true);
            } else if (msg.message == 'tap') {
              widget.onTap?.call();
            } else if (msg.message == 'error') {
              setState(() => _webFailed = true);
            }
          },
        )
        ..setNavigationDelegate(
          NavigationDelegate(
            onWebResourceError: (_) {
              if (mounted && !_webReady) {
                setState(() => _webFailed = true);
              }
            },
          ),
        );

      final uriWithTheme = baseUri.replace(
        queryParameters: <String, String>{'theme': isDark ? 'dark' : 'light'},
      );
      await controller.loadRequest(uriWithTheme);
      if (!mounted) return;
      setState(() => _webController = controller);
    } catch (_) {
      if (mounted) {
        setState(() => _webFailed = true);
      }
    }
  }

  String _stageModeString() {
    if (!widget.isActiveSession) return 'idle';
    return switch (widget.orbState) {
      OrbState.idle => 'idle',
      OrbState.connecting ||
      OrbState.thinking ||
      OrbState.reconnecting => 'thinking',
      OrbState.listening => 'listening',
      OrbState.speaking => 'speaking',
    };
  }

  void _pushStateToWeb({bool force = false}) {
    final ctrl = _webController;
    if (ctrl == null || !_webReady || _webFailed || !mounted) return;
    if (!_visible && !force) return;

    final isDark = context.vela.isDark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final mode = _stageModeString();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final voiceDue = nowMs - _lastVoicePushMs >= 55;
    final dropChanged = widget.wordInfusedToken != _lastSentDropToken;
    final stateChanged =
        force ||
        _lastSentDark != isDark ||
        _lastSentMode != mode ||
        dropChanged;

    if (!stateChanged && !voiceDue) return;

    if (_lastSentDark != isDark) {
      ctrl.setBackgroundColor(
        isDark ? VelaPalette.nocturne.canvas : VelaPalette.porcelain.canvas,
      );
    }

    _lastSentDark = isDark;
    _lastSentMode = mode;
    _lastSentDropToken = widget.wordInfusedToken;
    _lastVoicePushMs = nowMs;

    final payload = jsonEncode(<String, Object>{
      'dark': isDark,
      'mode': mode,
      'voice': widget.amplitude.value.clamp(0.0, 1.0),
      'dropToken': widget.wordInfusedToken,
      'reduceMotion': reduceMotion,
      'visible': _visible,
    });
    ctrl.runJavaScript(
      'window.velaUpdateState && window.velaUpdateState($payload);',
    );
  }

  @override
  void didUpdateWidget(covariant VelaSailboatStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.amplitude != widget.amplitude) {
      oldWidget.amplitude.removeListener(_onVoice);
      widget.amplitude.addListener(_onVoice);
    }
    _pushStateToWeb();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tabActive = TickerMode.of(context);
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!_started && !_reduceMotion && _canUseNativeWebGL) {
      _started = true;
      _initWebView();
    }
    _pushStateToWeb(force: true);
  }

  Color _dotColor(VelaPalette p) {
    return switch (widget.orbState) {
      OrbState.listening || OrbState.reconnecting => p.vermilion,
      OrbState.thinking || OrbState.connecting =>
        p.isDark ? const Color(0xFFF0C674) : const Color(0xFFD4A146),
      OrbState.speaking => p.markerInk,
      OrbState.idle => p.inkMuted,
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    // Locked constant physical stage height across Idle / Listening / Thinking / Speaking
    final stageHeight = widget.isDesktop ? 276.0 : 248.0;
    final showWebGL = _webController != null && !_webFailed && !_reduceMotion;

    return Semantics(
      button: widget.onTap != null,
      label: widget.semanticLabel ?? 'Vela 帆船主视觉，轻触开始或切换对话',
      child: SizedBox(
        height: stageHeight,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            VelaHarborFrame(
              onTap: widget.onTap,
              live: showWebGL
                  ? WebViewWidget(controller: _webController!)
                  : null,
              ready: showWebGL && _webReady,
            ),
            // Quiet bottom status caption during active call (matches prototype .voice-state-row)
            if (widget.isActiveSession &&
                widget.statusLabel != null &&
                widget.statusLabel!.isNotEmpty)
              Positioned(
                left: 16,
                right: 16,
                bottom: 8,
                child: IgnorePointer(
                  child: Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: _dotColor(p),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            widget.statusLabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: VelaFonts.sans,
                              fontFamilyFallback: VelaFonts.cjkFallback,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: p.inkMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The camera has a fixed vertical field of view. Crop horizontally rather
/// than resizing the ship as the phone width changes.
class VelaHarborFrame extends StatelessWidget {
  const VelaHarborFrame({super.key, this.live, this.ready = false, this.onTap});

  final Widget? live;
  final bool ready;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.vela;
    final reveal = live != null && ready;
    return LayoutBuilder(
      builder: (context, bounds) {
        final height = bounds.maxHeight;
        return Center(
          child: SizedBox(
            width: height * 540 / 248,
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (live != null) IgnorePointer(ignoring: !reveal, child: live),
                // Keep the platform surface painting behind an opaque cover.
                // Crossfade only after WebGL has actually submitted its frame.
                IgnorePointer(
                  ignoring: reveal,
                  child: AnimatedOpacity(
                    opacity: reveal ? 0 : 1,
                    duration: reveal
                        ? VelaMotion.resolve(
                            context,
                            const Duration(milliseconds: 220),
                          )
                        : Duration.zero,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onTap,
                      child: ColoredBox(
                        color: p.canvas,
                        child: Image.asset(
                          p.isDark
                              ? 'assets/stage/harbor-dark.png'
                              : 'assets/stage/harbor-light.png',
                          fit: BoxFit.fitHeight,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ),
                  ),
                ),
                if (bounds.maxWidth > height * 1.8)
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            p.canvas,
                            p.canvas.withAlpha(0),
                            p.canvas.withAlpha(0),
                            p.canvas,
                          ],
                          stops: const [0, 0.16, 0.84, 1],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
