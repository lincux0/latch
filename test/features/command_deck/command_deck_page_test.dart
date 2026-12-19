import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/gateway/gateway_providers.dart';
import 'package:latch/core/gateway/host_console_gateway.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/features/command_deck/presentation/command_deck_page.dart';
import 'package:latch/features/hosts/models/host_profile.dart';
import 'package:latch/widgets/blurred_edge_fade.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/console_fakes.dart';
import '../../support/fakes.dart';

void main() {
  late FakeHostConsoleGateway gateway;
  late FakeBiometricAuthenticator biometrics;
  String? handoffContext;

  const host = HostProfile(
    id: 'h1',
    name: '东京生产',
    host: '203.0.113.10',
    port: 22,
    username: 'deploy',
    osTag: 'Ubuntu 24.04',
  );

  setUp(() {
    gateway = FakeHostConsoleGateway();
    biometrics = FakeBiometricAuthenticator();
    handoffContext = null;
  });

  tearDown(() {
    gateway.dispose();
  });

  Future<void> pumpDeck(
    WidgetTester tester, {
    Map<String, String>? storedSettings,
  }) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostConsoleGatewayProvider.overrideWithValue(gateway),
          biometricAuthenticatorProvider.overrideWithValue(biometrics),
          secureKeyValueStoreProvider.overrideWithValue(
            InMemorySecureKeyValueStore(storedSettings),
          ),
        ],
        child: MaterialApp(
          theme: LatchTheme.dark(),
          home: Scaffold(
            body: CommandDeckPage(
              host: host,
              onHandoffToAgent: (context) => handoffContext = context,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> pumpSheet(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> runCommand(WidgetTester tester, String command) async {
    await tester.enterText(
      find.byKey(const ValueKey<String>('command-input-field')),
      command,
    );
    await tester.tap(find.byKey(const ValueKey<String>('run-command-button')));
    await pumpSheet(tester);
  }

  testWidgets(
    'safe command expands output by default with collapse and search',
    (tester) async {
      await pumpDeck(tester);
      await runCommand(tester, 'df -P');

      expect(gateway.executed.single.command, 'df -P');
      expect(gateway.executed.single.confirmed, isFalse);
      expect(
        find.byKey(const ValueKey<String>('command-block-1')),
        findsOneWidget,
      );
      expect(find.text('exit 0'), findsOneWidget);
      expect(find.textContaining('ok: df -P'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('command-output-1')),
        findsOneWidget,
      );

      expect(
        find.byKey(const ValueKey<String>('command-search-1')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey<String>('toggle-output-1')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('ok: df -P'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('command-output-1')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey<String>('toggle-output-1')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('ok: df -P'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('copy-command-1')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('command-search-toggle-1')),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('command-search-1')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('command-search-1')),
        'not-present',
      );
      await tester.pump();
      expect(find.text('(无匹配结果)'), findsOneWidget);
    },
  );

  testWidgets(
    'streams command output live with cleaned progress and ANSI sequences',
    (tester) async {
      final controller = StreamController<CommandStreamEventView>();
      gateway.executeStreamHandler = (hostId, command, confirmed) =>
          controller.stream;
      await pumpDeck(tester);

      await tester.enterText(
        find.byKey(const ValueKey<String>('command-input-field')),
        'opencode upgrade',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('run-command-button')),
      );
      await tester.pump();
      expect(find.text('运行中'), findsOneWidget);
      expect(find.text('等待输出…'), findsOneWidget);

      final progress = utf8.encode(
        'Upgrade\nDownloading 10%\rDownloading 100%\n\x1b[?25l',
      );
      controller.add(
        CommandStreamEventView(
          kind: CommandStreamEventKind.stdout,
          bytes: progress.sublist(0, 8),
        ),
      );
      controller.add(
        CommandStreamEventView(
          kind: CommandStreamEventKind.stdout,
          bytes: progress.sublist(8),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('运行中'), findsOneWidget);
      expect(find.textContaining('Downloading 100%'), findsOneWidget);
      expect(find.textContaining('?25'), findsNothing);

      controller.add(
        const CommandStreamEventView(
          kind: CommandStreamEventKind.finished,
          block: CommandBlockView(
            command: 'opencode upgrade',
            exitCode: 0,
            stdout: 'Upgrade\nDownloading 100%\n',
            stderr: '',
            durationMs: 1200,
            truncated: false,
          ),
        ),
      );
      unawaited(controller.close());
      await pumpSheet(tester);
      expect(find.text('运行中'), findsNothing);
      expect(find.text('exit 0'), findsOneWidget);
      expect(find.textContaining('Downloading 100%'), findsOneWidget);
    },
  );

  testWidgets('stream failure removes pending block and reports error', (
    tester,
  ) async {
    final controller = StreamController<CommandStreamEventView>();
    gateway.executeStreamHandler = (hostId, command, confirmed) =>
        controller.stream;
    await pumpDeck(tester);

    await tester.enterText(
      find.byKey(const ValueKey<String>('command-input-field')),
      'sleep 100',
    );
    await tester.tap(find.byKey(const ValueKey<String>('run-command-button')));
    await tester.pump();
    controller.add(
      CommandStreamEventView(
        kind: CommandStreamEventKind.stdout,
        bytes: utf8.encode('partial output\n'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.textContaining('partial output'), findsOneWidget);

    controller.add(
      const CommandStreamEventView(
        kind: CommandStreamEventKind.failed,
        error: 'command timed out after 30000 ms',
      ),
    );
    unawaited(controller.close());
    await pumpSheet(tester);
    expect(find.textContaining('执行失败：command timed out'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('command-block-1')),
      findsNothing,
    );
    expect(find.text('运行中'), findsNothing);
  });

  testWidgets('empty command output hides output box and toggle', (
    tester,
  ) async {
    gateway.commandResults['true'] = const CommandBlockView(
      command: 'true',
      exitCode: 0,
      stdout: '',
      stderr: '',
      durationMs: 4,
      truncated: false,
    );
    await pumpDeck(tester);
    await runCommand(tester, 'true');

    expect(
      find.byKey(const ValueKey<String>('command-block-1')),
      findsOneWidget,
    );
    expect(find.text('exit 0'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('command-output-1')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('command-search-1')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('command-search-toggle-1')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey<String>('toggle-output-1')), findsNothing);
  });

  testWidgets('long command output is height-limited and scrollable', (
    tester,
  ) async {
    final longOutput = List<String>.generate(
      40,
      (index) => 'line $index',
    ).join('\n');
    gateway.commandResults['seq 40'] = CommandBlockView(
      command: 'seq 40',
      exitCode: 0,
      stdout: longOutput,
      stderr: '',
      durationMs: 9,
      truncated: false,
    );
    await pumpDeck(tester);
    await runCommand(tester, 'seq 40');

    final output = find.byKey(const ValueKey<String>('command-output-1'));
    expect(output, findsOneWidget);
    expect(tester.getSize(output).height, lessThanOrEqualTo(217));
    await tester.drag(output, const Offset(0, -120));
    await tester.pump();
    expect(find.text(longOutput), findsOneWidget);
  });

  testWidgets(
    'input bar uses unified liquid glass field and circular send button',
    (tester) async {
      await pumpDeck(tester);
      final bar = find.byKey(const ValueKey<String>('command-input-bar'));
      expect(bar, findsOneWidget);
      expect(
        find.descendant(of: bar, matching: find.byType(BackdropFilter)),
        findsOneWidget,
      );
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey<String>('run-command-button')),
      );
      expect(
        button.style?.shape?.resolve(<WidgetState>{}),
        isA<CircleBorder>(),
      );
    },
  );

  testWidgets('liquid glass setting disables blur on the input bar', (
    tester,
  ) async {
    await pumpDeck(
      tester,
      storedSettings: <String, String>{
        'latch.settings.v1': jsonEncode(<String, Object>{'liquidGlass': false}),
      },
    );
    final bar = find.byKey(const ValueKey<String>('command-input-bar'));
    expect(
      find.descendant(of: bar, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
  });

  testWidgets('command input uses normal keyboard and enter sends by default', (
    tester,
  ) async {
    await pumpDeck(tester);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('command-input-field')),
    );
    expect(field.autocorrect, isTrue);
    expect(field.enableSuggestions, isTrue);
    expect(field.keyboardType, TextInputType.text);
    expect(field.textInputAction, TextInputAction.send);

    await tester.enterText(
      find.byKey(const ValueKey<String>('command-input-field')),
      'uptime',
    );
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await pumpSheet(tester);
    expect(gateway.executed.single.command, 'uptime');
  });

  testWidgets('enter inserts newline when send-on-enter is disabled', (
    tester,
  ) async {
    await pumpDeck(
      tester,
      storedSettings: <String, String>{
        'latch.settings.v1': jsonEncode(<String, Object>{
          'sampleIntervalMs': 3000,
          'sendCommandOnEnter': false,
        }),
      },
    );
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('command-input-field')),
    );
    expect(field.keyboardType, TextInputType.multiline);
    expect(field.textInputAction, TextInputAction.newline);
    expect(field.maxLines, 3);

    await tester.enterText(
      find.byKey(const ValueKey<String>('command-input-field')),
      'echo first',
    );
    await tester.testTextInput.receiveAction(TextInputAction.newline);
    await pumpSheet(tester);
    expect(gateway.executed, isEmpty);
  });

  testWidgets('quick actions show by default without empty helper text', (
    tester,
  ) async {
    await pumpDeck(tester);
    expect(find.text('快捷动作'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('action-card-serviceLogs')),
      findsOneWidget,
    );
    expect(find.text('还没有命令块'), findsOneWidget);
    expect(find.textContaining('从上方快捷动作开始'), findsNothing);
  });

  testWidgets('quick actions can be hidden from settings', (tester) async {
    await pumpDeck(
      tester,
      storedSettings: <String, String>{
        'latch.settings.v1': jsonEncode(<String, Object>{
          'showQuickActions': false,
        }),
      },
    );
    expect(find.text('快捷动作'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('action-card-serviceLogs')),
      findsNothing,
    );
    expect(find.text('还没有命令块'), findsOneWidget);
  });

  testWidgets(
    'mutating command skips confirmation when enabled while high-risk still blocks',
    (tester) async {
      await pumpDeck(
        tester,
        storedSettings: <String, String>{
          'latch.settings.v1': jsonEncode(<String, Object>{
            'skipMutatingConfirmation': true,
          }),
        },
      );
      await runCommand(tester, 'systemctl restart nginx');
      expect(gateway.executed.single.command, 'systemctl restart nginx');
      expect(gateway.executed.single.confirmed, isFalse);
      expect(find.text('确认执行变更命令'), findsNothing);

      await runCommand(tester, 'rm -rf /tmp/cache');
      expect(find.text('高危命令拦截'), findsOneWidget);
      expect(gateway.executed, hasLength(1));
    },
  );

  testWidgets('failed command exposes handoff action with error context', (
    tester,
  ) async {
    gateway.commandResults['ls /missing'] = const CommandBlockView(
      command: 'ls /missing',
      exitCode: 1,
      stdout: '',
      stderr: 'ls: cannot access /missing',
      durationMs: 12,
      truncated: false,
    );
    await pumpDeck(tester);
    await runCommand(tester, 'ls /missing');

    expect(find.text('exit 1'), findsOneWidget);
    final handoff = find.byKey(const ValueKey<String>('handoff-agent-1'));
    expect(handoff, findsOneWidget);
    await tester.tap(handoff);
    await tester.pump();

    expect(handoffContext, isNotNull);
    expect(handoffContext, contains('ls /missing'));
    expect(handoffContext, contains('退出码: 1'));
    expect(handoffContext, contains('ls: cannot access /missing'));
  });

  testWidgets('mutating command requires light confirmation before execution', (
    tester,
  ) async {
    await pumpDeck(tester);
    await runCommand(tester, 'systemctl restart nginx');

    expect(gateway.executed, isEmpty);
    expect(find.text('确认执行变更命令'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('mutating-confirm-button')),
    );
    await pumpSheet(tester);

    expect(gateway.executed.single.command, 'systemctl restart nginx');
    expect(gateway.executed.single.confirmed, isFalse);
  });

  testWidgets(
    'high-risk command is blocked until biometric release and sends confirmed',
    (tester) async {
      biometrics.allowed = false;
      await pumpDeck(tester);
      await runCommand(tester, 'rm -rf /tmp/cache');

      expect(gateway.executed, isEmpty);
      expect(find.text('高危命令拦截'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('high-risk-biometric-button')),
      );
      await pumpSheet(tester);
      expect(gateway.executed, isEmpty);
      expect(find.text('高危命令拦截'), findsOneWidget);

      biometrics.allowed = true;
      await tester.tap(
        find.byKey(const ValueKey<String>('high-risk-biometric-button')),
      );
      await pumpSheet(tester);
      expect(gateway.executed.single.command, 'rm -rf /tmp/cache');
      expect(gateway.executed.single.confirmed, isTrue);
    },
  );

  testWidgets('action deck parameter form builds and executes command', (
    tester,
  ) async {
    await pumpDeck(tester);
    final actionCard = find.byKey(
      const ValueKey<String>('action-card-serviceLogs'),
    );
    expect(
      find.descendant(
        of: actionCard,
        matching: find.byIcon(Icons.subject_rounded),
      ),
      findsOneWidget,
    );
    await tester.tap(actionCard);
    await pumpSheet(tester);
    final serviceDropdown = tester.widget<DropdownButton<String>>(
      find.byKey(const ValueKey<String>('action-service-dropdown')),
    );
    expect(serviceDropdown.elevation, 0);
    expect(find.text('将执行'), findsOneWidget);
    expect(find.text('journalctl -u nginx -n 100 --no-pager'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('action-run-button')));
    await pumpSheet(tester);

    expect(
      gateway.executed.single.command,
      'journalctl -u nginx -n 100 --no-pager',
    );
    expect(gateway.executed.single.confirmed, isFalse);
  });

  testWidgets('slide-to-confirm high-risk sheet requires a full swipe', (
    tester,
  ) async {
    await pumpDeck(tester);
    await runCommand(tester, 'rm -rf /srv');

    expect(find.text('高危命令拦截'), findsOneWidget);
    final slider = find.byKey(const ValueKey<String>('slide-to-confirm'));
    await tester.drag(slider, const Offset(520, 0));
    await pumpSheet(tester);

    expect(gateway.executed.single.command, 'rm -rf /srv');
    expect(gateway.executed.single.confirmed, isTrue);
  });

  testWidgets('editing the command draft while running keeps the new text', (
    tester,
  ) async {
    gateway.commandResults['first'] = const CommandBlockView(
      command: 'first',
      exitCode: 0,
      stdout: 'done',
      stderr: '',
      durationMs: 5,
      truncated: false,
    );
    final gate = Completer<void>();
    gateway.executeGate = gate;
    await pumpDeck(tester);

    final field = find.byKey(const ValueKey<String>('command-input-field'));
    await tester.enterText(field, 'first');
    await tester.tap(find.byKey(const ValueKey<String>('run-command-button')));
    await tester.pump();
    await tester.enterText(field, 'second draft');
    await tester.pump();

    gate.complete();
    await pumpSheet(tester);

    expect(tester.widget<TextField>(field).controller!.text, 'second draft');
    expect(
      find.byKey(const ValueKey<String>('command-block-1')),
      findsOneWidget,
    );
  });

  testWidgets('history trims oldest entries and shows a clear notice', (
    tester,
  ) async {
    for (var i = 1; i <= 21; i++) {
      gateway.commandResults['cmd$i'] = CommandBlockView(
        command: 'cmd$i',
        exitCode: 0,
        stdout: 'out$i',
        stderr: '',
        durationMs: 1,
        truncated: false,
      );
    }
    await pumpDeck(tester);
    for (var i = 1; i <= 21; i++) {
      await runCommand(tester, 'cmd$i');
    }

    expect(
      find.byKey(const ValueKey<String>('command-history-trimmed-notice')),
      findsOneWidget,
    );
    expect(find.textContaining('已清理 1 条较早命令输出'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('command-block-1')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('command-block-21')),
      findsOneWidget,
    );
  });

  testWidgets(
    'new command collapses previous output and search defaults hidden',
    (tester) async {
      gateway.commandResults['cmd1'] = const CommandBlockView(
        command: 'cmd1',
        exitCode: 0,
        stdout: 'first output',
        stderr: '',
        durationMs: 2,
        truncated: false,
      );
      gateway.commandResults['cmd2'] = const CommandBlockView(
        command: 'cmd2',
        exitCode: 0,
        stdout: 'second output',
        stderr: '',
        durationMs: 2,
        truncated: false,
      );
      await pumpDeck(tester);

      await runCommand(tester, 'cmd1');
      expect(
        find.byKey(const ValueKey<String>('command-output-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('command-search-1')),
        findsNothing,
      );

      await runCommand(tester, 'cmd2');
      expect(
        find.byKey(const ValueKey<String>('command-output-1')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('command-output-2')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey<String>('toggle-output-1')));
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('command-output-1')),
        findsOneWidget,
      );
    },
  );
  testWidgets('command content has a blurred top edge transition', (
    tester,
  ) async {
    await pumpDeck(tester);
    expect(find.byType(BlurredEdgeFade), findsOneWidget);
    expect(
      tester.widget<BlurredEdgeFade>(find.byType(BlurredEdgeFade)).height,
      92,
    );
  });

  testWidgets('command list reserves bottomInset above floating input bar', (
    tester,
  ) async {
    tester.view.padding = const FakeViewPadding(bottom: 96);
    addTearDown(tester.view.resetPadding);
    gateway.commandResults['ls'] = const CommandBlockView(
      command: 'ls',
      exitCode: 0,
      stdout: 'ok',
      stderr: '',
      durationMs: 2,
      truncated: false,
    );
    await pumpDeck(tester);
    await runCommand(tester, 'ls');

    final list = tester.widget<ListView>(
      find.byWidgetPredicate(
        (widget) =>
            widget is ListView && widget.scrollDirection == Axis.vertical,
      ),
    );
    expect(list.padding, isA<EdgeInsets>());
    expect((list.padding! as EdgeInsets).bottom, greaterThanOrEqualTo(96 + 108));
  });
}
