import 'dart:async';

import 'package:latch/core/gateway/host_console_gateway.dart';

class FakeHostConsoleGateway implements HostConsoleGateway {
  final StreamController<SystemMetricsView> metricsController =
      StreamController<SystemMetricsView>.broadcast();
  final StreamController<AgentEventView> agentController =
      StreamController<AgentEventView>.broadcast();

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
  final List<({String hostId, int cols, int rows})> resizes =
      <({String hostId, int cols, int rows})>[];
  List<TmuxSessionView> sessions = const <TmuxSessionView>[
    TmuxSessionView(name: 'agent-main', attached: true, windows: 1),
  ];
  final List<String> ensuredSessions = <String>[];
  List<AgentSessionView> agentSessions = const <AgentSessionView>[];
  final List<String> ensuredOpencodeSessions = <String>[];
  final List<String> ensuredOpencodeDirectories = <String>[];
  List<AgentConversationMessageView> conversationMessages =
      const <AgentConversationMessageView>[];
  final List<({String hostId, String sessionId})> conversationRequests =
      <({String hostId, String sessionId})>[];
  CommandRiskView Function(String command)? riskEvaluator;

  void emitMetrics(SystemMetricsView metrics) {
    metricsController.add(metrics);
  }

  void emitAgentEvent(AgentEventView event) {
    agentController.add(event);
  }

  void dispose() {
    metricsController.close();
    agentController.close();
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
    int limit = 200,
  }) async {
    return agentSessions;
  }

  @override
  Future<List<AgentConversationMessageView>> loadAgentConversation(
    String hostId,
    String sessionId, {
    int limit = 60,
  }) async {
    conversationRequests.add((hostId: hostId, sessionId: sessionId));
    return conversationMessages;
  }

  @override
  Future<TmuxSessionView> ensureOpencodeTmuxSession(
    String hostId,
    String sessionId, {
    String directory = '',
  }) async {
    ensuredOpencodeSessions.add(sessionId);
    ensuredOpencodeDirectories.add(directory);
    final suffix = sessionId.length > 12
        ? sessionId.substring(sessionId.length - 12)
        : sessionId;
    return TmuxSessionView(
      name: 'latch-oc-$suffix',
      attached: true,
      windows: 1,
    );
  }

  @override
  Stream<AgentEventView> attachAgentTmux(
    String hostId,
    String sessionName, {
    int cols = 90,
    int rows = 24,
  }) {
    attachedSessions.add(sessionName);
    return agentController.stream;
  }

  @override
  Future<void> sendAgentInput(
    String hostId,
    List<int> data, {
    required bool useBracketedPaste,
  }) async {
    sentInputs.add((
      hostId: hostId,
      data: List<int>.unmodifiable(data),
      bracketed: useBracketedPaste,
    ));
  }

  @override
  Future<void> resizeAgentPty(String hostId, int cols, int rows) async {
    resizes.add((hostId: hostId, cols: cols, rows: rows));
  }
}
