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
}
