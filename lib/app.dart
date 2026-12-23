import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/lifecycle/app_lifecycle_reconnect_scope.dart';
import 'core/lifecycle/connection_keep_alive_scope.dart';
import 'core/platform/app_platform_policy.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_provider.dart';
import 'features/hosts/presentation/hosts_page.dart';
import 'core/settings/app_settings.dart';

class LatchApp extends ConsumerWidget {
  const LatchApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final settings = ref.watch(appSettingsProvider);
    final policy = ref.watch(appPlatformPolicyProvider);
    return MaterialApp(
      title: 'Latch',
      debugShowCheckedModeBanner: false,
      theme: LatchTheme.light(
        palette: settings.palette,
        depth: settings.paletteDepth,
        fontFamily: policy.fontFamily,
        fontFamilyFallback: policy.fontFamilyFallback,
      ),
      darkTheme: LatchTheme.dark(
        palette: settings.palette,
        depth: settings.paletteDepth,
        fontFamily: policy.fontFamily,
        fontFamilyFallback: policy.fontFamilyFallback,
      ),
      themeMode: themeMode,
      home: const ConnectionKeepAliveScope(
        child: AppLifecycleReconnectScope(child: HostsPage()),
      ),
    );
  }
}
