import 'package:flutter/material.dart';

/// Unified corner radius scale for Vela's architectural surfaces.
abstract final class VelaRadius {
  static const double card = 24.0;
  static const double module = 16.0;
  static const double input = 14.0;
  static const double pill = 999.0;
}

/// Shared motion duration tokens aligned with context and reduced-motion rules.
abstract final class VelaMotion {
  static const Duration fast = Duration(milliseconds: 120);
  static const Duration normal = Duration(milliseconds: 220);
  static const Duration gentle = Duration(milliseconds: 320);

  static Duration resolve(BuildContext context, Duration standard) {
    return MediaQuery.disableAnimationsOf(context) ? Duration.zero : standard;
  }
}

/// Bundled local font families (zero external network font requests),
/// reinforced with a clean CJK system fallback chain for crisp Chinese rendering.
abstract final class VelaFonts {
  static const String sans = 'PlusJakartaSans';
  static const String mono = 'JetBrainsMono';
  static const List<String> cjkFallback = <String>[
    'PingFang SC',
    'Microsoft YaHei',
    'Hiragino Sans GB',
    'Noto Sans CJK SC',
    'sans-serif',
  ];
}

/// High-fashion editorial ceramic color palette extension.
@immutable
class VelaPalette extends ThemeExtension<VelaPalette> {
  const VelaPalette({
    required this.isDark,
    required this.canvas,
    required this.surface1,
    required this.surface2,
    required this.surfaceElevated,
    required this.borderSubtle,
    required this.borderHighlight,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.inkMuted,
    required this.accent,
    required this.accentSoft,
    required this.cyan,
    required this.jade,
    required this.vermilion,
  });

  /// Default Nocturne Ceramic (Deep Obsidian Void + Klein Electric Cobalt).
  static const VelaPalette nocturne = VelaPalette(
    isDark: true,
    canvas: Color(0xFF090A0F),
    surface1: Color(0xFF12141C),
    surface2: Color(0xFF1A1D28),
    surfaceElevated: Color(0xFF222636),
    borderSubtle: Color(0x14FFFFFF),
    borderHighlight: Color(0x24FFFFFF),
    inkPrimary: Color(0xFFF5F6FA),
    inkSecondary: Color(0xFFA6ACC2),
    inkMuted: Color(0xFF868DA8),
    accent: Color(0xFF2E6BFF),
    accentSoft: Color(0x222E6BFF),
    cyan: Color(0xFF5CE1E6),
    jade: Color(0xFF22C58B),
    vermilion: Color(0xFFFF6B4A),
  );

  /// Porcelain Editorial (Cool Architectural Porcelain White).
  static const VelaPalette porcelain = VelaPalette(
    isDark: false,
    canvas: Color(0xFFF4F6FA),
    surface1: Color(0xFFFFFFFF),
    surface2: Color(0xFFECEFF6),
    surfaceElevated: Color(0xFFE4E8F2),
    borderSubtle: Color(0x14090A0F),
    borderHighlight: Color(0x26090A0F),
    inkPrimary: Color(0xFF0C0E14),
    inkSecondary: Color(0xFF454C61),
    inkMuted: Color(0xFF5D647A),
    accent: Color(0xFF1F57F5),
    accentSoft: Color(0x1A1F57F5),
    cyan: Color(0xFF007585),
    jade: Color(0xFF0A7850),
    vermilion: Color(0xFFC4361C),
  );

  final bool isDark;
  final Color canvas;
  final Color surface1;
  final Color surface2;
  final Color surfaceElevated;
  final Color borderSubtle;
  final Color borderHighlight;
  final Color inkPrimary;
  final Color inkSecondary;
  final Color inkMuted;
  final Color accent;
  final Color accentSoft;
  final Color cyan;
  final Color jade;
  final Color vermilion;

  /// High-contrast destructive / unread badge fill guaranteeing >= 4.8:1 with white text.
  Color get dangerFill =>
      isDark ? const Color(0xFFC9381E) : const Color(0xFFC4361C);

  @override
  VelaPalette copyWith({
    bool? isDark,
    Color? canvas,
    Color? surface1,
    Color? surface2,
    Color? surfaceElevated,
    Color? borderSubtle,
    Color? borderHighlight,
    Color? inkPrimary,
    Color? inkSecondary,
    Color? inkMuted,
    Color? accent,
    Color? accentSoft,
    Color? cyan,
    Color? jade,
    Color? vermilion,
  }) {
    return VelaPalette(
      isDark: isDark ?? this.isDark,
      canvas: canvas ?? this.canvas,
      surface1: surface1 ?? this.surface1,
      surface2: surface2 ?? this.surface2,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      borderHighlight: borderHighlight ?? this.borderHighlight,
      inkPrimary: inkPrimary ?? this.inkPrimary,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      inkMuted: inkMuted ?? this.inkMuted,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      cyan: cyan ?? this.cyan,
      jade: jade ?? this.jade,
      vermilion: vermilion ?? this.vermilion,
    );
  }

