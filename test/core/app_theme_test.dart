import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/core/theme/app_tokens.dart';
import 'package:latch/core/theme/theme_provider.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('dark OLED theme uses the required background and card hierarchy', () {
    final dark = LatchTheme.dark();
    expect(dark.brightness, Brightness.dark);
    expect(dark.scaffoldBackgroundColor, const Color(0xFF0B0F14));
    final colors = dark.extension<LatchColors>()!;
    expect(colors.surface, const Color(0xFF121821));
    expect(colors.surfaceRaised, const Color(0xFF18202C));
    expect(colors.accent, isNot(const Color(0xFF6750A4)));
  });

  test('light theme provides a distinct high-contrast palette', () {
    final light = LatchTheme.light();
    expect(light.brightness, Brightness.light);
    expect(light.scaffoldBackgroundColor, const Color(0xFFF4F7FA));
    final colors = light.extension<LatchColors>()!;
    expect(colors.surface, const Color(0xFFFFFFFF));
    expect(colors.textPrimary, const Color(0xFF0F172A));
  });

  test('theme mode defaults to following the system', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(themeModeProvider), ThemeMode.system);
  });

  test(
    'palettes and depth produce distinct accents with readable foreground',
    () {
      final teal = LatchTheme.light().extension<LatchColors>()!;
      final blue = LatchTheme.light(palette: LatchPalette.blue)
          .extension<LatchColors>()!;
      expect(blue.accent, isNot(teal.accent));
      expect(LatchPalette.values, hasLength(greaterThan(3)));

      final deepBlue = LatchTheme.light(
        palette: LatchPalette.blue,
        depth: 0.8,
      ).extension<LatchColors>()!;
      expect(
        deepBlue.accent.computeLuminance(),
        lessThan(blue.accent.computeLuminance()),
      );
      expect(
        (deepBlue.onAccent.computeLuminance() -
                deepBlue.accent.computeLuminance())
            .abs(),
        greaterThan(0.2),
      );

      final darkRose = LatchTheme.dark(
        palette: LatchPalette.rose,
        depth: 0.3,
      ).extension<LatchColors>()!;
      expect(darkRose.accent, isNot(blue.accent));
      expect(
        (darkRose.onAccent.computeLuminance() -
                darkRose.accent.computeLuminance())
            .abs(),
        greaterThan(0.2),
      );
    },
  );
}
