import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/app.dart';
import 'package:latch/core/gateway/gateway_providers.dart';
import 'package:latch/core/gateway/host_console_gateway.dart';
import 'package:latch/core/platform/app_platform_policy.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/core/theme/app_tokens.dart';
import 'package:latch/features/hosts/data/host_repository.dart';
import 'package:latch/features/hosts/models/host_profile.dart';
import 'package:latch/features/settings/presentation/about_page.dart';
import 'package:latch/features/settings/presentation/appearance_page.dart';
import 'package:latch/features/settings/presentation/settings_page.dart';
import 'package:latch/features/workspace/presentation/host_workspace_page.dart';
import 'package:latch/widgets/desktop_shell.dart';
import 'package:latch_windows/platform/windows_platform_policy.dart';
import 'package:latch_windows/platform/windows_provider_overrides.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/support/console_fakes.dart';

const HostProfile _host = HostProfile(
  id: 'h1',
  name: '东京生产',
  host: '203.0.113.10',
  port: 22,
  username: 'deploy',
  osTag: 'Ubuntu 24.04',
);

const HostProfile _secondHost = HostProfile(
  id: 'h2',
  name: '法兰克福',
  host: '203.0.113.20',
  port: 2222,
  username: 'ops',
  osTag: 'Debian 12',
);

const AgentSessionView _session = AgentSessionView(
  id: 'ses_desktop',
  title: '桌面宽屏会话',
  directory: '/srv/app',
  updatedAtMs: 1765796160000,
  source: 'opencode',
);

void _setView(WidgetTester tester, Size logicalSize, {double dpr = 1.0}) {
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = Size(
    logicalSize.width * dpr,
    logicalSize.height * dpr,
  );
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _themed(Widget page) {
  return MaterialApp(
    theme: LatchTheme.dark(palette: LatchPalette.teal, depth: 0.5),
    home: page,
  );
}

void main() {
  test('wide layout is enabled only by Windows platform policy', () {
    expect(const AppPlatformPolicy().wideLayout, isFalse);
    expect(windowsPlatformPolicy.wideLayout, isTrue);
    expect(windowsStorePlatformPolicy.wideLayout, isTrue);
  });

  testWidgets('Windows wide home uses sidebar, host grid and wide settings', (
    tester,
  ) async {
    final store = InMemorySecureKeyValueStore();
    await HostRepository(
      store,
    ).saveHosts(const <HostProfile>[_host, _secondHost]);
    _setView(tester, const Size(1280, 820));
    await tester.pumpWidget(
      buildWindowsProviderScope(
        secureStore: store,
        storeManagedUpdates: false,
        child: const LatchApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
    expect(find.byType(DesktopSidebar), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('hosts-wide-scroll')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('host-card-h1')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('host-card-h2')), findsOneWidget);
    expect(find.byType(ReorderableListView), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('desktop-connection-summary')),
      findsOneWidget,
    );

    final drag = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey<String>('host-card-h2'))),
    );
    await tester.pump(const Duration(milliseconds: 650));
    await drag.moveTo(
      tester.getCenter(find.byKey(const ValueKey<String>('host-card-h1'))),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await drag.up();
    await tester.pumpAndSettle();
    expect(
      (await HostRepository(store).loadHosts()).map((h) => h.id),
      <String>['h2', 'h1'],
    );

    await tester.tap(find.byKey(const ValueKey<String>('settings-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('settings-wide-list')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('desktop-sidebar-settings')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.tap(
      find.byKey(const ValueKey<String>('desktop-sidebar-hosts')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(
      find.byKey(const ValueKey<String>('hosts-wide-scroll')),
      findsOneWidget,
    );

    tester.view.physicalSize = const Size(960, 664);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.takeException(), isNull, reason: '960x664 overflowed');
    expect(find.byType(DesktopSidebar), findsOneWidget);

    tester.view.physicalSize = const Size(900, 720);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.takeException(), isNull);
    expect(find.byType(DesktopSidebar), findsNothing);
    expect(find.byKey(const ValueKey<String>('settings-button')), findsOneWidget);
  });

  testWidgets('Windows wide workspace adapts monitor, command and agent views', (
    tester,
  ) async {
    final gateway = FakeHostConsoleGateway();
    addTearDown(gateway.dispose);
    gateway.agentSessions = const <AgentSessionView>[_session];
    _setView(tester, const Size(1280, 820));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPlatformPolicyProvider.overrideWithValue(windowsPlatformPolicy),
          hostConsoleGatewayProvider.overrideWithValue(gateway),
          secureKeyValueStoreProvider.overrideWithValue(
            InMemorySecureKeyValueStore(),
          ),
        ],
        child: _themed(const HostWorkspacePage(host: _host)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));

    expect(tester.takeException(), isNull);
    expect(find.byType(DesktopSidebar), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('workspace-navigation-glass')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('workspace-tab-command')),
      findsOneWidget,
    );
    final cpuRect = tester.getRect(
      find.byKey(const ValueKey<String>('metric-card-cpu')),
    );
    final netRect = tester.getRect(
      find.byKey(const ValueKey<String>('metric-card-network')),
    );
    expect(netRect.top, closeTo(cpuRect.top, 0.5));
    expect(netRect.left, greaterThan(cpuRect.left));

    await tester.tap(
      find.byKey(const ValueKey<String>('workspace-tab-command')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>('command-input-bar')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('action-card-diskUsage')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('workspace-tab-agent')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    for (var i = 0; i < 20 && gateway.attachedAttachmentIds.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>('agent-input-bar')),
      findsOneWidget,
    );
    gateway.emitAgentEvent(
      const AgentEventView(
        kind: AgentEventKind.promptDetected,
        promptType: 'yes_no',
        summary: 'Allow this tool to run command? [y/N]',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byKey(const ValueKey<String>('agent-approval-bar')),
      findsOneWidget,
    );
    final approve = find.byKey(
      const ValueKey<String>('agent-approve-button'),
    );
    expect(tester.getRect(approve).right, lessThanOrEqualTo(1280));
    expect(tester.getRect(approve).bottom, lessThanOrEqualTo(820));
  });

  testWidgets('Windows wide secondary pages render without overflow', (
    tester,
  ) async {
    _setView(tester, const Size(1280, 820));
    final pages = <String, Widget>{
      'appearance': const AppearancePage(),
      'about': const AboutPage(),
    };
    for (final entry in pages.entries) {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appPlatformPolicyProvider.overrideWithValue(windowsPlatformPolicy),
            secureKeyValueStoreProvider.overrideWithValue(
              InMemorySecureKeyValueStore(),
            ),
          ],
          child: _themed(entry.value),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull, reason: '${entry.key} overflowed');
      expect(find.byType(DesktopSidebar), findsOneWidget);
      expect(
        find.byKey(ValueKey<String>('${entry.key}-wide-list')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });
}
