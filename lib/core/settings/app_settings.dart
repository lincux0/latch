import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../security/security_providers.dart';

class AppSettings {
  const AppSettings({
    this.sampleIntervalMs = defaultSampleIntervalMs,
    this.sendCommandOnEnter = defaultSendCommandOnEnter,
    this.showQuickActions = defaultShowQuickActions,
    this.skipMutatingConfirmation = defaultSkipMutatingConfirmation,
    this.showAgentWorkProcess = defaultShowAgentWorkProcess,
    this.collapseAgentWorkProcess = defaultCollapseAgentWorkProcess,
  });

  static const int minSampleIntervalMs = 500;
  static const int maxSampleIntervalMs = 3000;
  static const int sampleIntervalStepMs = 500;
  static const int defaultSampleIntervalMs = 3000;
  static const bool defaultSendCommandOnEnter = true;
  static const bool defaultShowQuickActions = true;
  static const bool defaultSkipMutatingConfirmation = false;
  static const bool defaultShowAgentWorkProcess = true;
  static const bool defaultCollapseAgentWorkProcess = true;

  final int sampleIntervalMs;
  final bool sendCommandOnEnter;
  final bool showQuickActions;
  final bool skipMutatingConfirmation;
  final bool showAgentWorkProcess;
  final bool collapseAgentWorkProcess;

  double get sampleIntervalSeconds => sampleIntervalMs / 1000;

  AppSettings copyWith({
    int? sampleIntervalMs,
    bool? sendCommandOnEnter,
    bool? showQuickActions,
    bool? skipMutatingConfirmation,
    bool? showAgentWorkProcess,
    bool? collapseAgentWorkProcess,
  }) {
    return AppSettings(
      sampleIntervalMs: sampleIntervalMs ?? this.sampleIntervalMs,
      sendCommandOnEnter: sendCommandOnEnter ?? this.sendCommandOnEnter,
      showQuickActions: showQuickActions ?? this.showQuickActions,
      skipMutatingConfirmation:
          skipMutatingConfirmation ?? this.skipMutatingConfirmation,
      showAgentWorkProcess: showAgentWorkProcess ?? this.showAgentWorkProcess,
      collapseAgentWorkProcess:
          collapseAgentWorkProcess ?? this.collapseAgentWorkProcess,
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
      final showQuickActions = decoded['showQuickActions'];
      final skipMutatingConfirmation = decoded['skipMutatingConfirmation'];
      final showAgentWorkProcess = decoded['showAgentWorkProcess'];
      final collapseAgentWorkProcess = decoded['collapseAgentWorkProcess'];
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
        showQuickActions: showQuickActions is bool
            ? showQuickActions
            : AppSettings.defaultShowQuickActions,
        skipMutatingConfirmation: skipMutatingConfirmation is bool
            ? skipMutatingConfirmation
            : AppSettings.defaultSkipMutatingConfirmation,
        showAgentWorkProcess: showAgentWorkProcess is bool
            ? showAgentWorkProcess
            : AppSettings.defaultShowAgentWorkProcess,
        collapseAgentWorkProcess: collapseAgentWorkProcess is bool
            ? collapseAgentWorkProcess
            : AppSettings.defaultCollapseAgentWorkProcess,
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

  Future<void> setShowQuickActions(bool value) async {
    if (state.showQuickActions == value) {
      return;
    }
    _edited = true;
    state = state.copyWith(showQuickActions: value);
    await _persist();
  }

  Future<void> setSkipMutatingConfirmation(bool value) async {
    if (state.skipMutatingConfirmation == value) {
      return;
    }
    _edited = true;
    state = state.copyWith(skipMutatingConfirmation: value);
    await _persist();
  }

  Future<void> setShowAgentWorkProcess(bool value) async {
    if (state.showAgentWorkProcess == value) {
      return;
    }
    _edited = true;
    state = state.copyWith(showAgentWorkProcess: value);
    await _persist();
  }

  Future<void> setCollapseAgentWorkProcess(bool value) async {
    if (state.collapseAgentWorkProcess == value) {
      return;
    }
    _edited = true;
    state = state.copyWith(collapseAgentWorkProcess: value);
    await _persist();
  }

  Future<void> _persist() async {
    final encoded = jsonEncode(<String, Object>{
      'sampleIntervalMs': state.sampleIntervalMs,
      'sendCommandOnEnter': state.sendCommandOnEnter,
      'showQuickActions': state.showQuickActions,
      'skipMutatingConfirmation': state.skipMutatingConfirmation,
      'showAgentWorkProcess': state.showAgentWorkProcess,
      'collapseAgentWorkProcess': state.collapseAgentWorkProcess,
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
