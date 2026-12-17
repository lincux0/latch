import 'dart:async';

import 'package:latch/core/gateway/host_console_gateway.dart';

class FakeHostConsoleGateway implements HostConsoleGateway {
  final StreamController<SystemMetricsView> metricsController =
      StreamController<SystemMetricsView>.broadcast();
  final Map<String, StreamController<AgentEventView>> _agentControllers =
      <String, StreamController<AgentEventView>>{};
  StreamController<AgentEventView>? _latestAgentController;
  bool autoEmitAttached = true;
  Object? attachError;
  Object? ensureAgentSessionError;
  Object? agentListError;
  Object? conversationError;
  Object? sendError;
  Completer<void>? sendGate;
  Completer<void>? agentListGate;
  Completer<void>? executeGate;
  Object? executeError;
  Stream<CommandStreamEventView> Function(
    String hostId,
    String command,
    bool confirmed,
  )?
  executeStreamHandler;

  bool get metricsHasListener => metricsController.hasListener;
  int? lastMetricsIntervalMs;

  int? uptimeSecondsValue = 90061;
  List<ServiceStatusView> services = const <ServiceStatusView>[
    ServiceStatusView(
      name: 'systemd',
      health: ServiceHealth.healthy,
      detail: 'running',
    ),
    ServiceStatusView(
      name: 'xray',
      health: ServiceHealth.healthy,
      detail: 'active',
    ),
  ];
  MonitorDetailsView details = const MonitorDetailsView(
    processes: <ProcessInfoView>[
      ProcessInfoView(
        pid: '123',
        command: 'nginx',
        cpuPercent: 12.5,
        memPercent: 3.2,
      ),
      ProcessInfoView(
        pid: '456',
        command: 'sshd',
        cpuPercent: 0.4,
        memPercent: 0.6,
      ),
    ],
    ports: <PortInfoView>[
      PortInfoView(label: 'tcp LISTEN 0.0.0.0:22 sshd'),
      PortInfoView(label: 'tcp LISTEN 0.0.0.0:443 nginx'),
    ],
  );

  final Map<String, CommandBlockView> commandResults =
      <String, CommandBlockView>{};
  final List<({String command, bool confirmed})> executed =
      <({String command, bool confirmed})>[];
  final List<({String hostId, List<int> data, bool bracketed})> sentInputs =
      <({String hostId, List<int> data, bool bracketed})>[];
  final List<String> attachedSessions = <String>[];
  final List<String> attachedAttachmentIds = <String>[];
  final List<String> detachedAttachments = <String>[];
  final List<String> sentAttachmentIds = <String>[];
  final List<({String hostId, int cols, int rows})> resizes =
      <({String hostId, int cols, int rows})>[];
  List<TmuxSessionView> sessions = const <TmuxSessionView>[
    TmuxSessionView(name: 'agent-main', attached: true, windows: 1),
  ];
  final List<String> ensuredSessions = <String>[];
  List<AgentSessionView> agentSessions = const <AgentSessionView>[];
  final List<String> ensuredAgentSessions = <String>[];
  final List<String> ensuredAgentDirectories = <String>[];
  final List<String> ensuredAgentSources = <String>[];
  final List<({String hostId, String source})> agentSessionRequests =
      <({String hostId, String source})>[];
  List<AgentConversationMessageView> conversationMessages =
      const <AgentConversationMessageView>[];
  final List<({String hostId, String source, String sessionId})>
  conversationRequests = <({String hostId, String source, String sessionId})>[];
  CommandRiskView Function(String command)? riskEvaluator;

  void emitMetrics(SystemMetricsView metrics) {
    metricsController.add(metrics);
  }

  void emitMetricsError(Object error) {
    metricsController.addError(error);
  }

  void emitAgentEvent(AgentEventView event) {
    final controller = _latestAgentController;
    if (controller != null && !controller.isClosed) {
      controller.add(event);
    }
  }

  void emitAgentEventFor(String attachmentId, AgentEventView event) {
    final controller = _agentControllers[attachmentId];
    if (controller != null && !controller.isClosed) {
      controller.add(event);
    }
  }

  void emitAgentAttached(String attachmentId) {
    emitAgentEventFor(
      attachmentId,
      const AgentEventView(kind: AgentEventKind.attached),
    );
  }

  void completeAgentAttachment(String attachmentId) {
    final controller = _agentControllers[attachmentId];
    if (controller != null && !controller.isClosed) {
      unawaited(controller.close());
    }
  }

  void dispose() {
    metricsController.close();
    for (final controller in _agentControllers.values) {
      if (!controller.isClosed) {
        unawaited(controller.close());
      }
    }
    _agentControllers.clear();
    _latestAgentController = null;
  }

  @override
  Stream<SystemMetricsView> watchMetrics(
    String hostId, {
    int intervalMs = 3000,
  }) {
    lastMetricsIntervalMs = intervalMs;
    return metricsController.stream;
  }

  @override
  Future<int?> uptimeSeconds(String hostId) async => uptimeSecondsValue;

  @override
  Future<List<ServiceStatusView>> loadServices(String hostId) async => services;

  @override
  Future<MonitorDetailsView> loadMonitorDetails(String hostId) async => details;

  @override
  CommandRiskView evaluateCommandRisk(String command) {
    final custom = riskEvaluator;
    if (custom != null) {
      return custom(command);
    }
    if (command.contains('rm -rf')) {
      return const CommandRiskView(
        level: CommandRiskLevel.highRisk,
        reason: 'rm 同时使用递归与强制参数',
        matchedRule: 'high.rm_recursive_force',
      );
    }
    if (command.startsWith('systemctl restart')) {
      return const CommandRiskView(
        level: CommandRiskLevel.mutating,
        reason: '变更系统服务状态',
        matchedRule: 'mutating.systemctl',
      );
    }
    return const CommandRiskView(
      level: CommandRiskLevel.safe,
      reason: '只读命令',
      matchedRule: 'safe.readonly',
    );
  }

