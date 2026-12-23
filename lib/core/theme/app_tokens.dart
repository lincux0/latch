import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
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
    final windows = defaultTargetPlatform == TargetPlatform.windows;
    return TextStyle(
      fontFamily: windows ? 'Consolas' : 'monospace',
      fontFamilyFallback: windows
          ? const <String>[
              'Microsoft YaHei UI',
              'Microsoft YaHei',
              'Cascadia Mono',
              'Courier New',
            ]
          : monoFallback,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      fontFeatures: tabular,
    );
  }
}

enum LatchPalette {
  teal('青黛', Color(0xFF0F766E), Color(0xFF5EEAD4)),
  blue('湖水蓝', Color(0xFF1D4ED8), Color(0xFF60A5FA)),
  violet('紫罗兰', Color(0xFF6D28D9), Color(0xFFA78BFA)),
  amber('琥珀', Color(0xFFB45309), Color(0xFFFBBF24)),
  rose('玫瑰', Color(0xFFBE123C), Color(0xFFFB7185));

  const LatchPalette(this.label, this.lightAccent, this.darkAccent);

  final String label;
  final Color lightAccent;
  final Color darkAccent;

  static LatchPalette fromName(String? value) {
    for (final palette in values) {
      if (palette.name == value) {
        return palette;
      }
    }
    return teal;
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
    background: Color(0xFF0C141D),
    surface: Color(0xFF182330),
    surfaceRaised: Color(0xFF22303F),
    border: Color(0x14FFFFFF),
    borderStrong: Color(0x26FFFFFF),
    textPrimary: Color(0xFFF3F6FA),
    textSecondary: Color(0xFFBFCCDA),
    textMuted: Color(0xFF9AAABC),
    accent: Color(0xFF5EEAD4),
    onAccent: Color(0xFF04211D),
    accentSoft: Color(0xFF204039),
    success: Color(0xFF54D8A7),
    warning: Color(0xFFFBBF24),
    danger: Color(0xFFF87171),
    info: Color(0xFF82B4FF),
    codeBackground: Color(0xFF0C121A),
    overlay: Color(0xAA050B13),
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

  static const Color _darkOnAccent = Color(0xFF04211D);
  static const Color _lightOnAccent = Color(0xFFFFFFFF);
  static const double _minimumContrast = 4.55;

  static double _contrastRatio(Color first, Color second) {
    final firstLuminance = first.computeLuminance();
    final secondLuminance = second.computeLuminance();
    final lighter = firstLuminance > secondLuminance
        ? firstLuminance
        : secondLuminance;
    final darker = firstLuminance > secondLuminance
        ? secondLuminance
        : firstLuminance;
    return (lighter + 0.05) / (darker + 0.05);
  }

  static Color _onAccentFor(Color accent) {
    return _contrastRatio(accent, _darkOnAccent) >=
            _contrastRatio(accent, _lightOnAccent)
        ? _darkOnAccent
        : _lightOnAccent;
  }

  static Color _accentSoftFor(Color accent, LatchColors base) {
    return Color.alphaBlend(
      accent.withValues(alpha: base.isDark ? 0.18 : 0.14),
      base.surface,
    );
  }

  static bool _isAccessibleAccent(Color accent, LatchColors base) {
    final accentSoft = _accentSoftFor(accent, base);
    final onAccent = _onAccentFor(accent);
    return _contrastRatio(onAccent, accent) >= _minimumContrast &&
        _contrastRatio(accent, base.surface) >= _minimumContrast &&
        _contrastRatio(accent, base.background) >= _minimumContrast &&
        _contrastRatio(accent, base.surfaceRaised) >= _minimumContrast &&
        _contrastRatio(accent, accentSoft) >= _minimumContrast;
  }

  static LatchColors resolve(
    Brightness brightness, {
    LatchPalette palette = LatchPalette.teal,
    double depth = 0.5,
  }) {
    final base = brightness == Brightness.dark ? dark : light;
    final clamped = depth.clamp(0.0, 1.0).toDouble();
    if (palette == LatchPalette.teal && (clamped - 0.5).abs() < 0.001) {
      return base;
    }
    final seed = brightness == Brightness.dark
        ? palette.darkAccent
        : palette.lightAccent;
    final hsl = HSLColor.fromColor(seed);
    var lightness = (hsl.lightness + (0.5 - clamped) * 0.24)
        .clamp(0.20, 0.86)
        .toDouble();
    Color candidate(double value) =>
        hsl.withLightness(value.clamp(0.0, 1.0).toDouble()).toColor();
    if (!_isAccessibleAccent(candidate(lightness), base)) {
      var low = brightness == Brightness.dark ? lightness : 0.0;
      var high = brightness == Brightness.dark ? 1.0 : lightness;
      for (var i = 0; i < 16; i++) {
        final mid = (low + high) / 2;
        final accessible = _isAccessibleAccent(candidate(mid), base);
        if (brightness == Brightness.dark) {
          if (accessible) {
            high = mid;
          } else {
            low = mid;
          }
        } else {
          if (accessible) {
            low = mid;
          } else {
            high = mid;
          }
        }
      }
      lightness = brightness == Brightness.dark ? high : low;
    }
    final adjusted = candidate(lightness);
    final onAccent = _onAccentFor(adjusted);
    final accentSoft = _accentSoftFor(adjusted, base);
    return base.copyWith(
      accent: adjusted,
      onAccent: onAccent,
      accentSoft: accentSoft,
    );
  }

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
