import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/core/settings/app_settings.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/core/theme/app_tokens.dart';
import 'package:latch/core/theme/theme_provider.dart';
import 'package:latch/features/settings/presentation/appearance_page.dart';
import 'package:latch/widgets/compact_switch_list_tile.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('appearance page adjusts palette, depth, glass and theme', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = InMemorySecureKeyValueStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [secureKeyValueStoreProvider.overrideWithValue(store)],
        child: Consumer(
          builder: (context, ref, _) {
            final settings = ref.watch(appSettingsProvider);
            final mode = ref.watch(themeModeProvider);
            return MaterialApp(
              theme: LatchTheme.light(
                palette: settings.palette,
                depth: settings.paletteDepth,
              ),
              darkTheme: LatchTheme.dark(
                palette: settings.palette,
                depth: settings.paletteDepth,
              ),
              themeMode: mode,
              home: const AppearancePage(),
            );
          },
        ),
      ),
    );
    await tester.pump();

    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('settings-palette-value')),
          )
          .data,
      '青黛',
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('settings-palette-depth-value')),
          )
          .data,
      '50%',
    );
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const ValueKey<String>('settings-liquid-glass-switch')),
          )
          .value,
      isTrue,
    );

    final tealChipFinder = find.byKey(
      const ValueKey<String>('settings-palette-teal'),
    );
    final blueChipFinder = find.byKey(
      const ValueKey<String>('settings-palette-blue'),
    );
    final tealChip = tester.widget<ChoiceChip>(tealChipFinder);
    final blueChip = tester.widget<ChoiceChip>(blueChipFinder);
    expect(tealChip.showCheckmark, isFalse);
    expect(blueChip.showCheckmark, isFalse);
    expect(tealChip.elevation, 0);
    final tealAvatar = tester.widget<CircleAvatar>(
      find.descendant(of: tealChipFinder, matching: find.byType(CircleAvatar)),
    );
    final blueAvatar = tester.widget<CircleAvatar>(
      find.descendant(of: blueChipFinder, matching: find.byType(CircleAvatar)),
    );
    expect(tealAvatar.radius, 8);
    expect(blueAvatar.radius, 8);
    expect(
      find.descendant(
        of: tealChipFinder,
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: blueChipFinder,
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsNothing,
    );
    expect(
      tester.widget<SwitchListTile>(
        find.byKey(const ValueKey<String>('settings-liquid-glass-switch')),
      ),
      isA<CompactSwitchListTile>(),
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('settings-palette-blue')),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: blueChipFinder,
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('settings-palette-value')),
          )
          .data,
      '湖水蓝',
    );
    expect(
      Theme.of(tester.element(find.byType(AppearancePage)))
          .extension<LatchColors>()!
          .accent,
      LatchColors.resolve(
        Brightness.light,
        palette: LatchPalette.blue,
        depth: 0.5,
      ).accent,
    );

    final baseAccent = Theme.of(tester.element(find.byType(AppearancePage)))
        .extension<LatchColors>()!
        .accent;
    final depthSlider = tester.widget<Slider>(
      find.byKey(const ValueKey<String>('settings-palette-depth-slider')),
    );
    depthSlider.onChanged!(0.8);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('settings-palette-depth-value')),
          )
          .data,
      '80%',
    );
    final deepAccent = Theme.of(tester.element(find.byType(AppearancePage)))
        .extension<LatchColors>()!
        .accent;
    expect(
      deepAccent,
      LatchColors.resolve(
        Brightness.light,
        palette: LatchPalette.blue,
        depth: 0.8,
      ).accent,
    );
    expect(
      deepAccent.computeLuminance(),
      lessThan(baseAccent.computeLuminance()),
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('settings-liquid-glass-switch')),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const ValueKey<String>('settings-liquid-glass-switch')),
          )
          .value,
      isFalse,
    );

    await tester.tap(find.byKey(const ValueKey<String>('theme-toggle-button')));
    await tester.pumpAndSettle();
    expect(
      ProviderScope.containerOf(tester.element(find.byType(AppearancePage)))
          .read(themeModeProvider),
      ThemeMode.dark,
    );
    expect(
      Theme.of(tester.element(find.byType(AppearancePage))).brightness,
      Brightness.dark,
    );

    final saved = jsonDecode(
      store.snapshot()['latch.settings.v1']!,
    ) as Map<String, dynamic>;
    expect(saved['palette'], 'blue');
    expect(saved['paletteDepth'], closeTo(0.8, 0.001));
    expect(saved['liquidGlass'], false);
  });
}
