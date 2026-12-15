import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/hosts/state/host_controllers.dart';

/// Reconnects active hosts as soon as the application returns to foreground.
class AppLifecycleReconnectScope extends ConsumerStatefulWidget {
  const AppLifecycleReconnectScope({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppLifecycleReconnectScope> createState() =>
      _AppLifecycleReconnectScopeState();
}

class _AppLifecycleReconnectScopeState
    extends ConsumerState<AppLifecycleReconnectScope> {
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onResume: _handleResume);
  }

  void _handleResume() {
    unawaited(
      ref.read(hostConnectionProvider.notifier).reconnectActiveHosts(),
    );
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
