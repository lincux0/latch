import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/hosts/models/host_connection.dart';
import '../../features/hosts/state/host_controllers.dart';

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
  bool _active = false;
  bool _initialized = false;

  static bool _hasActiveConnection(Map<String, HostRuntime> runtimes) {
    return runtimes.values.any((runtime) {
      final phase = runtime.status.phase;
      return phase == HostConnectionPhase.connecting ||
          phase == HostConnectionPhase.connected ||
          phase == HostConnectionPhase.reconnecting;
    });
  }

  void _sync(bool active) {
    if (_initialized && active == _active) {
      return;
    }
    final notify = _initialized || active;
    _initialized = true;
    if (active == _active) {
      return;
    }
    _active = active;
    if (notify) {
      unawaited(_invoke(active));
    }
  }

  Future<void> _invoke(bool active) async {
    try {
      await ConnectionKeepAliveScope.channel.invokeMethod<void>(
        'setActive',
        active,
      );
    } catch (_) {
      // Non-Android platforms and unit tests have no keep-alive handler.
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = ref.watch(
      hostConnectionProvider.select(_hasActiveConnection),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _sync(active);
      }
    });
    return widget.child;
  }
}