  @override
  VelaPalette lerp(ThemeExtension<VelaPalette>? other, double t) {
    if (other is! VelaPalette) return this;
    return VelaPalette(
      isDark: t < 0.5 ? isDark : other.isDark,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface1: Color.lerp(surface1, other.surface1, t)!,
      surface2: Color.lerp(surface2, other.surface2, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      borderHighlight: Color.lerp(borderHighlight, other.borderHighlight, t)!,
      inkPrimary: Color.lerp(inkPrimary, other.inkPrimary, t)!,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      cyan: Color.lerp(cyan, other.cyan, t)!,
      jade: Color.lerp(jade, other.jade, t)!,
      vermilion: Color.lerp(vermilion, other.vermilion, t)!,
    );
  }
}

/// Vela Theme builder producing Nocturne Ceramic and Porcelain Editorial themes.
abstract final class VelaTheme {
  static ThemeData dark() => _buildTheme(VelaPalette.nocturne);

  static ThemeData light() => _buildTheme(VelaPalette.porcelain);

  /// Precision monospace text style for timers, telemetry, counts, and phonetics.
  static TextStyle mono({
    required Color color,
    double fontSize = 12,
    FontWeight fontWeight = FontWeight.w500,
    double letterSpacing = 0.2,
    double? height,
  }) {
    return TextStyle(
      fontFamily: VelaFonts.mono,
      fontFamilyFallback: VelaFonts.cjkFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      letterSpacing: letterSpacing,
      height: height,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  static TextTheme _buildTextTheme(VelaPalette p) {
    return TextTheme(
      displayLarge: TextStyle(
        fontFamily: VelaFonts.sans,
        fontFamilyFallback: VelaFonts.cjkFallback,
        fontSize: 40,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.4,
        height: 1.08,
        color: p.inkPrimary,
      ),
      displayMedium: TextStyle(
        fontFamily: VelaFonts.sans,
        fontFamilyFallback: VelaFonts.cjkFallback,
        fontSize: 32,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.0,
        height: 1.12,
        color: p.inkPrimary,
      ),
      headlineLarge: TextStyle(
        fontFamily: VelaFonts.sans,
        fontFamilyFallback: VelaFonts.cjkFallback,
        fontSize: 26,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.7,
        height: 1.18,
        color: p.inkPrimary,
      ),
      headlineMedium: TextStyle(
        fontFamily: VelaFonts.sans,
        fontFamilyFallback: VelaFonts.cjkFallback,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
        height: 1.22,
        color: p.inkPrimary,
      ),
      headlineSmall: TextStyle(
        fontFamily: VelaFonts.sans,
        fontFamilyFallback: VelaFonts.cjkFallback,
        fontSize: 18,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.35,
        height: 1.28,
        color: p.inkPrimary,
      ),
      titleLarge: TextStyle(
        fontFamily: VelaFonts.sans,
        fontFamilyFallback: VelaFonts.cjkFallback,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.25,
        height: 1.32,
        color: p.inkPrimary,
      ),
      titleMedium: TextStyle(
        fontFamily: VelaFonts.sans,
        fontFamilyFallback: VelaFonts.cjkFallback,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        height: 1.35,
        color: p.inkPrimary,
      ),
      titleSmall: TextStyle(
        fontFamily: VelaFonts.sans,
        fontFamilyFallback: VelaFonts.cjkFallback,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.0,
        height: 1.35,
        color: p.inkSecondary,
      ),
      bodyLarge: TextStyle(
        fontFamily: VelaFonts.sans,
        fontFamilyFallback: VelaFonts.cjkFallback,
        fontSize: 15,
        fontWeight: FontWeight.w400,
        letterSpacing: -0.05,
        height: 1.52,
        color: p.inkPrimary,
      ),
      bodyMedium: TextStyle(
        fontFamily: VelaFonts.sans,
        fontFamilyFallback: VelaFonts.cjkFallback,
        fontSize: 14,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.0,
        height: 1.5,
        color: p.inkSecondary,
      ),
      bodySmall: TextStyle(
        fontFamily: VelaFonts.sans,
        fontFamilyFallback: VelaFonts.cjkFallback,
        fontSize: 12,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.05,
        height: 1.45,
        color: p.inkMuted,
      ),
      labelLarge: TextStyle(
        fontFamily: VelaFonts.sans,
        fontFamilyFallback: VelaFonts.cjkFallback,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        height: 1.2,
        color: p.inkPrimary,
      ),
      labelMedium: TextStyle(
        fontFamily: VelaFonts.mono,
        fontFamilyFallback: VelaFonts.cjkFallback,
        fontSize: 11,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.55,
        height: 1.2,
        color: p.inkSecondary,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      labelSmall: TextStyle(
        fontFamily: VelaFonts.mono,
        fontFamilyFallback: VelaFonts.cjkFallback,
        fontSize: 10,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.7,
        height: 1.2,
        color: p.inkMuted,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }

  static ThemeData _buildTheme(VelaPalette p) {
    final brightness = p.isDark ? Brightness.dark : Brightness.light;
    final textTheme = _buildTextTheme(p);

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: p.accent,
      onPrimary: const Color(0xFFFFFFFF),
      primaryContainer: p.accentSoft,
      onPrimaryContainer: p.inkPrimary,
      secondary: p.cyan,
      onSecondary: const Color(0xFF090A0F),
      secondaryContainer: p.surface2,
      onSecondaryContainer: p.inkPrimary,
      tertiary: p.jade,
      onTertiary: const Color(0xFF090A0F),
      error: p.vermilion,
      onError: const Color(0xFFFFFFFF),
      surface: p.surface1,
      onSurface: p.inkPrimary,
      surfaceContainerLowest: p.canvas,
      surfaceContainerLow: p.surface1,
      surfaceContainer: p.surface2,
      surfaceContainerHigh: p.surfaceElevated,
      surfaceContainerHighest: p.surfaceElevated,
      onSurfaceVariant: p.inkSecondary,
      outline: p.borderSubtle,
      outlineVariant: p.borderHighlight,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: p.isDark
          ? VelaPalette.porcelain.surface1
          : VelaPalette.nocturne.surface1,
      onInverseSurface: p.isDark
          ? VelaPalette.porcelain.inkPrimary
          : VelaPalette.nocturne.inkPrimary,
      inversePrimary: p.cyan,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: VelaFonts.sans,
      fontFamilyFallback: VelaFonts.cjkFallback,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: p.canvas,
      canvasColor: p.canvas,
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[p],
      appBarTheme: AppBarTheme(
        backgroundColor: p.canvas,
        foregroundColor: p.inkPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.headlineSmall,
      ),
      cardTheme: CardThemeData(
        color: p.surface1,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VelaRadius.card),
          side: BorderSide(color: p.borderSubtle, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: p.borderSubtle,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surface2,
        hintStyle: textTheme.bodyMedium?.copyWith(color: p.inkMuted),
        labelStyle: textTheme.bodyMedium?.copyWith(color: p.inkSecondary),
        helperStyle: textTheme.bodySmall?.copyWith(color: p.inkMuted),
        helperMaxLines: 3,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VelaRadius.input),
          borderSide: BorderSide(color: p.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VelaRadius.input),
          borderSide: BorderSide(color: p.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VelaRadius.input),
          borderSide: BorderSide(color: p.accent, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VelaRadius.input),
          borderSide: BorderSide(color: p.vermilion, width: 1.2),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.accent,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(VelaRadius.pill),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.inkPrimary,
          side: BorderSide(color: p.borderHighlight),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(VelaRadius.pill),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.accent,
          textStyle: textTheme.labelLarge,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(VelaRadius.pill),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.surface2,
        selectedColor: p.accentSoft,
        side: BorderSide(color: p.borderSubtle),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VelaRadius.pill),
        ),
        labelStyle: textTheme.labelMedium?.copyWith(color: p.inkPrimary),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface1,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VelaRadius.card),
          side: BorderSide(color: p.borderHighlight),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface1,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(VelaRadius.card),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.surfaceElevated,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: p.inkPrimary),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VelaRadius.module),
          side: BorderSide(color: p.borderHighlight),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return p.inkMuted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return p.accent;
          return p.surface2;
        }),
        trackOutlineColor: WidgetStateProperty.all(p.borderSubtle),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: p.accent,
        inactiveTrackColor: p.surface2,
        thumbColor: p.cyan,
        overlayColor: p.accentSoft,
      ),
    );
  }
}

/// Concise extension for accessing the active [VelaPalette] from any widget.
extension VelaPaletteContext on BuildContext {
  VelaPalette get vela =>
      Theme.of(this).extension<VelaPalette>() ?? VelaPalette.nocturne;
}
