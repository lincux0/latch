import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/gateway/gateway_providers.dart';
import 'package:latch/core/gateway/host_console_gateway.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/features/agent_console/presentation/agent_console_page.dart';
import 'package:latch/features/hosts/models/host_profile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm/xterm.dart';

import '../../support/console_fakes.dart';

void main() {
  late FakeHostConsoleGateway gateway;
  late ValueNotifier<String?> draftNotifier;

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
    draftNotifier = ValueNotifier<String?>(null);
  });

  tearDown(() {
    gateway.dispose();
    draftNotifier.dispose();
  });

  Future<void> pumpAgent(
    WidgetTester tester, {
    Size size = const Size(430, 932),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [hostConsoleGatewayProvider.overrideWithValue(gateway)],
        child: MaterialApp(
          theme: LatchTheme.dark(),
          home: Scaffold(
            body: AgentConsolePage(host: host, draftNotifier: draftNotifier),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('bootstraps tmux session and renders summary/diff feed', (
    tester,
  ) async {
    await pumpAgent(tester);

    expect(gateway.attachedSessions, ['agent-main']);
    expect(
      find.byKey(const ValueKey<String>('tmux-session-agent-main')),
      findsOneWidget,
    );
    expect(gateway.resizes.last.cols, 90);
    expect(gateway.resizes.last.rows, 30);

    gateway.emitAgentEvent(
      const AgentEventView(
        kind: AgentEventKind.outputSummary,
        summary: '修复了构建脚本',
        diff: '+ fixed\n- broken\n+ added',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('修复了构建脚本'), findsOneWidget);
    expect(find.text('+ fixed'), findsOneWidget);
    expect(find.text('- broken'), findsOneWidget);
    expect(find.text('+ added'), findsOneWidget);
  });

  testWidgets('view switcher labels stay single-line without overflow', (
    tester,
  ) async {
    await pumpAgent(tester, size: const Size(360, 800));
    expect(tester.takeException(), isNull);
    final assist = tester.widget<Text>(
      find.byKey(const ValueKey<String>('agent-tab-assist')),
    );
    final terminal = tester.widget<Text>(
      find.byKey(const ValueKey<String>('agent-tab-terminal')),
    );
    expect(assist.data, '辅助视图');
    expect(assist.maxLines, 1);
    expect(assist.softWrap, isFalse);
    expect(terminal.data, '原始终端');
    expect(terminal.maxLines, 1);
    expect(terminal.softWrap, isFalse);
    expect(find.text('OpenCode 0'), findsOneWidget);
  });

  testWidgets('lists and opens discovered OpenCode sessions', (tester) async {
    gateway.agentSessions = const <AgentSessionView>[
      AgentSessionView(
        id: 'ses_abc123',
        title: '修复登录流程',
        directory: '/srv/app',
        updatedAtMs: 1765796160000,
        source: 'opencode',
      ),
      AgentSessionView(
        id: 'ses_def456',
        title: '重构监控页',
        directory: '/srv/monitor',
        updatedAtMs: 1765792560000,
        source: 'opencode',
      ),
    ];
    await pumpAgent(tester);

    expect(find.text('OpenCode 2'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('agent-opencode-sessions-button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('OpenCode 会话'), findsOneWidget);
    expect(find.text('修复登录流程'), findsOneWidget);
    expect(find.text('/srv/app'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('opencode-session-search')),
      '监控',
    );
    await tester.pump();
    expect(find.text('重构监控页'), findsOneWidget);
    expect(find.text('修复登录流程'), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey<String>('opencode-session-ses_def456')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      if (gateway.attachedSessions.last == 'latch-oc-ses_def456') {
        break;
      }
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(gateway.ensuredOpencodeSessions, ['ses_def456']);
    expect(gateway.ensuredOpencodeDirectories, ['/srv/monitor']);
    expect(gateway.attachedSessions.last, 'latch-oc-ses_def456');
    expect(
      find.byKey(const ValueKey<String>('tmux-session-latch-oc-ses_def456')),
      findsOneWidget,
    );
  });

  testWidgets('renders structured OpenCode chat and refreshes on summary', (
    tester,
  ) async {
    gateway.agentSessions = const <AgentSessionView>[
      AgentSessionView(
        id: 'ses_chat123',
        title: '对话测试',
        directory: '/srv/app',
        updatedAtMs: 1765796160000,
        source: 'opencode',
      ),
    ];
    gateway.conversationMessages = const <AgentConversationMessageView>[
      AgentConversationMessageView(
        id: 'm1',
        role: 'user',
        text: '帮我检查构建',
        toolCalls: <AgentToolCallView>[],
        timestampMs: 100,
      ),
      AgentConversationMessageView(
        id: 'm2',
        role: 'assistant',
        text:
            '## 检查结果\n- 修复 `build.gradle`\n- 已通过测试\n```dart\nprint("ok");\n```',
        toolCalls: <AgentToolCallView>[
          AgentToolCallView(name: 'shell', status: 'completed'),
        ],
        timestampMs: 200,
      ),
    ];
    await pumpAgent(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('agent-opencode-sessions-button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(
      find.byKey(const ValueKey<String>('opencode-session-ses_chat123')),
    );
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find
          .byKey(const ValueKey<String>('agent-conversation-list'))
          .evaluate()
          .isNotEmpty) {
        break;
      }
    }

    expect(
      find.byKey(const ValueKey<String>('agent-conversation-list')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('agent-user-m1')), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('agent-assistant-m2')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('agent-markdown-m2')),
      findsOneWidget,
    );
    expect(find.text('帮我检查构建'), findsOneWidget);
    expect(find.text('shell · 已完成'), findsOneWidget);
    final renderedText = tester
        .widgetList<SelectableText>(find.byType(SelectableText))
        .map((widget) => widget.data ?? widget.textSpan?.toPlainText() ?? '')
        .join('\n');
    expect(renderedText, contains('检查结果'));
    expect(renderedText, contains('build.gradle'));
    expect(renderedText, contains('print("ok")'));
    expect(gateway.conversationRequests.last.sessionId, 'ses_chat123');

    final requestCount = gateway.conversationRequests.length;
    gateway.conversationMessages = const <AgentConversationMessageView>[
      ...<AgentConversationMessageView>[
        AgentConversationMessageView(
          id: 'm1',
          role: 'user',
          text: '帮我检查构建',
          toolCalls: <AgentToolCallView>[],
          timestampMs: 100,
        ),
        AgentConversationMessageView(
          id: 'm2',
          role: 'assistant',
          text: '完成',
          toolCalls: <AgentToolCallView>[],
          timestampMs: 200,
        ),
        AgentConversationMessageView(
          id: 'm3',
          role: 'assistant',
          text: '新的回复',
          toolCalls: <AgentToolCallView>[],
          timestampMs: 300,
        ),
      ],
    ];
    gateway.emitAgentEvent(
      const AgentEventView(
        kind: AgentEventKind.outputSummary,
        summary: '更新',
        diff: '',
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 50));
    expect(gateway.conversationRequests.length, greaterThan(requestCount));
    expect(
      find.byKey(const ValueKey<String>('agent-assistant-m3')),
      findsOneWidget,
    );
  });

  testWidgets('shows guidance when no OpenCode sessions are detected', (
    tester,
  ) async {
    await pumpAgent(tester);
    expect(find.text('OpenCode 0'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('agent-opencode-sessions-button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byKey(const ValueKey<String>('opencode-sessions-empty')),
      findsOneWidget,
    );
  });

  testWidgets('approval prompt floats above input and sends approve key', (
    tester,
  ) async {
    await pumpAgent(tester);
    gateway.emitAgentEvent(
      const AgentEventView(
        kind: AgentEventKind.promptDetected,
        promptType: 'yes_no',
        summary: 'Allow this tool to run command? [y/N]',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      find.byKey(const ValueKey<String>('agent-approval-bar')),
      findsOneWidget,
    );
    expect(find.textContaining('Allow this tool'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('agent-approve-button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(gateway.sentInputs.last.data, utf8.encode('y\r'));
    expect(gateway.sentInputs.last.bracketed, isFalse);
    expect(
      find.byKey(const ValueKey<String>('agent-approval-bar')),
      findsNothing,
    );
  });

  testWidgets(
    'terminal view shows xterm, shortcut bar and sends control keys',
    (tester) async {
      await pumpAgent(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('agent-tab-terminal')),
      );
      await tester.pump();

      expect(find.byType(TerminalView), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('shortcut-esc')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('shortcut-ctrl-c')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('shortcut-shift-tab')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey<String>('shortcut-ctrl-c')));
      await tester.pump();
      expect(gateway.sentInputs.last.data, [3]);
      expect(gateway.sentInputs.last.bracketed, isFalse);

      await tester.tap(find.byKey(const ValueKey<String>('shortcut-up')));
      await tester.pump();
      expect(gateway.sentInputs.last.data, [27, 91, 65]);

      await tester.tap(find.byKey(const ValueKey<String>('agent-tab-assist')));
      await tester.pump();
      expect(find.byType(TerminalView), findsNothing);
    },
  );

  testWidgets(
    'input dock sends multiline UTF-8 via bracketed paste and clears',
    (tester) async {
      await pumpAgent(tester);
      const message = '第一行\n中文指令';
      await tester.enterText(
        find.byKey(const ValueKey<String>('agent-input-field')),
        message,
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('agent-send-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(gateway.sentInputs.last.data, utf8.encode(message));
      expect(gateway.sentInputs.last.bracketed, isTrue);
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey<String>('agent-input-field')),
      );
      expect(field.controller!.text, isEmpty);
      expect(find.text(message), findsWidgets);

      await tester.enterText(
        find.byKey(const ValueKey<String>('agent-input-field')),
        '临时内容',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('agent-clear-button')),
      );
      await tester.pump();
      final cleared = tester.widget<TextField>(
        find.byKey(const ValueKey<String>('agent-input-field')),
      );
      expect(cleared.controller!.text, isEmpty);
    },
  );

  testWidgets('handoff draft pre-fills input and switches to assist view', (
    tester,
  ) async {
    await pumpAgent(tester);
    await tester.tap(find.byKey(const ValueKey<String>('agent-tab-terminal')));
    await tester.pump();

    draftNotifier.value = '请排查以下命令的失败原因：ls /missing';
    await tester.pump();

    final field = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('agent-input-field')),
    );
    expect(field.controller!.text, contains('请排查以下命令的失败原因'));
    expect(find.byType(TerminalView), findsNothing);
  });
}
