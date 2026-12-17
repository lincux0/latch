import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../security/security_providers.dart';
import '../theme/app_tokens.dart';

class AppSettings {
  const AppSettings({
    this.sampleIntervalMs = defaultSampleIntervalMs,
    this.sendCommandOnEnter = defaultSendCommandOnEnter,
    this.showQuickActions = defaultShowQuickActions,
    this.skipMutatingConfirmation = defaultSkipMutatingConfirmation,
    this.showAgentWorkProcess = defaultShowAgentWorkProcess,
    this.collapseAgentWorkProcess = defaultCollapseAgentWorkProcess,
    this.autoConnect = defaultAutoConnect,
    this.backgroundKeepAlive = defaultBackgroundKeepAlive,
    this.showHostRegion = defaultShowHostRegion,
    this.liquidGlass = defaultLiquidGlass,
    this.palette = defaultPalette,
    this.paletteDepth = defaultPaletteDepth,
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
  static const bool defaultAutoConnect = false;
  static const bool defaultBackgroundKeepAlive = true;
  static const bool defaultShowHostRegion = false;
  static const bool defaultLiquidGlass = true;
  static const LatchPalette defaultPalette = LatchPalette.teal;
  static const double defaultPaletteDepth = 0.5;

  final int sampleIntervalMs;
  final bool sendCommandOnEnter;
  final bool showQuickActions;
  final bool skipMutatingConfirmation;
  final bool showAgentWorkProcess;
  final bool collapseAgentWorkProcess;
  final bool autoConnect;
  final bool backgroundKeepAlive;
  final bool showHostRegion;
  final bool liquidGlass;
  final LatchPalette palette;
  final double paletteDepth;

  double get sampleIntervalSeconds => sampleIntervalMs / 1000;

  AppSettings copyWith({
    int? sampleIntervalMs,
    bool? sendCommandOnEnter,
    bool? showQuickActions,
    bool? skipMutatingConfirmation,
    bool? showAgentWorkProcess,
    bool? collapseAgentWorkProcess,
    bool? autoConnect,
    bool? backgroundKeepAlive,
    bool? showHostRegion,
    bool? liquidGlass,
    LatchPalette? palette,
    double? paletteDepth,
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
      autoConnect: autoConnect ?? this.autoConnect,
      backgroundKeepAlive: backgroundKeepAlive ?? this.backgroundKeepAlive,
      showHostRegion: showHostRegion ?? this.showHostRegion,
      liquidGlass: liquidGlass ?? this.liquidGlass,
      palette: palette ?? this.palette,
      paletteDepth: paletteDepth ?? this.paletteDepth,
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
  final Completer<void> _loaded = Completer<void>();

  Future<void> get loaded => _loaded.future;

  @override
  AppSettings build() {
    unawaited(_load());
    return const AppSettings();
  }

  Future<void> _load() async {
    try {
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
        final autoConnect = decoded['autoConnect'];
        final backgroundKeepAlive = decoded['backgroundKeepAlive'];
        final showHostRegion = decoded['showHostRegion'];
        final liquidGlass = decoded['liquidGlass'];
        final palette = decoded['palette'];
        final paletteDepth = decoded['paletteDepth'];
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
          autoConnect: autoConnect is bool
              ? autoConnect
              : AppSettings.defaultAutoConnect,
          backgroundKeepAlive: backgroundKeepAlive is bool
              ? backgroundKeepAlive
              : AppSettings.defaultBackgroundKeepAlive,
          showHostRegion: showHostRegion is bool
              ? showHostRegion
              : AppSettings.defaultShowHostRegion,
          liquidGlass: liquidGlass is bool
              ? liquidGlass
              : AppSettings.defaultLiquidGlass,
          palette: palette is String
              ? LatchPalette.fromName(palette)
              : AppSettings.defaultPalette,
          paletteDepth: paletteDepth is num
              ? _clampPaletteDepth(paletteDepth.toDouble())
              : AppSettings.defaultPaletteDepth,
        );
      } catch (_) {
        // Corrupt settings fall back to defaults.
      }
    } finally {
      if (!_loaded.isCompleted) {
        _loaded.complete();
      }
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

  Future<void> setAutoConnect(bool value) async {
    if (state.autoConnect == value) {
      return;
    }
    _edited = true;
    state = state.copyWith(autoConnect: value);
    await _persist();
  }

  Future<void> setBackgroundKeepAlive(bool value) async {
    if (state.backgroundKeepAlive == value) {
      return;
    }
    _edited = true;
    state = state.copyWith(backgroundKeepAlive: value);
    await _persist();
  }

  Future<void> setShowHostRegion(bool value) async {
    if (state.showHostRegion == value) {
      return;
    }
    _edited = true;
    state = state.copyWith(showHostRegion: value);
    await _persist();
  }

  Future<void> setLiquidGlass(bool value) async {
    if (state.liquidGlass == value) {
      return;
    }
    _edited = true;
    state = state.copyWith(liquidGlass: value);
    await _persist();
  }

  Future<void> setPalette(LatchPalette value) async {
    if (state.palette == value) {
      return;
    }
    _edited = true;
    state = state.copyWith(palette: value);
    await _persist();
  }

  Future<void> setPaletteDepth(double value) async {
    final clamped = _clampPaletteDepth(value);
    if (state.paletteDepth == clamped) {
      return;
    }
    _edited = true;
    state = state.copyWith(paletteDepth: clamped);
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
      'autoConnect': state.autoConnect,
      'backgroundKeepAlive': state.backgroundKeepAlive,
      'showHostRegion': state.showHostRegion,
      'liquidGlass': state.liquidGlass,
      'palette': state.palette.name,
      'paletteDepth': state.paletteDepth,
    });
    await ref.read(secureKeyValueStoreProvider).write(_storageKey, encoded);
  }

  static int _clampInterval(int value) {
    return value.clamp(
      AppSettings.minSampleIntervalMs,
      AppSettings.maxSampleIntervalMs,
    );
  }

  static double _clampPaletteDepth(double value) {
    return value.clamp(0.0, 1.0).toDouble();
  }
}
