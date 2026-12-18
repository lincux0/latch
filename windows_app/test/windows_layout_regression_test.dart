import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/app.dart';
import 'package:latch/core/gateway/gateway_providers.dart';
import 'package:latch/core/gateway/host_console_gateway.dart';
import 'package:latch/core/platform/app_platform_policy.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/core/settings/app_settings.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/core/theme/app_tokens.dart';
import 'package:latch/features/hosts/models/host_profile.dart';
import 'package:latch/features/settings/presentation/about_page.dart';
import 'package:latch/features/settings/presentation/appearance_page.dart';
import 'package:latch/features/settings/presentation/settings_page.dart';
import 'package:latch/features/workspace/presentation/host_workspace_page.dart';
import 'package:latch_windows/platform/windows_platform_policy.dart';
import 'package:latch_windows/platform/windows_provider_overrides.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/support/console_fakes.dart';

const HostProfile _host = HostProfile(
  id: 'h1',
  name: '法兰克福 · 生产环境很长的节点名称验证截断',
  host: '203.0.113.20',
  port: 22,
  username: 'deploy',
  osTag: 'Debian 12',
  knownFingerprint: 'SHA256:test',
);

const AgentSessionView _session = AgentSessionView(
  id: 'ses_layout',
  title: '布局回归会话',
  directory: '/srv/app',
  updatedAtMs: 1765796160000,
  source: 'opencode',
);

void _setView(WidgetTester tester, Size logicalSize, double dpr) {
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = Size(logicalSize.width * dpr, logicalSize.height * dpr);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _themed(
  Widget page, {
  Brightness brightness = Brightness.dark,
  LatchPalette palette = LatchPalette.teal,
}) {
  final theme = brightness == Brightness.dark
      ? LatchTheme.dark(palette: palette, depth: 0.5)
      : LatchTheme.light(palette: palette, depth: 0.5);
  return MaterialApp(theme: theme, home: page);
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int attempts = 30,
}) async {
  for (var i = 0; i < attempts; i++) {
    if (condition()) {
      return;
    }
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('Windows home renders at minimum window across 100-200% DPI', (
    tester,
  ) async {
    for (final dpr in <double>[1.0, 1.25, 1.5, 2.0]) {
      _setView(tester, const Size(390, 720), dpr);
      await tester.pumpWidget(
        buildWindowsProviderScope(
          secureStore: InMemorySecureKeyValueStore(),
          child: const LatchApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.takeException(), isNull, reason: 'DPI $dpr overflowed');
      expect(
        find.byKey(const ValueKey<String>('home-app-icon')),
        findsOneWidget,
      );
      expect(find.textContaining('Windows Hello'), findsOneWidget);
      expect(find.textContaining('生物识别'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('settings-button')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });

  testWidgets('Windows shell handles palette, brightness and glass combinations', (
    tester,
  ) async {
    _setView(tester, const Size(430, 932), 1.5);
    for (final palette in LatchPalette.values) {
      for (final brightness in Brightness.values) {
        for (final glass in <bool>[true, false]) {
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
          final store = InMemorySecureKeyValueStore(<String, String>{
            'latch.settings.v1': jsonEncode(<String, Object>{
              'palette': palette.name,
              'paletteDepth': 0.5,
              'liquidGlass': glass,
            }),
          });
          await tester.pumpWidget(
            buildWindowsProviderScope(
              secureStore: store,
              child: const LatchApp(),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));
          expect(
            tester.takeException(),
            isNull,
            reason: '$palette/$brightness/glass=$glass overflowed',
          );
          final container = ProviderScope.containerOf(
            tester.element(find.byType(LatchApp)),
          );
          expect(container.read(appSettingsProvider).palette, palette);
          expect(container.read(appSettingsProvider).liquidGlass, glass);
          expect(find.byKey(const ValueKey<String>('home-app-icon')), findsOneWidget);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        }
      }
    }
  });

  testWidgets('Windows workspace navigation, input docks and approval fit min window', (
    tester,
  ) async {
    final gateway = FakeHostConsoleGateway();
    addTearDown(gateway.dispose);
    gateway.agentSessions = const <AgentSessionView>[_session];
    _setView(tester, const Size(390, 720), 2.0);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPlatformPolicyProvider.overrideWithValue(windowsPlatformPolicy),
          hostConsoleGatewayProvider.overrideWithValue(gateway),
          secureKeyValueStoreProvider.overrideWithValue(
            InMemorySecureKeyValueStore(<String, String>{
              'latch.settings.v1': jsonEncode(<String, Object>{
                'palette': LatchPalette.blue.name,
                'liquidGlass': true,
              }),
            }),
          ),
        ],
        child: _themed(
          const HostWorkspacePage(host: _host),
          palette: LatchPalette.blue,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>('workspace-navigation-glass')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('workspace-navigation-indicator')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('workspace-tab-command')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>('command-input-bar')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('run-command-button')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('workspace-tab-agent')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await _pumpUntil(tester, () => gateway.attachedAttachmentIds.isNotEmpty);
    gateway.emitAgentEvent(
      const AgentEventView(
        kind: AgentEventKind.promptDetected,
        promptType: 'yes_no',
        summary: 'Allow this tool to run command? [y/N]',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>('agent-input-bar')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('agent-approval-bar')),
      findsOneWidget,
    );
    final approve = find.byKey(
      const ValueKey<String>('agent-approve-button'),
    );
    expect(tester.getRect(approve).right, lessThanOrEqualTo(390));
    expect(tester.getRect(approve).bottom, lessThanOrEqualTo(720));
  });

  testWidgets('Windows shell handles live window resizing without overflow', (
    tester,
  ) async {
    _setView(tester, const Size(430, 932), 1.25);
    await tester.pumpWidget(
      buildWindowsProviderScope(
        secureStore: InMemorySecureKeyValueStore(),
        child: const LatchApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.takeException(), isNull);

    for (final size in const <Size>[Size(390, 720), Size(430, 932), Size(1200, 800)]) {
      tester.view.physicalSize = Size(size.width * 1.25, size.height * 1.25);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.takeException(), isNull, reason: 'resize $size overflowed');
      expect(find.byKey(const ValueKey<String>('home-app-icon')), findsOneWidget);
    }
  });

  testWidgets('Windows secondary pages fit minimum window at 200% DPR', (
    tester,
  ) async {
    _setView(tester, const Size(390, 720), 2.0);
    final pages = <String, Widget>{
      'settings': const SettingsPage(),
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
          child: _themed(entry.value, palette: LatchPalette.amber),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull, reason: '${entry.key} overflowed');
      expect(find.byType(Scaffold), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });
}
