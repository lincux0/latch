import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/core/settings/app_settings.dart';

void main() {
  test('defaults and persists settings into secure storage', () async {
    final store = InMemorySecureKeyValueStore();
    final container = ProviderContainer(
      overrides: [secureKeyValueStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    expect(container.read(appSettingsProvider).sampleIntervalMs, 3000);
    expect(container.read(appSettingsProvider).sendCommandOnEnter, isTrue);

    await container.read(appSettingsProvider.notifier).setSampleIntervalMs(500);
    await container
        .read(appSettingsProvider.notifier)
        .setSendCommandOnEnter(false);

    final saved = jsonDecode(
      store.snapshot()['latch.settings.v1']!,
    ) as Map<String, dynamic>;
    expect(saved['sampleIntervalMs'], 500);
    expect(saved['sendCommandOnEnter'], false);

    final restored = ProviderContainer(
      overrides: [secureKeyValueStoreProvider.overrideWithValue(store)],
    );
    addTearDown(restored.dispose);
    restored.read(appSettingsProvider);
    await Future<void>.delayed(Duration.zero);
    expect(restored.read(appSettingsProvider).sampleIntervalMs, 500);
    expect(restored.read(appSettingsProvider).sendCommandOnEnter, isFalse);
  });

  test('clamps sample interval into 0.5-3.0 second range', () async {
    final store = InMemorySecureKeyValueStore();
    final container = ProviderContainer(
      overrides: [secureKeyValueStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);
    final controller = container.read(appSettingsProvider.notifier);

    await controller.setSampleIntervalMs(100);
    expect(container.read(appSettingsProvider).sampleIntervalMs, 500);

    await controller.setSampleIntervalMs(9000);
    expect(container.read(appSettingsProvider).sampleIntervalMs, 3000);
  });
}
