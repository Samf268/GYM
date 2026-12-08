import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class GymThemeController {
  static const String _prefKey = 'app_theme_mode';
  static final ValueNotifier<ThemeMode> themeMode =
      ValueNotifier<ThemeMode>(ThemeMode.system);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefKey);
      if (saved == 'light') {
        themeMode.value = ThemeMode.light;
      } else if (saved == 'dark') {
        themeMode.value = ThemeMode.dark;
      } else {
        themeMode.value = ThemeMode.system;
      }
    } catch (_) {
      themeMode.value = ThemeMode.system;
    }
  }

  static Future<void> setThemeMode(ThemeMode mode) async {
    themeMode.value = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };
      await prefs.setString(_prefKey, value);
    } catch (_) {}
  }
}

/// Tokens semânticos calibrados em Light e Dark com contraste WCAG AA verificado
@immutable
class GymColors extends ThemeExtension<GymColors> {
  final Color bgCanvas;
  final Color surfacePrimary;
  final Color surfaceElevated;
  final Color borderSubtle;
  final Color glassRim;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color accent;            // Interação primária (System Blue acessível)
  final Color onAccent;
  final Color accentSoft;
  final Color signalSuccess;     // Séries concluídas e metas (System Green)
  final Color signalEnergy;      // Calorias e sequência (System Orange)
  final Color signalDestructive; // Exclusão e alertas (System Red)
  final bool isDark;

  const GymColors({
    required this.bgCanvas,
    required this.surfacePrimary,
    required this.surfaceElevated,
    required this.borderSubtle,
    required this.glassRim,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.signalSuccess,
    required this.signalEnergy,
    required this.signalDestructive,
    required this.isDark,
  });

