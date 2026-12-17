import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/core/settings/app_settings.dart';
import 'package:latch/core/theme/app_tokens.dart';

void main() {
  test('defaults and persists settings into secure storage', () async {
    final store = InMemorySecureKeyValueStore();
    final container = ProviderContainer(
      overrides: [secureKeyValueStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    expect(container.read(appSettingsProvider).sampleIntervalMs, 3000);
    expect(container.read(appSettingsProvider).sendCommandOnEnter, isTrue);
    expect(container.read(appSettingsProvider).showQuickActions, isTrue);
    expect(
      container.read(appSettingsProvider).skipMutatingConfirmation,
      isFalse,
    );
    expect(container.read(appSettingsProvider).showAgentWorkProcess, isTrue);
    expect(
      container.read(appSettingsProvider).collapseAgentWorkProcess,
      isTrue,
    );
    expect(container.read(appSettingsProvider).autoConnect, isFalse);
    expect(container.read(appSettingsProvider).backgroundKeepAlive, isTrue);
    expect(container.read(appSettingsProvider).showHostRegion, isFalse);
    expect(container.read(appSettingsProvider).liquidGlass, isTrue);
    expect(container.read(appSettingsProvider).palette, LatchPalette.teal);
    expect(container.read(appSettingsProvider).paletteDepth, 0.5);

    await container.read(appSettingsProvider.notifier).setSampleIntervalMs(500);
    await container
        .read(appSettingsProvider.notifier)
        .setSendCommandOnEnter(false);
    await container
        .read(appSettingsProvider.notifier)
        .setShowQuickActions(false);
    await container
        .read(appSettingsProvider.notifier)
        .setSkipMutatingConfirmation(true);
    await container
        .read(appSettingsProvider.notifier)
        .setShowAgentWorkProcess(false);
    await container
        .read(appSettingsProvider.notifier)
        .setCollapseAgentWorkProcess(false);
    await container.read(appSettingsProvider.notifier).setAutoConnect(true);
    await container
        .read(appSettingsProvider.notifier)
        .setBackgroundKeepAlive(false);
    await container.read(appSettingsProvider.notifier).setShowHostRegion(true);
    await container.read(appSettingsProvider.notifier).setLiquidGlass(false);
    await container
        .read(appSettingsProvider.notifier)
        .setPalette(LatchPalette.violet);
    await container.read(appSettingsProvider.notifier).setPaletteDepth(0.8);

    final saved = jsonDecode(
      store.snapshot()['latch.settings.v1']!,
    ) as Map<String, dynamic>;
    expect(saved['sampleIntervalMs'], 500);
    expect(saved['sendCommandOnEnter'], false);
    expect(saved['showQuickActions'], false);
    expect(saved['skipMutatingConfirmation'], true);
    expect(saved['showAgentWorkProcess'], false);
    expect(saved['collapseAgentWorkProcess'], false);
    expect(saved['autoConnect'], true);
    expect(saved['backgroundKeepAlive'], false);
    expect(saved['showHostRegion'], true);
    expect(saved['liquidGlass'], false);
    expect(saved['palette'], 'violet');
    expect(saved['paletteDepth'], 0.8);

    final restored = ProviderContainer(
      overrides: [secureKeyValueStoreProvider.overrideWithValue(store)],
    );
    addTearDown(restored.dispose);
    restored.read(appSettingsProvider);
    await Future<void>.delayed(Duration.zero);
    expect(restored.read(appSettingsProvider).sampleIntervalMs, 500);
    expect(restored.read(appSettingsProvider).sendCommandOnEnter, isFalse);
    expect(restored.read(appSettingsProvider).showQuickActions, isFalse);
    expect(restored.read(appSettingsProvider).skipMutatingConfirmation, isTrue);
    expect(restored.read(appSettingsProvider).showAgentWorkProcess, isFalse);
    expect(
      restored.read(appSettingsProvider).collapseAgentWorkProcess,
      isFalse,
    );
    expect(restored.read(appSettingsProvider).autoConnect, isTrue);
    expect(restored.read(appSettingsProvider).backgroundKeepAlive, isFalse);
    expect(restored.read(appSettingsProvider).showHostRegion, isTrue);
    expect(restored.read(appSettingsProvider).liquidGlass, isFalse);
    expect(restored.read(appSettingsProvider).palette, LatchPalette.violet);
    expect(restored.read(appSettingsProvider).paletteDepth, 0.8);
  });

  test('older stored settings keep defaults for new toggles', () async {
    final store = InMemorySecureKeyValueStore(<String, String>{
      'latch.settings.v1': jsonEncode(<String, Object>{
        'sampleIntervalMs': 1000,
        'sendCommandOnEnter': false,
      }),
    });
    final container = ProviderContainer(
      overrides: [secureKeyValueStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);
    container.read(appSettingsProvider);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(appSettingsProvider).sampleIntervalMs, 1000);
    expect(container.read(appSettingsProvider).sendCommandOnEnter, isFalse);
    expect(container.read(appSettingsProvider).showQuickActions, isTrue);
    expect(
      container.read(appSettingsProvider).skipMutatingConfirmation,
      isFalse,
    );
    expect(container.read(appSettingsProvider).showAgentWorkProcess, isTrue);
    expect(
      container.read(appSettingsProvider).collapseAgentWorkProcess,
      isTrue,
    );
    expect(container.read(appSettingsProvider).autoConnect, isFalse);
    expect(container.read(appSettingsProvider).backgroundKeepAlive, isTrue);
    expect(container.read(appSettingsProvider).showHostRegion, isFalse);
    expect(container.read(appSettingsProvider).liquidGlass, isTrue);
    expect(container.read(appSettingsProvider).palette, LatchPalette.teal);
    expect(container.read(appSettingsProvider).paletteDepth, 0.5);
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
