import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/gateway/gateway_providers.dart';
import 'package:latch/core/gateway/host_console_gateway.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/features/agent_console/models/agent_cli.dart';
import 'package:latch/features/agent_console/presentation/agent_console_page.dart';
import 'package:latch/features/hosts/models/host_connection.dart';
import 'package:latch/features/hosts/models/host_profile.dart';
import 'package:latch/features/hosts/state/host_controllers.dart';
import 'package:latch/widgets/blurred_edge_fade.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/console_fakes.dart';
import '../../support/fakes.dart';

class _TestHostConnectionController extends HostConnectionController {
  void setPhase(String hostId, HostConnectionPhase phase) {
    final status = switch (phase) {
      HostConnectionPhase.disconnected =>
        const HostConnectionStatus.disconnected(),
      HostConnectionPhase.connecting => const HostConnectionStatus.connecting(),
      HostConnectionPhase.connected => const HostConnectionStatus.connected(),
      HostConnectionPhase.reconnecting =>
        const HostConnectionStatus.reconnecting(),
      HostConnectionPhase.failed => const HostConnectionStatus.failed(
        reason: 'failed',
      ),
    };
    state = <String, HostRuntime>{
      ...state,
      hostId: HostRuntime(status: status),
    };
  }
}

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

  const opencodeSession = AgentSessionView(
    id: 'ses_abc123',
    title: '修复登录流程',
    directory: '/srv/app',
    updatedAtMs: 1765796160000,
    source: 'opencode',
  );
  const opencodeSession2 = AgentSessionView(
    id: 'ses_def456',
    title: '重构监控页',
    directory: '/srv/monitor',
    updatedAtMs: 1765792560000,
    source: 'opencode',
  );
  const claudeSession = AgentSessionView(
    id: 'claude-session-1',
    title: 'Claude 代码审查',
    directory: '/srv/claude',
    updatedAtMs: 1765796000000,
    source: 'claude',
  );
  const codexSession = AgentSessionView(
    id: 'codex-session-1',
    title: 'Codex 修复任务',
    directory: '/srv/codex',
    updatedAtMs: 1765795000000,
    source: 'codex',
  );
  const antigravitySession = AgentSessionView(
    id: 'agy-session-1',
    title: 'Antigravity 调研',
    directory: '/srv/agy',
    updatedAtMs: 1765794000000,
    source: 'antigravity',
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
    Map<String, String>? storedValues,
    FakeHostSessionGateway? sessionGateway,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostConsoleGatewayProvider.overrideWithValue(gateway),
          if (sessionGateway != null)
            hostSessionGatewayProvider.overrideWithValue(sessionGateway),
          secureKeyValueStoreProvider.overrideWithValue(
            InMemorySecureKeyValueStore(storedValues),
          ),
          hostConnectionProvider.overrideWith(
            _TestHostConnectionController.new,
          ),
        ],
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

  Future<void> pumpUntil(
    WidgetTester tester,
    bool Function() condition, {
    int attempts = 20,
  }) async {
    for (var i = 0; i < attempts; i++) {
      if (condition()) {
        return;
      }
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets(
    'shows session title, default agent, and no multi-session chips',
    (tester) async {
      gateway.agentSessions = const <AgentSessionView>[
        opencodeSession,
        opencodeSession2,
      ];
      await pumpAgent(tester);

      expect(gateway.agentSessionRequests.single.source, 'opencode');
      expect(gateway.ensuredAgentSessions, ['ses_abc123']);
      expect(gateway.ensuredAgentSources, ['opencode']);
      expect(gateway.attachedSessions.last, startsWith('latch-oc-'));
      expect(
        find.byKey(const ValueKey<String>('agent-selector')),
        findsOneWidget,
      );
      final selector = tester.widget<PopupMenuButton<AgentCli>>(
        find.byKey(const ValueKey<String>('agent-selector')),
      );
      expect(selector.elevation, 0);
      expect(selector.shadowColor, Colors.transparent);
      expect(selector.surfaceTintColor, Colors.transparent);
      expect(find.text('OpenCode'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('agent-session-title')),
        findsOneWidget,
      );
      expect(find.text('修复登录流程'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('tmux-session-agent-main')),
        findsNothing,
      );
      expect(gateway.resizes.last.cols, 90);
      expect(gateway.resizes.last.rows, 30);
    },
  );

  testWidgets('removes original terminal switcher and shortcut controls', (
    tester,
  ) async {
    gateway.agentSessions = const <AgentSessionView>[opencodeSession];
    await pumpAgent(tester, size: const Size(360, 800));
    expect(tester.takeException(), isNull);

    expect(
      find.byKey(const ValueKey<String>('agent-view-segmented')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('agent-view-segmented')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('agent-tab-terminal')),
      findsNothing,
    );
    expect(find.text('辅助视图'), findsNothing);
    expect(find.text('原始终端'), findsNothing);
    expect(find.byKey(const ValueKey<String>('shortcut-esc')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('agent-input-field')),
      findsOneWidget,
    );

    gateway.emitAgentEvent(
      AgentEventView(
        kind: AgentEventKind.rawPtyChunk,
        rawBytes: utf8.encode('ignored terminal output'),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('switches agent via dropdown and loads that agent sessions', (
    tester,
  ) async {
    gateway.agentSessions = const <AgentSessionView>[
      opencodeSession,
      claudeSession,
      codexSession,
      antigravitySession,
    ];
    await pumpAgent(tester);

    await tester.tap(find.byKey(const ValueKey<String>('agent-selector')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.byKey(const ValueKey<String>('agent-option-claude')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('agent-option-codex')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('agent-option-antigravity')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('agent-option-claude')));
    await pumpUntil(
      tester,
      () => find.text('Claude 代码审查').evaluate().isNotEmpty,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(gateway.agentSessionRequests.last.source, 'claude');
    expect(gateway.attachedSessions.last, startsWith('latch-cc-'));
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('agent-selector-label')),
          )
          .data,
      'Claude Code',
    );
    expect(find.text('Claude 代码审查'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('agent-selector')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey<String>('agent-option-codex')));
    await pumpUntil(
      tester,
      () => find.text('Codex 修复任务').evaluate().isNotEmpty,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(gateway.attachedSessions.last, startsWith('latch-cx-'));
    expect(find.text('Codex 修复任务'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('agent-selector')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find.byKey(const ValueKey<String>('agent-option-antigravity')),
    );
    await pumpUntil(
      tester,
      () => find.text('Antigravity 调研').evaluate().isNotEmpty,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(gateway.attachedSessions.last, startsWith('latch-ag-'));
    expect(find.text('Antigravity 调研'), findsOneWidget);
  });

  testWidgets('restores last viewed agent session on entry', (tester) async {
    gateway.agentSessions = const <AgentSessionView>[
      opencodeSession,
      claudeSession,
    ];
    final stored = <String, String>{
      'latch.agent.last_viewed.v1.h1': jsonEncode(<String, Object>{
        'source': 'claude',
        'sessionId': 'claude-session-1',
      }),
    };
    await pumpAgent(tester, storedValues: stored);

    expect(gateway.agentSessionRequests.single.source, 'claude');
    expect(gateway.ensuredAgentSessions, ['claude-session-1']);
    expect(gateway.attachedSessions.last, startsWith('latch-cc-'));
    expect(find.text('Claude 代码审查'), findsOneWidget);
  });

  testWidgets('session picker switches session and persists last viewed', (
    tester,
  ) async {
    gateway.agentSessions = const <AgentSessionView>[
      opencodeSession,
      opencodeSession2,
    ];
    final store = InMemorySecureKeyValueStore();
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostConsoleGatewayProvider.overrideWithValue(gateway),
          secureKeyValueStoreProvider.overrideWithValue(store),
        ],
        child: MaterialApp(
          theme: LatchTheme.dark(),
          home: Scaffold(
            body: AgentConsolePage(host: host, draftNotifier: draftNotifier),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 150));

    await tester.tap(
      find.byKey(const ValueKey<String>('agent-session-title-button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('OpenCode 会话'), findsOneWidget);
    expect(find.text('重构监控页'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('agent-session-search')),
      '监控',
    );
    await tester.pump();
    expect(find.text('重构监控页'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('agent-session-ses_abc123')),
      findsNothing,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('agent-session-ses_def456')),
    );
    await pumpUntil(
      tester,
      () => gateway.ensuredAgentSessions.contains('ses_def456'),
    );
    await pumpUntil(tester, () => find.text('重构监控页').evaluate().isNotEmpty);
    expect(gateway.attachedSessions.last, startsWith('latch-oc-'));
    expect(
      find.byKey(const ValueKey<String>('agent-session-title')),
      findsOneWidget,
    );
    final saved = jsonDecode(
      store.snapshot()['latch.agent.last_viewed.v1.h1']!,
    ) as Map<String, dynamic>;
    expect(saved['source'], 'opencode');
    expect(saved['sessionId'], 'ses_def456');
  });

  testWidgets('renders structured chat, work process, and rounded inline code', (
    tester,
  ) async {
    gateway.agentSessions = const <AgentSessionView>[opencodeSession];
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
        reasoning: '先检查构建脚本',
        toolCalls: <AgentToolCallView>[
          AgentToolCallView(
            name: 'shell',
            status: 'completed',
            detail: 'ls -la',
          ),
          AgentToolCallView(
            name: 'shell',
            status: 'completed',
            detail: 'cat build.gradle',
          ),
        ],
        timestampMs: 200,
      ),
    ];
    await pumpAgent(tester);
    await pumpUntil(
      tester,
      () => find
          .byKey(const ValueKey<String>('agent-conversation-list'))
          .evaluate()
          .isNotEmpty,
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
    expect(gateway.conversationRequests.last.source, 'opencode');
    expect(gateway.conversationRequests.last.sessionId, 'ses_abc123');

    // Work process is collapsed by default and can be expanded.
    expect(
      find.byKey(const ValueKey<String>('agent-work-toggle-m2')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('agent-work-tool-m2-0')),
      findsNothing,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('agent-work-toggle-m2')),
    );
    await tester.pump();
    expect(find.text('先检查构建脚本'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('agent-work-tool-m2-0')),
      findsOneWidget,
    );
    expect(find.text('shell · 已完成'), findsNWidgets(2));
    expect(find.text('ls -la'), findsOneWidget);
    expect(find.text('cat build.gradle'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('agent-work-tool-m2-0')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('agent-work-tool-m2-1')),
      findsOneWidget,
    );

    // Inline code renders as a rounded highlighted chip.
    final inlineCodeText = find.text('build.gradle');
    expect(inlineCodeText, findsOneWidget);
    final chip = tester.widget<Container>(
      find.ancestor(of: inlineCodeText, matching: find.byType(Container)).first,
    );
    final decoration = chip.decoration! as BoxDecoration;
    expect(decoration.borderRadius, isNotNull);

    final renderedText = tester
        .widgetList<SelectableText>(find.byType(SelectableText))
        .map((widget) => widget.data ?? widget.textSpan?.toPlainText() ?? '')
        .join('\n');
    expect(renderedText, contains('检查结果'));
    expect(renderedText, contains('已通过测试'));
    expect(renderedText, contains('print("ok")'));

    final requestCount = gateway.conversationRequests.length;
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

  testWidgets(
    'work process can be hidden or expanded by default via settings',
    (tester) async {
      gateway.agentSessions = const <AgentSessionView>[opencodeSession];
      gateway.conversationMessages = const <AgentConversationMessageView>[
        AgentConversationMessageView(
          id: 'm1',
          role: 'assistant',
          text: '完成',
          reasoning: '内部推理',
          toolCalls: <AgentToolCallView>[
            AgentToolCallView(name: 'shell', status: 'completed'),
          ],
          timestampMs: 100,
        ),
      ];
      await pumpAgent(
        tester,
        storedValues: <String, String>{
          'latch.settings.v1': jsonEncode(<String, Object>{
            'showAgentWorkProcess': false,
          }),
        },
      );
      await pumpUntil(
        tester,
        () => find
            .byKey(const ValueKey<String>('agent-conversation-list'))
            .evaluate()
            .isNotEmpty,
      );
      expect(find.text('完成'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('agent-work-toggle-m1')),
        findsNothing,
      );
      expect(find.text('内部推理'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      gateway.conversationMessages = const <AgentConversationMessageView>[
        AgentConversationMessageView(
          id: 'm1',
          role: 'assistant',
          text: '完成',
          reasoning: '内部推理',
          toolCalls: <AgentToolCallView>[
            AgentToolCallView(name: 'shell', status: 'completed'),
          ],
          timestampMs: 100,
        ),
      ];
      await pumpAgent(
        tester,
        storedValues: <String, String>{
          'latch.settings.v1': jsonEncode(<String, Object>{
            'showAgentWorkProcess': true,
            'collapseAgentWorkProcess': false,
          }),
        },
      );
      await pumpUntil(
        tester,
        () => find
            .byKey(const ValueKey<String>('agent-conversation-list'))
            .evaluate()
            .isNotEmpty,
      );
      expect(
        find.byKey(const ValueKey<String>('agent-work-tool-m1-0')),
        findsOneWidget,
      );
      expect(find.text('内部推理'), findsOneWidget);
    },
  );

  testWidgets('shows guidance when no sessions are detected', (tester) async {
    await pumpAgent(tester);
    expect(find.text('暂无 OpenCode 会话'), findsWidgets);
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('agent-session-title')),
          )
          .data,
      '暂无 OpenCode 会话',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('agent-session-title-button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byKey(const ValueKey<String>('agent-sessions-empty')),
      findsOneWidget,
    );
  });

  testWidgets('approval prompt floats above input and sends approve key', (
    tester,
  ) async {
    gateway.agentSessions = const <AgentSessionView>[opencodeSession];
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

  test('agentPromptResponseBytes matches promptType and menu cues', () {
    expect(
      agentPromptResponseBytes(
        'approve',
        promptType: 'permission_confirm',
        summary: 'Do you want to proceed?\n❯ 1. Yes\n2. No',
      ),
      utf8.encode('1\r'),
    );
    expect(
      agentPromptResponseBytes(
        'reject',
        promptType: 'selection',
        summary: '1. Yes\n2. No',
      ),
      utf8.encode('2\r'),
    );
    expect(
      agentPromptResponseBytes(
        'approve',
        promptType: 'confirm',
        summary: 'Press Enter to continue',
      ),
      utf8.encode('\r'),
    );
    expect(
      agentPromptResponseBytes(
        'reject',
        promptType: 'confirm',
        summary: 'Press Enter to continue',
      ),
      const <int>[0x1b],
    );
    expect(
      agentPromptResponseBytes(
        'reject',
        promptType: 'yes_no',
        summary: 'Continue? [y/N]',
      ),
      utf8.encode('n\r'),
    );
    expect(
      agentPromptResponseBytes('abort', promptType: 'selection'),
      const <int>[0x03],
    );
  });

  testWidgets(
    'input dock sends multiline UTF-8 via bracketed paste and clears',
    (tester) async {
      gateway.agentSessions = const <AgentSessionView>[opencodeSession];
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
      expect(
        find.byKey(const ValueKey<String>('agent-clear-button')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('agent-paste-button')),
        findsNothing,
      );

      gateway.conversationMessages = const <AgentConversationMessageView>[
        AgentConversationMessageView(
          id: 'u1',
          role: 'user',
          text: '第一行\n中文指令',
          toolCalls: <AgentToolCallView>[],
          timestampMs: 100,
        ),
      ];
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('第一行\n中文指令'), findsOneWidget);
    },
  );

  testWidgets(
    'work process lists thoughts and tools separately with expandable details',
    (tester) async {
      gateway.agentSessions = const <AgentSessionView>[opencodeSession];
      gateway.conversationMessages = const <AgentConversationMessageView>[
        AgentConversationMessageView(
          id: 'm1',
          role: 'assistant',
          text: '完成',
          reasoning: '## 第一步\n先检查配置\n\n第二步：运行测试',
          toolCalls: <AgentToolCallView>[
            AgentToolCallView(
              name: 'shell',
              status: 'completed',
              detail: 'ls -la',
            ),
            AgentToolCallView(
              name: 'shell',
              status: 'completed',
              detail: 'cat build.gradle',
            ),
          ],
          timestampMs: 100,
        ),
      ];
      await pumpAgent(
        tester,
        storedValues: <String, String>{
          'latch.settings.v1': jsonEncode(<String, Object>{
            'showAgentWorkProcess': true,
            'collapseAgentWorkProcess': false,
          }),
        },
      );
      await pumpUntil(
        tester,
        () => find
            .byKey(const ValueKey<String>('agent-conversation-list'))
            .evaluate()
            .isNotEmpty,
      );

      expect(
        find.byKey(const ValueKey<String>('agent-work-thought-m1-0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('agent-work-thought-m1-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('agent-work-tool-m1-0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('agent-work-tool-m1-1')),
        findsOneWidget,
      );
      final workList = find.byKey(const ValueKey<String>('agent-work-list-m1'));
      expect(
        find.descendant(of: workList, matching: find.byType(Divider)),
        findsNothing,
      );
      expect(
        find.descendant(
          of: workList,
          matching: find.byWidgetPredicate(
            (widget) => widget is Container && widget.decoration != null,
          ),
        ),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('agent-work-thought-detail-m1-0')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('agent-work-tool-detail-m1-0')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('agent-work-thought-m1-0')),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('agent-work-thought-detail-m1-0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('agent-work-thought-detail-m1-1')),
        findsNothing,
      );
      final renderedThought = tester
          .widgetList<SelectableText>(find.byType(SelectableText))
          .map((widget) => widget.data ?? widget.textSpan?.toPlainText() ?? '')
          .join('\n');
      expect(renderedThought, contains('先检查配置'));

      await tester.tap(
        find.byKey(const ValueKey<String>('agent-work-tool-m1-0')),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('agent-work-tool-detail-m1-0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('agent-work-tool-detail-m1-1')),
        findsNothing,
      );
      expect(find.text('ls -la'), findsOneWidget);
    },
  );

  testWidgets('handoff draft pre-fills the conversation input', (tester) async {
    gateway.agentSessions = const <AgentSessionView>[opencodeSession];
    await pumpAgent(tester);

    draftNotifier.value = '请排查以下命令的失败原因：ls /missing';
    await tester.pump();

    final field = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('agent-input-field')),
    );
    expect(field.controller!.text, contains('请排查以下命令的失败原因'));
    expect(
      find.byKey(const ValueKey<String>('agent-view-segmented')),
      findsNothing,
    );
  });

  testWidgets(
    'attachment confirmation gates input and switching detaches old attachment',
    (tester) async {
      gateway.agentSessions = const <AgentSessionView>[
        opencodeSession,
        claudeSession,
      ];
      gateway.autoEmitAttached = false;
      await pumpAgent(tester);
      await pumpUntil(tester, () => gateway.attachedAttachmentIds.isNotEmpty);
      final firstAttachment = gateway.attachedAttachmentIds.single;

      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey<String>('agent-input-field')),
            )
            .enabled,
        isFalse,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey<String>('agent-send-button')),
            )
            .onPressed,
        isNull,
      );

      gateway.emitAgentAttached(firstAttachment);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey<String>('agent-input-field')),
            )
            .enabled,
        isTrue,
      );

      gateway.autoEmitAttached = true;
      final listGate = Completer<void>();
      gateway.agentListGate = listGate;
      await tester.tap(find.byKey(const ValueKey<String>('agent-selector')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(
        find.byKey(const ValueKey<String>('agent-option-claude')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(gateway.detachedAttachments, <String>[firstAttachment]);
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey<String>('agent-input-field')),
            )
            .enabled,
        isFalse,
      );
      gateway.emitAgentEventFor(
        firstAttachment,
        const AgentEventView(
          kind: AgentEventKind.promptDetected,
          promptType: 'confirm',
          summary: 'stale prompt',
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('agent-approval-bar')),
        findsNothing,
      );

      gateway.agentListGate = null;
      listGate.complete();
      await pumpUntil(tester, () => gateway.attachedAttachmentIds.length == 2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(gateway.attachedAttachmentIds.last, isNot(firstAttachment));
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey<String>('agent-input-field')),
            )
            .enabled,
        isTrue,
      );
    },
  );

  testWidgets(
    'stream loss waits for reconnect, reattaches once, and refresh retries',
    (tester) async {
      gateway.agentSessions = const <AgentSessionView>[opencodeSession];
      await pumpAgent(tester);
      await pumpUntil(tester, () => gateway.attachedAttachmentIds.isNotEmpty);
      await tester.pump(const Duration(milliseconds: 100));
      final firstAttachment = gateway.attachedAttachmentIds.single;
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AgentConsolePage)),
      );
      final connection = container.read(
        hostConnectionProvider.notifier,
      ) as _TestHostConnectionController;

      gateway.completeAgentAttachment(firstAttachment);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.textContaining('等待恢复后重新附着'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey<String>('agent-input-field')),
            )
            .enabled,
        isFalse,
      );
      expect(gateway.attachedAttachmentIds, hasLength(1));

      connection.setPhase(host.id, HostConnectionPhase.connecting);
      await tester.pump();
      connection.setPhase(host.id, HostConnectionPhase.connected);
      await tester.pump();
      await pumpUntil(tester, () => gateway.attachedAttachmentIds.length == 2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(gateway.attachedAttachmentIds, hasLength(2));
      expect(find.textContaining('等待恢复后重新附着'), findsNothing);

      connection.setPhase(host.id, HostConnectionPhase.connected);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(gateway.attachedAttachmentIds, hasLength(2));

      connection.setPhase(host.id, HostConnectionPhase.reconnecting);
      await tester.pump();
      gateway.completeAgentAttachment(gateway.attachedAttachmentIds.last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      gateway.attachError = StateError('attach failed');
      connection.setPhase(host.id, HostConnectionPhase.connected);
      await tester.pump();
      await pumpUntil(
        tester,
        () => find.textContaining('Agent 附着失败').evaluate().isNotEmpty,
      );
      expect(gateway.attachedAttachmentIds, hasLength(2));

      gateway.attachError = null;
      await tester.tap(
        find.byKey(const ValueKey<String>('agent-refresh-sessions')),
      );
      await tester.pump();
      await pumpUntil(tester, () => gateway.attachedAttachmentIds.length == 3);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(gateway.attachedAttachmentIds, hasLength(3));
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey<String>('agent-input-field')),
            )
            .enabled,
        isTrue,
      );
    },
  );

  testWidgets(
    'send failure preserves draft and input typed during send is kept',
    (tester) async {
      gateway.agentSessions = const <AgentSessionView>[opencodeSession];
      await pumpAgent(tester);
      await pumpUntil(tester, () => gateway.attachedAttachmentIds.isNotEmpty);
      await tester.pump(const Duration(milliseconds: 100));
      final attachmentId = gateway.attachedAttachmentIds.single;
      final inputFinder = find.byKey(
        const ValueKey<String>('agent-input-field'),
      );

      final failedGate = Completer<void>();
      gateway.sendGate = failedGate;
      gateway.sendError = StateError('network down');
      await tester.enterText(inputFinder, 'hello');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('agent-send-button')));
      await tester.pump();
      await tester.enterText(inputFinder, 'hello world');
      await tester.pump();
      failedGate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        tester.widget<TextField>(inputFinder).controller!.text,
        'hello world',
      );
      expect(gateway.sentInputs, hasLength(1));
      expect(gateway.sentAttachmentIds.single, attachmentId);

      final successGate = Completer<void>();
      gateway.sendGate = successGate;
      gateway.sendError = null;
      await tester.tap(find.byKey(const ValueKey<String>('agent-send-button')));
      await tester.pump();
      await tester.enterText(inputFinder, 'hello world plus');
      await tester.pump();
      successGate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(tester.widget<TextField>(inputFinder).controller!.text, ' plus');
      expect(gateway.sentInputs, hasLength(2));
      expect(gateway.sentAttachmentIds.last, attachmentId);
    },
  );

  testWidgets(
    'send and approval disable duplicate submits and preserve state on failure',
    (tester) async {
      gateway.agentSessions = const <AgentSessionView>[opencodeSession];
      await pumpAgent(tester);
      await pumpUntil(tester, () => gateway.attachedAttachmentIds.isNotEmpty);
      await tester.pump(const Duration(milliseconds: 100));
      final inputFinder = find.byKey(
        const ValueKey<String>('agent-input-field'),
      );
      final sendFinder = find.byKey(
        const ValueKey<String>('agent-send-button'),
      );

      final gate = Completer<void>();
      gateway.sendGate = gate;
      gateway.sendError = StateError('write failed');
      await tester.enterText(inputFinder, 'first');
      await tester.pump();
      await tester.tap(sendFinder);
      await tester.pump();
      expect(tester.widget<FilledButton>(sendFinder).onPressed, isNull);
      await tester.enterText(inputFinder, 'first edited');
      await tester.pump();
      await tester.tap(sendFinder);
      await tester.pump();
      expect(gateway.sentInputs, hasLength(1));
      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        tester.widget<TextField>(inputFinder).controller!.text,
        'first edited',
      );
      expect(tester.widget<FilledButton>(sendFinder).onPressed, isNotNull);

      gateway.sendGate = null;
      gateway.sendError = null;
      gateway.emitAgentEvent(
        const AgentEventView(
          kind: AgentEventKind.promptDetected,
          promptType: 'confirm',
          summary: 'Allow tool?',
        ),
      );
      await tester.pump();
      final approvalGate = Completer<void>();
      gateway.sendGate = approvalGate;
      gateway.sendError = StateError('approval write failed');
      final approveFinder = find.byKey(
        const ValueKey<String>('agent-approve-button'),
      );
      await tester.tap(approveFinder);
      await tester.pump();
      expect(tester.widget<FilledButton>(approveFinder).onPressed, isNull);
      await tester.tap(approveFinder);
      await tester.pump();
      expect(gateway.sentInputs, hasLength(2));
      approvalGate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        find.byKey(const ValueKey<String>('agent-approval-bar')),
        findsOneWidget,
      );
      expect(find.textContaining('审批发送失败'), findsOneWidget);
      expect(gateway.sentInputs, hasLength(2));

      gateway.sendGate = null;
      gateway.sendError = null;
      await tester.tap(approveFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(gateway.sentInputs, hasLength(3));
      expect(
        find.byKey(const ValueKey<String>('agent-approval-bar')),
        findsNothing,
      );
    },
  );

  testWidgets('stale send ack does not clear the next session draft', (
    tester,
  ) async {
    gateway.agentSessions = const <AgentSessionView>[
      opencodeSession,
      claudeSession,
    ];
    await pumpAgent(tester);
    await pumpUntil(tester, () => gateway.attachedAttachmentIds.isNotEmpty);
    await tester.pump(const Duration(milliseconds: 100));
    final firstAttachment = gateway.attachedAttachmentIds.single;
    final inputFinder = find.byKey(const ValueKey<String>('agent-input-field'));
    final gate = Completer<void>();
    gateway.sendGate = gate;
    await tester.enterText(inputFinder, 'old session draft');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('agent-send-button')));
    await tester.pump();
    expect(gateway.sentInputs, hasLength(1));

    gateway.sendGate = null;
    await tester.tap(find.byKey(const ValueKey<String>('agent-selector')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey<String>('agent-option-claude')));
    await pumpUntil(
      tester,
      () =>
          gateway.attachedAttachmentIds.length == 2 &&
          gateway.attachedAttachmentIds.last != firstAttachment,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(inputFinder, 'new session draft');
    await tester.pump();

    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      tester.widget<TextField>(inputFinder).controller!.text,
      'new session draft',
    );
    expect(gateway.sentInputs, hasLength(1));
  });

  testWidgets('attach failure exposes retry attach shortcut', (tester) async {
    gateway.agentSessions = const <AgentSessionView>[opencodeSession];
    gateway.ensureAgentSessionError = StateError(
      'agent attach timed out after 15s',
    );
    await pumpAgent(tester);
    await pumpUntil(
      tester,
      () => find.textContaining('agent attach timed out').evaluate().isNotEmpty,
    );
    final retryFinder = find.byKey(
      const ValueKey<String>('agent-retry-attach-button'),
    );
    expect(retryFinder, findsOneWidget);

    gateway.ensureAgentSessionError = null;
    await tester.tap(retryFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await pumpUntil(tester, () => gateway.attachedAttachmentIds.isNotEmpty);
    expect(gateway.attachedAttachmentIds, hasLength(1));
    expect(find.textContaining('agent attach timed out'), findsNothing);
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey<String>('agent-input-field')),
          )
          .enabled,
      isTrue,
    );
  });

  testWidgets('conversation refresh failure keeps messages and exposes retry', (
    tester,
  ) async {
    gateway.agentSessions = const <AgentSessionView>[opencodeSession];
    gateway.conversationMessages = const <AgentConversationMessageView>[
      AgentConversationMessageView(
        id: 'keep-1',
        role: 'user',
        text: '保留的对话内容',
        toolCalls: <AgentToolCallView>[],
        timestampMs: 100,
      ),
    ];
    await pumpAgent(tester);
    await pumpUntil(tester, () => find.text('保留的对话内容').evaluate().isNotEmpty);

    gateway.conversationError = StateError('probe parse failed');
    gateway.emitAgentEvent(
      const AgentEventView(
        kind: AgentEventKind.outputSummary,
        summary: 'summary',
        diff: 'diff',
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    expect(find.text('保留的对话内容'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('agent-refresh-error')),
      findsOneWidget,
    );
    expect(find.textContaining('probe parse failed'), findsOneWidget);

    gateway.conversationError = null;
    await tester.tap(find.byKey(const ValueKey<String>('agent-refresh-retry')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byKey(const ValueKey<String>('agent-refresh-error')),
      findsNothing,
    );
  });

  testWidgets('session list refresh failure keeps active session content', (
    tester,
  ) async {
    gateway.agentSessions = const <AgentSessionView>[opencodeSession];
    gateway.conversationMessages = const <AgentConversationMessageView>[
      AgentConversationMessageView(
        id: 'keep-2',
        role: 'assistant',
        text: '已有助手回复',
        toolCalls: <AgentToolCallView>[],
        timestampMs: 100,
      ),
    ];
    await pumpAgent(tester);
    await pumpUntil(tester, () => find.text('已有助手回复').evaluate().isNotEmpty);
    expect(gateway.attachedAttachmentIds, hasLength(1));

    gateway.agentListError = StateError('list probe failed');
    await tester.tap(
      find.byKey(const ValueKey<String>('agent-refresh-sessions')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('已有助手回复'), findsOneWidget);
    expect(find.text('修复登录流程'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('agent-refresh-error')),
      findsOneWidget,
    );
    expect(find.textContaining('list probe failed'), findsOneWidget);
    expect(gateway.attachedAttachmentIds, hasLength(1));
  });

  testWidgets('compact keyboard height keeps approval actionable', (
    tester,
  ) async {
    gateway.agentSessions = const <AgentSessionView>[opencodeSession];
    gateway.conversationMessages = const <AgentConversationMessageView>[
      AgentConversationMessageView(
        id: 'c1',
        role: 'user',
        text: '正文',
        toolCalls: <AgentToolCallView>[],
        timestampMs: 100,
      ),
    ];
    await pumpAgent(tester, size: const Size(800, 300));
    gateway.emitAgentEvent(
      const AgentEventView(
        kind: AgentEventKind.promptDetected,
        promptType: 'yes_no',
        summary: 'Allow this tool to run command? [y/N]',
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>('agent-approval-bar')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('agent-view-segmented')),
      findsNothing,
    );
    final approve = find.byKey(const ValueKey<String>('agent-approve-button'));
    expect(tester.getRect(approve).bottom, lessThanOrEqualTo(300));
    expect(tester.widget<FilledButton>(approve).onPressed, isNotNull);
    await tester.tap(approve);
    await tester.pump();
    expect(gateway.sentInputs.last.data, utf8.encode('y\r'));
  });

  testWidgets('keyboard insets keep the same input dock layout and glass', (
    tester,
  ) async {
    gateway.agentSessions = const <AgentSessionView>[opencodeSession];
    await pumpAgent(tester, size: const Size(430, 700));
    await pumpUntil(tester, () => gateway.attachedAttachmentIds.isNotEmpty);
    await tester.pump(const Duration(milliseconds: 100));

    final bar = find.byKey(const ValueKey<String>('agent-input-bar'));
    final field = find.byKey(const ValueKey<String>('agent-input-field'));
    final send = find.byKey(const ValueKey<String>('agent-send-button'));
    expect(
      find.descendant(of: bar, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );
    final button = tester.widget<FilledButton>(send);
    expect(button.style?.shape?.resolve(<WidgetState>{}), isA<CircleBorder>());

    final barSizeBefore = tester.getSize(bar);
    final fieldSizeBefore = tester.getSize(field);
    final sendSizeBefore = tester.getSize(send);
    expect(barSizeBefore.width, 430 - 32);
    expect(tester.getRect(bar).left, 16);

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.takeException(), isNull);
    expect(tester.getSize(bar), barSizeBefore);
    expect(tester.getSize(field), fieldSizeBefore);
    expect(tester.getSize(send), sendSizeBefore);
    expect(tester.getSize(send), const Size(36, 36));
  });

  testWidgets('renders markdown tables, code blocks, and task lists', (
    tester,
  ) async {
    gateway.agentSessions = const <AgentSessionView>[opencodeSession];
    gateway.conversationMessages = const <AgentConversationMessageView>[
      AgentConversationMessageView(
        id: 'md1',
        role: 'assistant',
        text: '''## 检查结果
| 指标 | 数值 |
| :--- | ---: |
| CPU | 1.3% |
| 内存 | `37.4%` |

```python
print("hello")
```

- [x] 完成构建
- [ ] 待运行测试
~~旧方案~~ **新方案** __强调__
''',
        toolCalls: <AgentToolCallView>[],
        timestampMs: 100,
      ),
    ];
    await pumpAgent(tester);
    await pumpUntil(
      tester,
      () => find
          .byKey(const ValueKey<String>('agent-markdown-md1'))
          .evaluate()
          .isNotEmpty,
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(Table), findsOneWidget);
    expect(find.text('python'), findsOneWidget);
    expect(find.byIcon(Icons.check_box_rounded), findsOneWidget);
    expect(find.byIcon(Icons.check_box_outline_blank_rounded), findsOneWidget);
    final rendered = <String>[
      ...tester
          .widgetList<SelectableText>(find.byType(SelectableText))
          .map((widget) => widget.data ?? widget.textSpan?.toPlainText() ?? ''),
      ...tester
          .widgetList<Text>(find.byType(Text))
          .map((widget) => widget.data ?? widget.textSpan?.toPlainText() ?? ''),
    ].join('\n');
    expect(rendered, contains('指标'));
    expect(rendered, contains('数值'));
    expect(rendered, contains('CPU'));
    expect(rendered, contains('1.3%'));
    expect(rendered, contains('print("hello")'));
    expect(rendered, contains('完成构建'));
    expect(rendered, contains('旧方案'));
    expect(rendered, contains('新方案'));
    expect(rendered, contains('强调'));
  });

  testWidgets(
    'resume reattaches waiting session when background keep alive is on',
    (tester) async {
      gateway.agentSessions = const <AgentSessionView>[opencodeSession];
      final sessionGateway = FakeHostSessionGateway();
      await pumpAgent(
        tester,
        storedValues: <String, String>{
          'latch.settings.v1': jsonEncode(<String, Object>{
            'backgroundKeepAlive': true,
          }),
        },
        sessionGateway: sessionGateway,
      );
      await pumpUntil(tester, () => gateway.attachedAttachmentIds.isNotEmpty);
      await tester.pump(const Duration(milliseconds: 100));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AgentConsolePage)),
      );
      final connection = container.read(
        hostConnectionProvider.notifier,
      ) as _TestHostConnectionController;
      connection.setPhase(host.id, HostConnectionPhase.connected);
      await tester.pump();

      gateway.attachError = StateError('host is not connected');
      gateway.completeAgentAttachment(gateway.attachedAttachmentIds.single);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await pumpUntil(
        tester,
        () => find.textContaining('Agent 附着失败').evaluate().isNotEmpty,
      );
      expect(gateway.attachedAttachmentIds, hasLength(1));

      gateway.attachError = null;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await pumpUntil(tester, () => gateway.attachedAttachmentIds.length == 2);
      await tester.pump(const Duration(milliseconds: 100));
      expect(gateway.attachedAttachmentIds, hasLength(2));
      expect(sessionGateway.reconnectCalls, contains('h1'));
      expect(find.textContaining('Agent 附着失败'), findsNothing);
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey<String>('agent-input-field')),
            )
            .enabled,
        isTrue,
      );
    },
  );

  testWidgets('resume does not reattach when background keep alive is off', (
    tester,
  ) async {
    gateway.agentSessions = const <AgentSessionView>[opencodeSession];
    final sessionGateway = FakeHostSessionGateway();
    await pumpAgent(
      tester,
      storedValues: <String, String>{
        'latch.settings.v1': jsonEncode(<String, Object>{
          'backgroundKeepAlive': false,
        }),
      },
      sessionGateway: sessionGateway,
    );
    await pumpUntil(tester, () => gateway.attachedAttachmentIds.isNotEmpty);
    await tester.pump(const Duration(milliseconds: 100));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AgentConsolePage)),
    );
    final connection = container.read(
      hostConnectionProvider.notifier,
    ) as _TestHostConnectionController;
    connection.setPhase(host.id, HostConnectionPhase.connected);
    await tester.pump();

    gateway.attachError = StateError('host is not connected');
    gateway.completeAgentAttachment(gateway.attachedAttachmentIds.single);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await pumpUntil(
      tester,
      () => find.textContaining('Agent 附着失败').evaluate().isNotEmpty,
    );
    expect(gateway.attachedAttachmentIds, hasLength(1));

    gateway.attachError = null;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(gateway.attachedAttachmentIds, hasLength(1));
    expect(sessionGateway.reconnectCalls, isEmpty);
  });

  testWidgets('work process preserves chronological thought and tool order', (
    tester,
  ) async {
    gateway.agentSessions = const <AgentSessionView>[opencodeSession];
    gateway.conversationMessages = const <AgentConversationMessageView>[
      AgentConversationMessageView(
        id: 'm-order',
        role: 'assistant',
        text: '完成',
        workItems: <AgentWorkItemView>[
          AgentWorkItemView.thought(text: '先思考第一步'),
          AgentWorkItemView.tool(
            toolCall: AgentToolCallView(
              name: 'shell',
              status: 'completed',
              detail: 'ls',
            ),
          ),
          AgentWorkItemView.thought(text: '再思考第二步'),
          AgentWorkItemView.tool(
            toolCall: AgentToolCallView(
              name: 'read',
              status: 'completed',
              detail: 'cat',
            ),
          ),
        ],
        toolCalls: <AgentToolCallView>[
          AgentToolCallView(name: 'shell', status: 'completed', detail: 'ls'),
          AgentToolCallView(name: 'read', status: 'completed', detail: 'cat'),
        ],
        timestampMs: 100,
      ),
    ];
    await pumpAgent(
      tester,
      storedValues: <String, String>{
        'latch.settings.v1': jsonEncode(<String, Object>{
          'showAgentWorkProcess': true,
          'collapseAgentWorkProcess': false,
        }),
      },
    );
    await pumpUntil(
      tester,
      () => find
          .byKey(const ValueKey<String>('agent-work-list-m-order'))
          .evaluate()
          .isNotEmpty,
    );

    final thought0 = tester.getTopLeft(
      find.byKey(const ValueKey<String>('agent-work-thought-m-order-0')),
    );
    final tool0 = tester.getTopLeft(
      find.byKey(const ValueKey<String>('agent-work-tool-m-order-0')),
    );
    final thought1 = tester.getTopLeft(
      find.byKey(const ValueKey<String>('agent-work-thought-m-order-1')),
    );
    final tool1 = tester.getTopLeft(
      find.byKey(const ValueKey<String>('agent-work-tool-m-order-1')),
    );
    expect(thought0.dy, lessThan(tool0.dy));
    expect(tool0.dy, lessThan(thought1.dy));
    expect(thought1.dy, lessThan(tool1.dy));
  });
  testWidgets('agent content has a blurred top edge transition', (
    tester,
  ) async {
    await pumpAgent(tester);
    expect(find.byType(BlurredEdgeFade), findsOneWidget);
  });

}
