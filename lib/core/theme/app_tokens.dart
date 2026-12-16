import 'package:material_ui/material_ui.dart';

class AppRadii {
  static const double card = 24;
  static const double control = 14;
  static const double sheet = 28;
  static const double pill = 999;
}

class AppSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
}

class AppMotion {
  static const Duration fast = Duration(milliseconds: 180);
  static const Duration standard = Duration(milliseconds: 220);
  static const Curve curve = Curves.easeOutCubic;
}

abstract final class AppShadows {
  static const List<BoxShadow> cardLight = <BoxShadow>[
    BoxShadow(color: Color(0x0A0F172A), blurRadius: 2, offset: Offset(0, 1)),
    BoxShadow(
      color: Color(0x0D0F172A),
      blurRadius: 14,
      offset: Offset(0, 5),
      spreadRadius: -6,
    ),
  ];

  static const List<BoxShadow> cardDark = <BoxShadow>[
    BoxShadow(
      color: Color(0x40000000),
      blurRadius: 18,
      offset: Offset(0, 8),
      spreadRadius: -6,
    ),
  ];

  static const List<BoxShadow> floatingLight = <BoxShadow>[
    BoxShadow(color: Color(0x140F172A), blurRadius: 24, offset: Offset(0, 8)),
    BoxShadow(color: Color(0x0A0F172A), blurRadius: 4, offset: Offset(0, 1)),
  ];

  static const List<BoxShadow> floatingDark = <BoxShadow>[
    BoxShadow(
      color: Color(0x99000000),
      blurRadius: 28,
      offset: Offset(0, 10),
      spreadRadius: -4,
    ),
    BoxShadow(color: Color(0x66000000), blurRadius: 4, offset: Offset(0, 1)),
  ];

  static List<BoxShadow> card(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? cardDark : cardLight;

  static List<BoxShadow> floating(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? floatingDark
      : floatingLight;
}

class AppTextStyles {
  static const List<String> monoFallback = <String>[
    'SF Mono',
    'Menlo',
    'Consolas',
    'Roboto Mono',
    'Courier New',
  ];

  static const List<FontFeature> tabular = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static TextStyle mono({
    double size = 13,
    FontWeight weight = FontWeight.w500,
    Color? color,
    double? height,
  }) {
    return TextStyle(
      fontFamily: 'monospace',
      fontFamilyFallback: monoFallback,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      fontFeatures: tabular,
    );
  }
}

@immutable
class LatchColors extends ThemeExtension<LatchColors> {
  const LatchColors({
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.border,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
    required this.codeBackground,
    required this.overlay,
  });

  final Color background;
  final Color surface;
  final Color surfaceRaised;
  final Color border;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accent;
  final Color onAccent;
  final Color accentSoft;
  final Color success;
  final Color warning;
  final Color danger;
  final Color info;
  final Color codeBackground;
  final Color overlay;

  bool get isDark => surface.computeLuminance() < 0.5;

  Color get surfaceInset => Color.alphaBlend(
    textPrimary.withValues(alpha: isDark ? 0.08 : 0.055),
    surfaceRaised,
  );

  Color get floatingSurface => isDark ? surfaceRaised : surface;

  Color get hairline => textPrimary.withValues(alpha: isDark ? 0.10 : 0.08);

  Color get selectionFill => Color.alphaBlend(
    textPrimary.withValues(alpha: isDark ? 0.12 : 0.075),
    surface,
  );

  static const LatchColors dark = LatchColors(
    background: Color(0xFF0B0F14),
    surface: Color(0xFF121821),
    surfaceRaised: Color(0xFF18202C),
    border: Color(0x14FFFFFF),
    borderStrong: Color(0x26FFFFFF),
    textPrimary: Color(0xFFF3F6FA),
    textSecondary: Color(0xFFA8B3C4),
    textMuted: Color(0xFF8492A6),
    accent: Color(0xFF5EEAD4),
    onAccent: Color(0xFF04211D),
    accentSoft: Color(0xFF12332F),
    success: Color(0xFF4ADE80),
    warning: Color(0xFFFBBF24),
    danger: Color(0xFFF87171),
    info: Color(0xFF60A5FA),
    codeBackground: Color(0xFF0C121A),
    overlay: Color(0xE6080B10),
  );

  static const LatchColors light = LatchColors(
    background: Color(0xFFF4F7FA),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFEBF1F6),
    border: Color(0x120F172A),
    borderStrong: Color(0x260F172A),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF3F4B5F),
    textMuted: Color(0xFF5B697D),
    accent: Color(0xFF0F766E),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFD7F0EB),
    success: Color(0xFF15803D),
    warning: Color(0xFFB45309),
    danger: Color(0xFFB91C1C),
    info: Color(0xFF1D4ED8),
    codeBackground: Color(0xFFF1F4F8),
    overlay: Color(0xB30F172A),
  );

  @override
  LatchColors copyWith({
    Color? background,
    Color? surface,
    Color? surfaceRaised,
    Color? border,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? accent,
    Color? onAccent,
    Color? accentSoft,
    Color? success,
    Color? warning,
    Color? danger,
    Color? info,
    Color? codeBackground,
    Color? overlay,
  }) {
    return LatchColors(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      accentSoft: accentSoft ?? this.accentSoft,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      info: info ?? this.info,
      codeBackground: codeBackground ?? this.codeBackground,
      overlay: overlay ?? this.overlay,
    );
  }

  @override
  LatchColors lerp(ThemeExtension<LatchColors>? other, double t) {
    if (other is! LatchColors) {
      return this;
    }
    return LatchColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceRaised: Color.lerp(surfaceRaised, other.surfaceRaised, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      info: Color.lerp(info, other.info, t)!,
      codeBackground: Color.lerp(codeBackground, other.codeBackground, t)!,
      overlay: Color.lerp(overlay, other.overlay, t)!,
    );
  }
}

extension LatchThemeContext on BuildContext {
  LatchColors get latchColors {
    final theme = Theme.of(this);
    return theme.extension<LatchColors>() ??
        (theme.brightness == Brightness.dark
            ? LatchColors.dark
            : LatchColors.light);
  }

  TextTheme get latchText => Theme.of(this).textTheme;
}