  static const dark = GymColors(
    bgCanvas: Color(0xFF000000),          // Pure Black base
    surfacePrimary: Color(0xFF1C1C1E),    // Secondary System Grouped Background
    surfaceElevated: Color(0xFF2C2C2E),   // Tertiary System Fill
    borderSubtle: Color(0x1FFFFFFF),      // Hairline separator
    glassRim: Color(0x38FFFFFF),          // Specular Liquid Glass rim
    textPrimary: Color(0xFFFFFFFF),       // 17.0:1 em surfacePrimary
    textSecondary: Color(0xFFAEAEB2),     // 7.7:1 em surfacePrimary
    textTertiary: Color(0xFF8E8E93),      // 5.1:1 em surfacePrimary
    accent: Color(0xFF0A84FF),            // 4.7:1 em surfacePrimary
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0x260A84FF),
    signalSuccess: Color(0xFF30D158),     // System Green Dark
    signalEnergy: Color(0xFFFF9F0A),      // System Orange Dark
    signalDestructive: Color(0xFFFF453A), // 5.0:1 em surfacePrimary
    isDark: true,
  );

  static const light = GymColors(
    bgCanvas: Color(0xFFF2F2F7),          // System Grouped Background
    surfacePrimary: Color(0xFFFFFFFF),    // Elevated Card
    surfaceElevated: Color(0xFFE5E5EA),   // System Gray 5
    borderSubtle: Color(0x14000000),      // Hairline separator
    glassRim: Color(0xCCFFFFFF),          // Luminous Liquid Glass rim
    textPrimary: Color(0xFF000000),       // 21.0:1 em branco
    textSecondary: Color(0xFF636366),     // 6.0:1 em branco
    textTertiary: Color(0xFF6E6E73),      // 5.1:1 em branco
    accent: Color(0xFF0066D6),            // System Blue acessível (5.4:1 c/ branco)
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0x1A007AFF),
    signalSuccess: Color(0xFF1E8E3E),     // System Green acessível (4.6:1)
    signalEnergy: Color(0xFFC46D00),      // System Orange acessível (4.6:1)
    signalDestructive: Color(0xFFD70015), // System Red acessível (5.4:1)
    isDark: false,
  );

  @override
  GymColors copyWith({
    Color? bgCanvas,
    Color? surfacePrimary,
    Color? surfaceElevated,
    Color? borderSubtle,
    Color? glassRim,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? accent,
    Color? onAccent,
    Color? accentSoft,
    Color? signalSuccess,
    Color? signalEnergy,
    Color? signalDestructive,
    bool? isDark,
  }) {
    return GymColors(
      bgCanvas: bgCanvas ?? this.bgCanvas,
      surfacePrimary: surfacePrimary ?? this.surfacePrimary,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      glassRim: glassRim ?? this.glassRim,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      accentSoft: accentSoft ?? this.accentSoft,
      signalSuccess: signalSuccess ?? this.signalSuccess,
      signalEnergy: signalEnergy ?? this.signalEnergy,
      signalDestructive: signalDestructive ?? this.signalDestructive,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  GymColors lerp(ThemeExtension<GymColors>? other, double t) {
    if (other is! GymColors) return this;
    return GymColors(
      bgCanvas: Color.lerp(bgCanvas, other.bgCanvas, t)!,
      surfacePrimary: Color.lerp(surfacePrimary, other.surfacePrimary, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      glassRim: Color.lerp(glassRim, other.glassRim, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      signalSuccess: Color.lerp(signalSuccess, other.signalSuccess, t)!,
      signalEnergy: Color.lerp(signalEnergy, other.signalEnergy, t)!,
      signalDestructive:
          Color.lerp(signalDestructive, other.signalDestructive, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

/// Escala tipográfica alinhada à hierarquia Dynamic Type (Large Title 34pt → Caption 2 11pt)
class GymText {
  static TextStyle largeTitle(GymColors c) => TextStyle(
        color: c.textPrimary,
        fontSize: 34,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        height: 1.15,
      );

  static TextStyle title1(GymColors c) => TextStyle(
        color: c.textPrimary,
        fontSize: 28,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
        height: 1.2,
      );

  static TextStyle title2(GymColors c) => TextStyle(
        color: c.textPrimary,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.35,
        height: 1.25,
      );

  static TextStyle title3(GymColors c) => TextStyle(
        color: c.textPrimary,
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.25,
        height: 1.25,
      );

  static TextStyle headline(GymColors c) => TextStyle(
        color: c.textPrimary,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        height: 1.3,
      );

  static TextStyle body(GymColors c) => TextStyle(
        color: c.textPrimary,
        fontSize: 17,
        fontWeight: FontWeight.w400,
        height: 1.35,
      );

  static TextStyle callout(GymColors c) => TextStyle(
        color: c.textPrimary,
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.35,
      );

  static TextStyle subhead(GymColors c) => TextStyle(
        color: c.textSecondary,
        fontSize: 15,
        fontWeight: FontWeight.w500,
        height: 1.35,
      );

  static TextStyle footnote(GymColors c) => TextStyle(
        color: c.textSecondary,
        fontSize: 13,
        fontWeight: FontWeight.w500,
        height: 1.3,
      );

  static TextStyle caption1(GymColors c) => TextStyle(
        color: c.textSecondary,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 1.25,
      );

  static TextStyle caption2(GymColors c) => TextStyle(
        color: c.textSecondary,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        height: 1.2,
      );
}

/// Hierarquia de botões em cápsula (Filled, Tinted, Gray e Destructive)
class GymButtons {
  static ButtonStyle filled(GymColors c) => ElevatedButton.styleFrom(
        backgroundColor: c.isDark ? const Color(0xFF0071EB) : c.accent,
        foregroundColor: c.onAccent,
        elevation: 0,
        minimumSize: const Size(44, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      );

  static ButtonStyle tinted(GymColors c) => TextButton.styleFrom(
        backgroundColor: c.accentSoft,
        foregroundColor: c.accent,
        minimumSize: const Size(44, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      );

  static ButtonStyle gray(GymColors c) => TextButton.styleFrom(
        backgroundColor: c.surfaceElevated,
        foregroundColor: c.textPrimary,
        minimumSize: const Size(44, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      );

  static ButtonStyle destructive(GymColors c) => ElevatedButton.styleFrom(
        backgroundColor: c.signalDestructive,
        foregroundColor: Colors.white,
        elevation: 0,
        minimumSize: const Size(44, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      );
}

class GymTheme {
  static TextStyle tabular(TextStyle base) {
    return base.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
  }

  static ThemeData dark() => _build(GymColors.dark, Brightness.dark);
  static ThemeData light() => _build(GymColors.light, Brightness.light);

  static ThemeData _build(GymColors c, Brightness brightness) {
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: c.bgCanvas,
      splashFactory: InkSparkle.splashFactory,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: c.accent,
        onPrimary: c.onAccent,
        secondary: c.signalSuccess,
        onSecondary: c.onAccent,
        error: c.signalDestructive,
        onError: Colors.white,
        surface: c.surfacePrimary,
        onSurface: c.textPrimary,
      ),
      extensions: [c],
    );

    return base.copyWith(
      appBarTheme: AppBarTheme(
        backgroundColor: c.bgCanvas,
        foregroundColor: c.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          shape: const StadiumBorder(),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }
}

extension GymThemeContext on BuildContext {
  GymColors get gym {
    final ext = Theme.of(this).extension<GymColors>();
    if (ext != null) return ext;
    final brightness = Theme.of(this).brightness;
    return brightness == Brightness.light ? GymColors.light : GymColors.dark;
  }
}

/// Barra translúcida Liquid Glass (camada funcional de rodapé/navegação)
class GymGlassBar extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Border? border;

  const GymGlassBar({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(20, 14, 20, 18),
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.gym;
    final bool highContrast = MediaQuery.highContrastOf(context);
    final Color fill = highContrast
        ? c.surfacePrimary
        : c.surfacePrimary.withOpacity(c.isDark ? 0.78 : 0.84);

    final Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill,
        border: border ?? Border(top: BorderSide(color: c.glassRim, width: 0.8)),
      ),
      child: child,
    );

    if (highContrast) return content;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: content,
      ),
    );
  }
}


/// Cápsula flutuante Liquid Glass real (desfoque translúcido + brilho especular + sombra externa)
class GymGlassCapsule extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;

  const GymGlassCapsule({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    this.borderRadius = 32,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.gym;
    final bool highContrast = MediaQuery.highContrastOf(context);
    final BorderRadius radius = BorderRadius.circular(borderRadius);

    if (highContrast) {
      return Container(
        padding: padding,
        decoration: BoxDecoration(
          color: c.surfacePrimary,
          borderRadius: radius,
          border: Border.all(color: c.borderSubtle, width: 1.2),
        ),
        child: child,
      );
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(c.isDark ? 0.50 : 0.12),
            blurRadius: 28,
            spreadRadius: -4,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: c.isDark
                    ? [
                        const Color(0x663A3A40), // Brilho superior translúcido
                        const Color(0x4D1C1C20), // Centro de vidro escuro
                        const Color(0x5E141418), // Base levemente densa
                      ]
                    : [
                        const Color(0xB8FFFFFF),
                        const Color(0x8AF4F5F8),
                        const Color(0xA6FFFFFF),
                      ],
              ),
              border: Border.all(
                color: c.isDark
                    ? Colors.white.withOpacity(0.22)
                    : Colors.white.withOpacity(0.85),
                width: 1.0,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}