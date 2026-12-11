import 'dart:convert';
import 'dart:math' as math;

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
/// on Android/iOS, with a deterministic constant-height vector fallback for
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

class _VelaSailboatStageState extends State<VelaSailboatStage> with WidgetsBindingObserver {
  bool _tabActive = true;
  bool _foreground = true;
  bool get _visible => _tabActive && _foreground;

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
    if (_canUseNativeWebGL) {
      _initWebView();
    }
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
        ..setBackgroundColor(isDark ? VelaPalette.nocturne.canvas : VelaPalette.porcelain.canvas)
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
      OrbState.connecting || OrbState.thinking || OrbState.reconnecting =>
        'thinking',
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
    ctrl.runJavaScript('window.velaUpdateState && window.velaUpdateState($payload);');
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
    final showWebGL = _webController != null && !_webFailed;

    return Semantics(
      button: widget.onTap != null,
      label: widget.semanticLabel ?? 'Vela 帆船主视觉，轻触开始或切换对话',
      child: SizedBox(
        height: stageHeight,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Instant theme-matched fallback (also active in widget tests / desktop / reduced motion)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: CustomPaint(
                painter: _FallbackHorizonSailPainter(
                  isDark: p.isDark,
                  canvasBg: p.canvas,
                  orbState: widget.orbState,
                  isActive: widget.isActiveSession,
                ),
              ),
            ),

            // Live 3-layer Three.js r170 WebGL2 stage on Android / iOS
            if (showWebGL)
              AnimatedOpacity(
                duration: VelaMotion.resolve(
                  context,
                  const Duration(milliseconds: 220),
                ),
                opacity: _webReady ? 1.0 : 0.0,
                child: WebViewWidget(controller: _webController!),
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

/// Clean architectural vector fallback for headless tests, Windows desktop,
/// and Web — matches the exact 3-layer silhouette (distant stars, left/right
/// coastal basalt cliffs, central woven twin-sail yacht & dark mirror reflection).
class _FallbackHorizonSailPainter extends CustomPainter {
  const _FallbackHorizonSailPainter({
    required this.isDark,
    required this.canvasBg,
    required this.orbState,
    required this.isActive,
  });

  final bool isDark;
  final Color canvasBg;
  final OrbState orbState;
  final bool isActive;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w * 0.5;
    final waterY = h * 0.76;

    canvas.drawRect(Offset.zero & size, Paint()..color = canvasBg);

    // 1. Subtle central twilight / sea-mist glow behind the sailboat
    final mistPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0, 0.12),
        radius: 0.62,
        colors: isDark
            ? const [Color(0xFF1A2521), Color(0x000A0B0A)]
            : const [Color(0xFFE7ECE9), Color(0x00F3F3EE)],
      ).createShader(Rect.fromLTWH(0, 0, w, waterY + 24));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, waterY + 24), mistPaint);

    // 2. Crisp 4-point Opal micro-diamond stars in Dark mode
    if (isDark) {
      const stars = <(double, double, double)>[
        (0.24, 0.22, 2.2),
        (0.32, 0.34, 1.5),
        (0.64, 0.18, 2.3),
        (0.72, 0.28, 1.8),
        (0.75, 0.27, 1.2),
        (0.82, 0.16, 2.0),
        (0.18, 0.36, 1.4),
        (0.68, 0.42, 1.5),
        (0.41, 0.15, 1.7),
      ];
      final starPaint = Paint()..color = const Color(0xE6FFFFFF);
      for (final (sx, sy, r) in stars) {
        final px = w * sx;
        final py = h * sy;
        final path = Path()
          ..moveTo(px, py - r)
          ..lineTo(px + r * 0.35, py - r * 0.35)
          ..lineTo(px + r, py)
          ..lineTo(px + r * 0.35, py + r * 0.35)
          ..lineTo(px, py + r)
          ..lineTo(px - r * 0.35, py + r * 0.35)
          ..lineTo(px - r, py)
          ..lineTo(px - r * 0.35, py - r * 0.35)
          ..close();
        canvas.drawPath(path, starPaint);
      }
    }

    // 3. Left & Right sculpted coastal basalt headlands framing the central bay
    final cliffColor = isDark
        ? const Color(0xFF171E1C)
        : const Color(0xFFE3E7E2);
    final leftCliff = Path()
      ..moveTo(0, waterY)
      ..lineTo(0, h * 0.34)
      ..lineTo(w * 0.11, h * 0.44)
      ..lineTo(w * 0.18, h * 0.58)
      ..lineTo(w * 0.27, waterY)
      ..close();
    final rightCliff = Path()
      ..moveTo(w, waterY)
      ..lineTo(w, h * 0.38)
      ..lineTo(w * 0.89, h * 0.50)
      ..lineTo(w * 0.78, h * 0.62)
      ..lineTo(w * 0.70, waterY)
      ..close();
    canvas.drawPath(leftCliff, Paint()..color = cliffColor);
    canvas.drawPath(rightCliff, Paint()..color = cliffColor);

    // 4. Central 3/4 twin-sail woven yacht silhouette
    final sailTopY = h * 0.08;
    final boomY = waterY - 14;
    final jibPath = Path()
      ..moveTo(cx - 2, sailTopY + 18)
      ..quadraticBezierTo(cx - 38, h * 0.44, cx - 56, boomY - 2)
      ..quadraticBezierTo(cx - 28, boomY - 8, cx - 3, boomY - 2)
      ..close();
    final mainPath = Path()
      ..moveTo(cx + 2, sailTopY)
      ..quadraticBezierTo(cx + 48, h * 0.36, cx + 64, boomY)
      ..quadraticBezierTo(cx + 32, boomY - 6, cx + 3, boomY - 1)
      ..close();

    canvas.drawPath(
      jibPath,
      Paint()
        ..color = isDark ? const Color(0xFF5D9B8D) : const Color(0xFFAED3C8),
    );
    canvas.drawPath(
      mainPath,
      Paint()
        ..color = isDark ? const Color(0xFFC8BCA6) : const Color(0xFFECE7DC),
    );

    // Subtle batten seams on mainsail
    final seamPaint = Paint()
      ..color = (isDark ? const Color(0xFF5A554A) : const Color(0xFFC2BDB2))
          .withValues(alpha: 0.55)
      ..strokeWidth = 0.9;
    for (var i = 1; i <= 4; i++) {
      final frac = i / 5.0;
      final sy = sailTopY + (boomY - sailTopY) * frac;
      final sw = 58 * math.pow(frac, 0.85);
      canvas.drawLine(Offset(cx + 3, sy), Offset(cx + 3 + sw, sy), seamPaint);
    }

    // Brushed mast & crescent hull
    canvas.drawLine(
      Offset(cx, sailTopY - 2),
      Offset(cx, waterY - 4),
      Paint()
        ..color = isDark ? const Color(0xFF88928E) : const Color(0xFFB5B2A8)
        ..strokeWidth = 1.6,
    );
    final hull = Path()
      ..moveTo(cx - 72, waterY - 6)
      ..quadraticBezierTo(cx, waterY - 1, cx + 70, waterY - 6)
      ..quadraticBezierTo(cx + 36, waterY + 7, cx - 44, waterY + 7)
      ..close();
    canvas.drawPath(
      hull,
      Paint()
        ..color = isDark ? const Color(0xFF1F2523) : const Color(0xFFE6E5DD),
    );

    // Subtle mirror reflection & thinking glow
    final reflGlow = Paint()
      ..shader = RadialGradient(
        colors: [
          (orbState == OrbState.thinking
                  ? const Color(0xFFF0C674)
                  : (isDark ? const Color(0xFF7BC4AA) : const Color(0xFF8BBBAE)))
              .withValues(alpha: isActive ? 0.24 : 0.14),
          Colors.transparent,
        ],
      ).createShader(
        Rect.fromCenter(center: Offset(cx, waterY + 14), width: 150, height: 34),
      );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, waterY + 14), width: 150, height: 34),
      reflGlow,
    );
  }

  @override
  bool shouldRepaint(covariant _FallbackHorizonSailPainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.orbState != orbState ||
      oldDelegate.isActive != isActive;
}
