import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/gateway/gateway_providers.dart';
import 'package:latch/core/gateway/host_console_gateway.dart';
import 'package:latch/core/platform/app_platform_policy.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/core/settings/app_settings.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/features/workspace/presentation/host_workspace_page.dart';
import 'package:latch/features/hosts/models/host_profile.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/console_fakes.dart';

void main() {
  late FakeHostConsoleGateway gateway;

  const host = HostProfile(
    id: 'h1',
    name: '东京生产',
    host: '203.0.113.10',
    port: 22,
    username: 'deploy',
    osTag: 'Ubuntu 24.04',
    knownFingerprint: 'SHA256:test',
  );

  setUp(() {
    gateway = FakeHostConsoleGateway();
    gateway.agentSessions = const <AgentSessionView>[
      AgentSessionView(
        id: 'ses_abc123',
        title: '工作台会话',
        directory: '/srv/app',
        updatedAtMs: 1765796160000,
        source: 'opencode',
      ),
    ];
  });

  tearDown(() {
    gateway.dispose();
  });

  testWidgets('command failure hands off error context to agent console tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    gateway.commandResults['ls /missing'] = const CommandBlockView(
      command: 'ls /missing',
      exitCode: 2,
      stdout: '',
      stderr: 'ls: cannot access /missing',
      durationMs: 9,
      truncated: false,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostConsoleGatewayProvider.overrideWithValue(gateway),
          secureKeyValueStoreProvider.overrideWithValue(
            InMemorySecureKeyValueStore(),
          ),
        ],
        child: MaterialApp(
          theme: LatchTheme.dark(),
          home: const HostWorkspacePage(host: host),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(gateway.metricsHasListener, isTrue);

    await tester.tap(find.text('命令台'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(gateway.metricsHasListener, isTrue);

    await tester.enterText(
      find.byKey(const ValueKey<String>('command-input-field')),
      'ls /missing',
    );
    await tester.tap(find.byKey(const ValueKey<String>('run-command-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byKey(const ValueKey<String>('handoff-agent-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final field = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('agent-input-field')),
    );
    expect(field.controller!.text, contains('ls /missing'));
    expect(field.controller!.text, contains('ls: cannot access /missing'));
    expect(field.controller!.text, contains('退出码: 2'));
    expect(
      find.byKey(const ValueKey<String>('agent-selector')),
      findsOneWidget,
    );
    expect(find.text('工作台会话'), findsOneWidget);
    expect(gateway.metricsHasListener, isTrue);
  });

  testWidgets('workspace navigation is taller and switches glass blur', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostConsoleGatewayProvider.overrideWithValue(gateway),
          secureKeyValueStoreProvider.overrideWithValue(
            InMemorySecureKeyValueStore(),
          ),
        ],
        child: MaterialApp(
          theme: LatchTheme.dark(),
          home: const HostWorkspacePage(host: host),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final nav = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(nav.height, 56);
    expect(nav.overlayColor?.resolve(<WidgetState>{}), Colors.transparent);
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.extendBody, isTrue);
    final glass = find.byKey(
      const ValueKey<String>('workspace-navigation-glass'),
    );
    expect(tester.getRect(glass).bottom, closeTo(932 - 24, 0.5));
    expect(
      find.descendant(of: glass, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );

    void expectNavigationCentered(String label) {
      final indicator = tester.getRect(
        find.byKey(const ValueKey<String>('workspace-navigation-indicator')),
      );
      final navRect = tester.getRect(find.byType(NavigationBar));
      final labelRect = tester.getRect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      expect(indicator.center.dx, closeTo(labelRect.center.dx, 0.6));
      expect(indicator.center.dy, closeTo(navRect.center.dy, 0.6));
      final glassRect = tester.getRect(glass);
      expect(indicator.height, closeTo(navRect.height, 0.5));
      expect(indicator.top - glassRect.top, closeTo(6, 0.5));
      expect(glassRect.bottom - indicator.bottom, closeTo(6, 0.5));
    }

    expectNavigationCentered('监控');
    var indicatorRect = tester.getRect(
      find.byKey(const ValueKey<String>('workspace-navigation-indicator')),
    );
    var glassRect = tester.getRect(glass);
    expect(indicatorRect.left - glassRect.left, closeTo(6, 0.5));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(HostWorkspacePage)),
    );
    await container.read(appSettingsProvider.notifier).setLiquidGlass(false);
    await tester.pump();
    expect(
      find.descendant(of: glass, matching: find.byType(BackdropFilter)),
      findsNothing,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('workspace-tab-command')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expectNavigationCentered('命令台');
    final commandBar = tester.getRect(
      find.byKey(const ValueKey<String>('command-input-bar')),
    );
    final navRect = tester.getRect(glass);
    expect(commandBar.bottom, lessThanOrEqualTo(navRect.top));

    await tester.tap(find.byKey(const ValueKey<String>('workspace-tab-agent')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expectNavigationCentered('Agent');
    indicatorRect = tester.getRect(
      find.byKey(const ValueKey<String>('workspace-navigation-indicator')),
    );
    glassRect = tester.getRect(glass);
    expect(glassRect.right - indicatorRect.right, closeTo(6, 0.5));
    final agentBar = tester.getRect(
      find.byKey(const ValueKey<String>('agent-input-bar')),
    );
    expect(agentBar.bottom, lessThanOrEqualTo(navRect.top));
    expect(
      find.byKey(const ValueKey<String>('agent-input-field')),
      findsOneWidget,
    );
  });

  testWidgets(
    'agent workspace stays usable in landscape keyboard with approval',
    (tester) async {
      tester.view.physicalSize = const Size(800, 420);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      gateway.conversationMessages = const <AgentConversationMessageView>[
        AgentConversationMessageView(
          id: 'msg-1',
          role: 'user',
          text: '工作区正文',
          toolCalls: <AgentToolCallView>[],
          timestampMs: 100,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            hostConsoleGatewayProvider.overrideWithValue(gateway),
            secureKeyValueStoreProvider.overrideWithValue(
              InMemorySecureKeyValueStore(),
            ),
          ],
          child: MaterialApp(
            theme: LatchTheme.dark(),
            home: const HostWorkspacePage(host: host),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(
        find.byKey(const ValueKey<String>('workspace-tab-agent')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      gateway.emitAgentEvent(
        const AgentEventView(
          kind: AgentEventKind.promptDetected,
          promptType: 'confirm',
          summary: 'Allow this tool to run command?',
        ),
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 140);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      final approve = find.byKey(
        const ValueKey<String>('agent-approve-button'),
      );
      expect(approve, findsOneWidget);
      final rect = tester.getRect(approve);
      expect(rect.bottom, lessThanOrEqualTo(420 - 140));
      expect(tester.widget<FilledButton>(approve).onPressed, isNotNull);
      await tester.tap(approve);
      await tester.pump();
      expect(gateway.sentInputs.last.data, <int>[121, 13]);
    },
  );

  testWidgets('workspace preserves tab state when resizing across 960px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPlatformPolicyProvider.overrideWithValue(
            const AppPlatformPolicy(wideLayout: true),
          ),
          hostConsoleGatewayProvider.overrideWithValue(gateway),
          secureKeyValueStoreProvider.overrideWithValue(
            InMemorySecureKeyValueStore(),
          ),
        ],
        child: MaterialApp(
          theme: LatchTheme.dark(),
          home: const HostWorkspacePage(host: host),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byKey(const ValueKey<String>('workspace-tab-command')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey<String>('command-input-field')),
      'echo keep-me',
    );
    await tester.pump();

    tester.view.physicalSize = const Size(760, 800);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final field = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('command-input-field')),
    );
    expect(field.controller!.text, 'echo keep-me');
    expect(gateway.metricsHasListener, isTrue);
  });
}
