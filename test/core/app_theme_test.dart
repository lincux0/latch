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
    expect(dark.scaffoldBackgroundColor, const Color(0xFF0C141D));
    final colors = dark.extension<LatchColors>()!;
    expect(colors.surface, const Color(0xFF182330));
    expect(colors.surfaceRaised, const Color(0xFF22303F));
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

  test('popup menus never paint elevation shadows', () {
    for (final theme in <ThemeData>[LatchTheme.light(), LatchTheme.dark()]) {
      expect(theme.popupMenuTheme.elevation, 0);
      expect(theme.popupMenuTheme.shadowColor, Colors.transparent);
      expect(theme.popupMenuTheme.surfaceTintColor, Colors.transparent);
    }
  });

  test('theme mode defaults to following the system', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(themeModeProvider), ThemeMode.system);
  });

  test(
    'all palette, brightness and depth combinations meet WCAG AA contrast',
    () {
      for (final brightness in Brightness.values) {
        for (final palette in LatchPalette.values) {
          for (var step = 0; step <= 10; step++) {
            final depth = step / 10;
            final colors = LatchColors.resolve(
              brightness,
              palette: palette,
              depth: depth,
            );
            final label = '$brightness/${palette.name}/${step * 10}%';
            for (final background in <Color>[
              colors.background,
              colors.surface,
              colors.surfaceRaised,
              colors.accentSoft,
            ]) {
              expect(
                _contrastRatio(colors.accent, background),
                greaterThanOrEqualTo(4.5),
                reason: 'accent contrast on $background at $label',
              );
            }
            expect(
              _contrastRatio(colors.onAccent, colors.accent),
              greaterThanOrEqualTo(4.5),
              reason: 'button text contrast at $label',
            );
            for (final background in <Color>[
              colors.background,
              colors.surface,
              colors.surfaceRaised,
            ]) {
              expect(
                _contrastRatio(colors.textPrimary, background),
                greaterThanOrEqualTo(4.5),
                reason: 'primary text at $label',
              );
              expect(
                _contrastRatio(colors.textSecondary, background),
                greaterThanOrEqualTo(4.5),
                reason: 'secondary text at $label',
              );
              expect(
                _contrastRatio(colors.textMuted, background),
                greaterThanOrEqualTo(4.5),
                reason: 'muted text at $label',
              );
            }
          }
        }
      }
    },
  );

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

double _contrastRatio(Color first, Color second) {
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
