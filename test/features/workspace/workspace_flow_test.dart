import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/gateway/gateway_providers.dart';
import 'package:latch/core/gateway/host_console_gateway.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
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
}
