import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../security/security_providers.dart';

class AppSettings {
  const AppSettings({
    this.sampleIntervalMs = defaultSampleIntervalMs,
    this.sendCommandOnEnter = defaultSendCommandOnEnter,
  });

  static const int minSampleIntervalMs = 500;
  static const int maxSampleIntervalMs = 3000;
  static const int sampleIntervalStepMs = 500;
  static const int defaultSampleIntervalMs = 3000;
  static const bool defaultSendCommandOnEnter = true;

  final int sampleIntervalMs;
  final bool sendCommandOnEnter;

  double get sampleIntervalSeconds => sampleIntervalMs / 1000;

  AppSettings copyWith({int? sampleIntervalMs, bool? sendCommandOnEnter}) {
    return AppSettings(
      sampleIntervalMs: sampleIntervalMs ?? this.sampleIntervalMs,
      sendCommandOnEnter: sendCommandOnEnter ?? this.sendCommandOnEnter,
    );
  }
}

final appSettingsProvider =
    NotifierProvider<AppSettingsController, AppSettings>(
      AppSettingsController.new,
    );

class AppSettingsController extends Notifier<AppSettings> {
  static const String _storageKey = 'latch.settings.v1';

  bool _edited = false;

  @override
  AppSettings build() {
    unawaited(_load());
    return const AppSettings();
  }

  Future<void> _load() async {
    final raw = await ref.read(secureKeyValueStoreProvider).read(_storageKey);
    if (raw == null || raw.isEmpty || !ref.mounted) {
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return;
      }
      final interval = (decoded['sampleIntervalMs'] as num?)?.toInt();
      final sendOnEnter = decoded['sendCommandOnEnter'];
      if (_edited) {
        return;
      }
      state = AppSettings(
        sampleIntervalMs: _clampInterval(
          interval ?? AppSettings.defaultSampleIntervalMs,
        ),
        sendCommandOnEnter: sendOnEnter is bool
            ? sendOnEnter
            : AppSettings.defaultSendCommandOnEnter,
      );
    } catch (_) {
      // Corrupt settings fall back to defaults.
    }
  }

  Future<void> setSampleIntervalMs(int intervalMs) async {
    final clamped = _clampInterval(intervalMs);
    if (state.sampleIntervalMs == clamped) {
      return;
    }
    _edited = true;
    state = state.copyWith(sampleIntervalMs: clamped);
    await _persist();
  }

  Future<void> setSendCommandOnEnter(bool value) async {
    if (state.sendCommandOnEnter == value) {
      return;
    }
    _edited = true;
    state = state.copyWith(sendCommandOnEnter: value);
    await _persist();
  }

  Future<void> _persist() async {
    final encoded = jsonEncode(<String, Object>{
      'sampleIntervalMs': state.sampleIntervalMs,
      'sendCommandOnEnter': state.sendCommandOnEnter,
    });
    await ref.read(secureKeyValueStoreProvider).write(_storageKey, encoded);
  }

  static int _clampInterval(int value) {
    return value.clamp(
      AppSettings.minSampleIntervalMs,
      AppSettings.maxSampleIntervalMs,
    );
  }
}
