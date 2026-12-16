import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/hosts/models/host_connection.dart';
import '../../features/hosts/state/host_controllers.dart';
import '../settings/app_settings.dart';

/// Keeps the Android process and active SSH sessions alive in the background.
class ConnectionKeepAliveScope extends ConsumerStatefulWidget {
  const ConnectionKeepAliveScope({super.key, required this.child});

  static const MethodChannel channel = MethodChannel(
    'com.latch.latch/keep_alive',
  );

  final Widget child;

  @override
  ConsumerState<ConnectionKeepAliveScope> createState() =>
      _ConnectionKeepAliveScopeState();
}

class _ConnectionKeepAliveScopeState
    extends ConsumerState<ConnectionKeepAliveScope> {
  late final AppLifecycleListener _lifecycleListener;
  bool _desired = false;
  bool _confirmed = false;
  bool _initialized = false;
  bool _syncing = false;
  bool _retryAfterSync = false;

  static bool _hasActiveConnection(Map<String, HostRuntime> runtimes) {
    return runtimes.values.any((runtime) {
      final phase = runtime.status.phase;
      return phase == HostConnectionPhase.connecting ||
          phase == HostConnectionPhase.connected ||
          phase == HostConnectionPhase.reconnecting;
    });
  }

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(onResume: _handleResume);
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  void _requestSync(bool desired, {bool force = false}) {
    _desired = desired;
    if (!force && !_initialized && !desired) {
      _initialized = true;
      _confirmed = false;
      return;
    }
    if (!force && _initialized && _confirmed == _desired && !_retryAfterSync) {
      return;
    }
    unawaited(_syncLoop(force: force));
  }

  Future<void> _syncLoop({bool force = false}) async {
    if (_syncing) {
      _retryAfterSync = true;
      return;
    }
    _syncing = true;
    try {
      var mustSend = force || !_initialized || _confirmed != _desired;
      while (mounted && mustSend) {
        final target = _desired;
        mustSend = false;
        try {
          await ConnectionKeepAliveScope.channel.invokeMethod<void>(
            'setActive',
            target,
          );
          _confirmed = target;
          _initialized = true;
        } on MissingPluginException {
          // Non-Android platforms and unit tests have no native handler.
          _confirmed = target;
          _initialized = true;
          return;
        } catch (error) {
          _initialized = true;
          _showNotice('后台保活服务同步失败：$error');
          return;
        }
        if (target == _desired) {
          break;
        }
        mustSend = true;
      }
    } finally {
      _syncing = false;
      if (_retryAfterSync && mounted) {
        _retryAfterSync = false;
        unawaited(_syncLoop());
      }
    }
  }

  Future<void> _handleResume() async {
    try {
      final status = await ConnectionKeepAliveScope.channel
          .invokeMethod<Map<Object?, Object?>>('getStatus');
      final timedOut = status?['timedOut'] == true;
      final running = status?['running'] == true;
      if (timedOut || (_confirmed && !running)) {
        _confirmed = false;
        _initialized = false;
        if (timedOut) {
          try {
            await ConnectionKeepAliveScope.channel.invokeMethod<void>(
              'clearTimeout',
            );
          } catch (_) {}
          _showNotice('后台保活已达到系统时限并停止，已回到前台并重新尝试保持连接');
        }
      }
    } on MissingPluginException {
      // No native keep-alive implementation.
    } catch (_) {
      // Status query failure should not block resuming keep-alive sync.
    }
    if (mounted) {
      _requestSync(_desired, force: true);
    }
  }

  void _showNotice(String message) {
    if (!mounted) {
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) {
      return;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final keepAliveEnabled = ref.watch(
      appSettingsProvider.select((settings) => settings.backgroundKeepAlive),
    );
    final activeConnection = ref.watch(
      hostConnectionProvider.select(_hasActiveConnection),
    );
    final desired = keepAliveEnabled && activeConnection;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _requestSync(desired);
      }
    });
    return widget.child;
  }
}
