import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/features/settings/presentation/settings_page.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('adjusts sample interval and command toggles', (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = InMemorySecureKeyValueStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [secureKeyValueStoreProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: LatchTheme.dark(),
          home: const SettingsPage(),
        ),
      ),
    );
    await tester.pump();

    final valueFinder = find.byKey(
      const ValueKey<String>('settings-interval-value'),
    );
    expect(tester.widget<Text>(valueFinder).data, '3.0 秒');
    final slider = tester.widget<Slider>(
      find.byKey(const ValueKey<String>('settings-interval-slider')),
    );
    slider.onChanged!(1.0);
    await tester.pump();
    expect(tester.widget<Text>(valueFinder).data, '1.0 秒');

    await tester.tap(
      find.byKey(const ValueKey<String>('settings-send-on-enter-switch')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('settings-quick-actions-switch')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(
        const ValueKey<String>('settings-skip-mutating-confirm-switch'),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('settings-agent-work-collapse-switch')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('settings-agent-work-collapse-switch')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('settings-agent-work-process-switch')),
    );
    await tester.pump();

    final saved = jsonDecode(
      store.snapshot()['latch.settings.v1']!,
    ) as Map<String, dynamic>;
    expect(saved['sampleIntervalMs'], 1000);
    expect(saved['sendCommandOnEnter'], false);
    expect(saved['showQuickActions'], false);
    expect(saved['skipMutatingConfirmation'], true);
    expect(saved['showAgentWorkProcess'], false);
    expect(saved['collapseAgentWorkProcess'], false);
  });
}