  @override
  Future<CommandBlockView> executeCommand(
    String hostId,
    String command, {
    int timeoutSecs = 30,
    bool confirmed = false,
  }) async {
    executed.add((command: command, confirmed: confirmed));
    final gate = executeGate;
    if (gate != null) {
      await gate.future;
    }
    final error = executeError;
    if (error != null) {
      throw error;
    }
    return commandResults[command] ??
        CommandBlockView(
          command: command,
          exitCode: 0,
          stdout: 'ok: $command',
          stderr: '',
          durationMs: 42,
          truncated: false,
        );
  }

  @override
  Stream<CommandStreamEventView> executeCommandStream(
    String hostId,
    String command, {
    int timeoutSecs = 30,
    bool confirmed = false,
  }) async* {
    executed.add((command: command, confirmed: confirmed));
    final gate = executeGate;
    if (gate != null) {
      await gate.future;
    }
    final error = executeError;
    if (error != null) {
      throw error;
    }
    final handler = executeStreamHandler;
    if (handler != null) {
      yield* handler(hostId, command, confirmed);
      return;
    }
    final block =
        commandResults[command] ??
        CommandBlockView(
          command: command,
          exitCode: 0,
          stdout: 'ok: $command',
          stderr: '',
          durationMs: 42,
          truncated: false,
        );
    yield CommandStreamEventView(
      kind: CommandStreamEventKind.finished,
      block: block,
    );
  }

  @override
  Future<List<TmuxSessionView>> listTmuxSessions(String hostId) async =>
      sessions;

  @override
  Future<TmuxSessionView> ensureTmuxSession(
    String hostId,
    String sessionName,
    String workdir,
  ) async {
    ensuredSessions.add(sessionName);
    return TmuxSessionView(name: sessionName, attached: true, windows: 1);
  }

  @override
  Future<AgentEnvironmentView> probeAgentEnvironment(String hostId) async {
    return const AgentEnvironmentView(
      tmuxPath: '/usr/bin/tmux',
      shell: '/bin/bash',
      path: '/usr/bin',
    );
  }

  @override
  Future<List<AgentSessionView>> listAgentSessions(
    String hostId, {
    String source = 'opencode',
    int limit = 200,
  }) async {
    agentSessionRequests.add((hostId: hostId, source: source));
    final gate = agentListGate;
    if (gate != null) {
      await gate.future;
    }
    final error = agentListError;
    if (error != null) {
      throw error;
    }
    return agentSessions
        .where((session) => session.source == source)
        .toList(growable: false);
  }

  @override
  Future<List<AgentConversationMessageView>> loadAgentConversation(
    String hostId,
    String sessionId, {
    String source = 'opencode',
    int limit = 60,
  }) async {
    conversationRequests.add((
      hostId: hostId,
      source: source,
      sessionId: sessionId,
    ));
    final error = conversationError;
    if (error != null) {
      throw error;
    }
    return conversationMessages;
  }

  @override
  Future<TmuxSessionView> ensureAgentTmuxSession(
    String hostId,
    String source,
    String sessionId, {
    String directory = '',
  }) async {
    final error = ensureAgentSessionError;
    if (error != null) {
      throw error;
    }
    ensuredAgentSessions.add(sessionId);
    ensuredAgentDirectories.add(directory);
    ensuredAgentSources.add(source);
    final prefix = switch (source) {
      'claude' => 'latch-cc-',
      'codex' => 'latch-cx-',
      'antigravity' => 'latch-ag-',
      _ => 'latch-oc-',
    };
    final suffix = sessionId.length > 12
        ? sessionId.substring(sessionId.length - 12)
        : sessionId;
    return TmuxSessionView(name: '$prefix$suffix', attached: true, windows: 1);
  }

  @override
  Stream<AgentEventView> attachAgentTmux(
    String hostId,
    String attachmentId,
    String sessionName, {
    int cols = 90,
    int rows = 24,
  }) {
    final error = attachError;
    if (error != null) {
      return Stream<AgentEventView>.error(error);
    }
    attachedSessions.add(sessionName);
    attachedAttachmentIds.add(attachmentId);
    final controller = StreamController<AgentEventView>.broadcast();
    _agentControllers[attachmentId] = controller;
    _latestAgentController = controller;
    if (autoEmitAttached) {
      scheduleMicrotask(() {
        if (!controller.isClosed) {
          controller.add(const AgentEventView(kind: AgentEventKind.attached));
        }
      });
    }
    return controller.stream;
  }

  @override
  Future<void> detachAgentTmux(String hostId, String attachmentId) async {
    detachedAttachments.add(attachmentId);
  }

  @override
  Future<void> sendAgentInput(
    String hostId,
    String attachmentId,
    List<int> data, {
    required bool useBracketedPaste,
  }) async {
    sentAttachmentIds.add(attachmentId);
    sentInputs.add((
      hostId: hostId,
      data: List<int>.unmodifiable(data),
      bracketed: useBracketedPaste,
    ));
    final gate = sendGate;
    if (gate != null) {
      await gate.future;
    }
    final error = sendError;
    if (error != null) {
      throw error;
    }
  }

  @override
  Future<void> resizeAgentPty(
    String hostId,
    String attachmentId,
    int cols,
    int rows,
  ) async {
    resizes.add((hostId: hostId, cols: cols, rows: rows));
  }
}
