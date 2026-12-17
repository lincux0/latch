import 'dart:async';

import '../../../bridge/api/session.dart' as frb_session;
import '../../../bridge/api/types.dart' as frb_types;

class SystemMetricsView {
  const SystemMetricsView({
    required this.timestamp,
    required this.cpuUsagePercent,
    required this.loadAvg1m,
    required this.memUsedMb,
    required this.memTotalMb,
    required this.swapUsedMb,
    required this.diskRootPercent,
    required this.netRxKbps,
    required this.netTxKbps,
  });

  factory SystemMetricsView.fromBridge(frb_types.SystemMetrics metrics) {
    return SystemMetricsView(
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        metrics.timestampMs.toInt(),
      ),
      cpuUsagePercent: metrics.cpuUsagePercent,
      loadAvg1m: metrics.loadAvg1M,
      memUsedMb: metrics.memUsedMb.toInt(),
      memTotalMb: metrics.memTotalMb.toInt(),
      swapUsedMb: metrics.swapUsedMb.toInt(),
      diskRootPercent: metrics.diskRootPercent,
      netRxKbps: metrics.netRxKbps,
      netTxKbps: metrics.netTxKbps,
    );
  }

  final DateTime timestamp;
  final double cpuUsagePercent;
  final double loadAvg1m;
  final int memUsedMb;
  final int memTotalMb;
  final int swapUsedMb;
  final double diskRootPercent;
  final double netRxKbps;
  final double netTxKbps;

  double get memoryPercent {
    if (memTotalMb <= 0) {
      return 0;
    }
    return (memUsedMb / memTotalMb * 100).clamp(0, 100).toDouble();
  }

  double get networkKbps => netRxKbps + netTxKbps;
}

enum ServiceHealth { healthy, warning, critical, unknown }

class ServiceStatusView {
  const ServiceStatusView({
    required this.name,
    required this.health,
    required this.detail,
  });

  final String name;
  final ServiceHealth health;
  final String detail;
}

class ProcessInfoView {
  const ProcessInfoView({
    required this.pid,
    required this.command,
    required this.cpuPercent,
    required this.memPercent,
  });

  final String pid;
  final String command;
  final double cpuPercent;
  final double memPercent;
}

class PortInfoView {
  const PortInfoView({required this.label});

  final String label;
}

class MonitorDetailsView {
  const MonitorDetailsView({required this.processes, required this.ports});

  final List<ProcessInfoView> processes;
  final List<PortInfoView> ports;
}

enum CommandRiskLevel { safe, mutating, highRisk }

class CommandRiskView {
  const CommandRiskView({
    required this.level,
    required this.reason,
    this.matchedRule,
  });

  factory CommandRiskView.fromBridge(frb_types.RiskCheckResult result) {
    final level = switch (result.level) {
      frb_types.RiskLevel.safeReadOnly => CommandRiskLevel.safe,
      frb_types.RiskLevel.stateMutating => CommandRiskLevel.mutating,
      frb_types.RiskLevel.highDanger => CommandRiskLevel.highRisk,
    };
    return CommandRiskView(
      level: level,
      reason: result.reason,
      matchedRule: result.matchedRule,
    );
  }

  final CommandRiskLevel level;
  final String reason;
  final String? matchedRule;
}

class CommandBlockView {
  const CommandBlockView({
    required this.command,
    required this.exitCode,
    required this.stdout,
    required this.stderr,
    required this.durationMs,
    required this.truncated,
  });

  factory CommandBlockView.fromBridge(frb_types.CommandBlockResult result) {
    return CommandBlockView(
      command: result.command,
      exitCode: result.exitCode,
      stdout: result.stdout,
      stderr: result.stderr,
      durationMs: result.durationMs.toInt(),
      truncated: result.truncated,
    );
  }

  final String command;
  final int exitCode;
  final String stdout;
  final String stderr;
  final int durationMs;
  final bool truncated;

  bool get failed => exitCode != 0;

  String get combinedOutput {
    if (stdout.isEmpty) {
      return stderr;
    }
    if (stderr.isEmpty) {
      return stdout;
    }
    return '$stdout\n$stderr';
  }
}

enum CommandStreamEventKind { stdout, stderr, finished, failed }

class CommandStreamEventView {
  const CommandStreamEventView({
    required this.kind,
    this.bytes = const <int>[],
    this.block,
    this.error,
  });

  factory CommandStreamEventView.fromBridge(
    frb_types.CommandStreamEvent event,
  ) {
    return switch (event) {
      frb_types.CommandStreamEvent_Stdout(:final field0) =>
        CommandStreamEventView(
          kind: CommandStreamEventKind.stdout,
          bytes: field0,
        ),
      frb_types.CommandStreamEvent_Stderr(:final field0) =>
        CommandStreamEventView(
          kind: CommandStreamEventKind.stderr,
          bytes: field0,
        ),
      frb_types.CommandStreamEvent_Finished(:final field0) =>
        CommandStreamEventView(
          kind: CommandStreamEventKind.finished,
          block: CommandBlockView.fromBridge(field0),
        ),
      frb_types.CommandStreamEvent_Failed(:final field0) =>
        CommandStreamEventView(
          kind: CommandStreamEventKind.failed,
          error: field0,
        ),
    };
  }

  final CommandStreamEventKind kind;
  final List<int> bytes;
  final CommandBlockView? block;
  final String? error;
}

class TmuxSessionView {
  const TmuxSessionView({
    required this.name,
    required this.attached,
    required this.windows,
  });

  factory TmuxSessionView.fromBridge(frb_types.TmuxSessionInfo info) {
    return TmuxSessionView(
      name: info.name,
      attached: info.attached,
      windows: info.windows,
    );
  }

  final String name;
  final bool attached;
  final int windows;
}

class AgentToolCallView {
  const AgentToolCallView({
    required this.name,
    required this.status,
    this.detail = '',
  });

  factory AgentToolCallView.fromBridge(frb_types.AgentToolCall call) {
    return AgentToolCallView(
      name: call.name,
      status: call.status,
      detail: call.detail,
    );
  }

  final String name;
  final String status;
  final String detail;
}

enum AgentWorkItemKind { thought, tool }

class AgentWorkItemView {
  const AgentWorkItemView.thought({required this.text})
    : kind = AgentWorkItemKind.thought,
      toolCall = null;

  const AgentWorkItemView.tool({required this.toolCall})
    : kind = AgentWorkItemKind.tool,
      text = '';

  factory AgentWorkItemView.fromBridge(frb_types.AgentWorkItem item) {
    final kind = item.kind.trim().toLowerCase();
    if (kind == 'tool') {
      return AgentWorkItemView.tool(
        toolCall: AgentToolCallView(
          name: item.toolName,
          status: item.toolStatus,
          detail: item.toolDetail,
        ),
      );
    }
    return AgentWorkItemView.thought(text: item.text);
  }

  final AgentWorkItemKind kind;
  final String text;
  final AgentToolCallView? toolCall;
}

List<String> _splitReasoningThoughts(String reasoning) {
  return reasoning
      .split(RegExp(r'\n\s*\n'))
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList(growable: false);
}

class AgentConversationMessageView {
  const AgentConversationMessageView({
    required this.id,
    required this.role,
    required this.text,
    this.reasoning = '',
    required this.toolCalls,
    this.workItems = const <AgentWorkItemView>[],
    required this.timestampMs,
  });

  factory AgentConversationMessageView.fromBridge(
    frb_types.AgentConversationMessage message,
  ) {
    return AgentConversationMessageView(
      id: message.id,
      role: message.role,
      text: message.text,
      reasoning: message.reasoning,
      toolCalls: message.toolCalls
          .map(AgentToolCallView.fromBridge)
          .toList(growable: false),
      workItems: message.workItems
          .map(AgentWorkItemView.fromBridge)
          .toList(growable: false),
      timestampMs: message.timestampMs.toInt(),
    );
  }

  final String id;
  final String role;
  final String text;
  final String reasoning;
  final List<AgentToolCallView> toolCalls;
  final List<AgentWorkItemView> workItems;
  final int timestampMs;

  bool get isUser => role == 'user';

  List<AgentWorkItemView> get orderedWorkItems {
    if (workItems.isNotEmpty) {
      return workItems;
    }
    return <AgentWorkItemView>[
      for (final thought in _splitReasoningThoughts(reasoning))
        AgentWorkItemView.thought(text: thought),
      for (final tool in toolCalls) AgentWorkItemView.tool(toolCall: tool),
    ];
  }
}

class AgentEnvironmentView {
  const AgentEnvironmentView({
    required this.tmuxPath,
    required this.shell,
    required this.path,
  });

  final String? tmuxPath;
  final String shell;
  final String path;
}

class AgentSessionView {
  const AgentSessionView({
    required this.id,
    required this.title,
    required this.directory,
    required this.updatedAtMs,
    required this.source,
  });

  factory AgentSessionView.fromBridge(frb_types.AgentSessionInfo info) {
    return AgentSessionView(
      id: info.id,
      title: info.title,
      directory: info.directory,
      updatedAtMs: info.updatedAtMs.toInt(),
      source: info.source,
    );
  }

  final String id;
  final String title;
  final String directory;
  final int updatedAtMs;
  final String source;
}

enum AgentEventKind {
  attached,
  rawPtyChunk,
  promptDetected,
  promptCleared,
  outputSummary,
}

class AgentEventView {
  const AgentEventView({
    required this.kind,
    this.rawBytes = const <int>[],
    this.promptType,
    this.summary,
    this.diff,
  });

  factory AgentEventView.fromBridge(frb_types.AgentUiEvent event) {
    return switch (event) {
      frb_types.AgentUiEvent_Attached() => const AgentEventView(
        kind: AgentEventKind.attached,
      ),
      frb_types.AgentUiEvent_RawPtyChunk(:final field0) => AgentEventView(
        kind: AgentEventKind.rawPtyChunk,
        rawBytes: field0,
      ),
      frb_types.AgentUiEvent_PromptDetected(
        :final promptType,
        :final summary,
      ) =>
        AgentEventView(
          kind: AgentEventKind.promptDetected,
          promptType: promptType,
          summary: summary,
        ),
      frb_types.AgentUiEvent_PromptCleared() => const AgentEventView(
        kind: AgentEventKind.promptCleared,
      ),
      frb_types.AgentUiEvent_OutputSummary(:final summary, :final diff) =>
        AgentEventView(
          kind: AgentEventKind.outputSummary,
          summary: summary,
          diff: diff,
        ),
    };
  }

  final AgentEventKind kind;
  final List<int> rawBytes;
  final String? promptType;
  final String? summary;
  final String? diff;
}

class AgentPromptView {
  const AgentPromptView({required this.promptType, required this.summary});

  final String promptType;
  final String summary;
}

abstract interface class HostConsoleGateway {
  Stream<SystemMetricsView> watchMetrics(
    String hostId, {
    int intervalMs = 3000,
  });

  Future<int?> uptimeSeconds(String hostId);

  Future<List<ServiceStatusView>> loadServices(String hostId);

  Future<MonitorDetailsView> loadMonitorDetails(String hostId);

  CommandRiskView evaluateCommandRisk(String command);

  Future<CommandBlockView> executeCommand(
    String hostId,
    String command, {
    int timeoutSecs = 30,
    bool confirmed = false,
  });

  Stream<CommandStreamEventView> executeCommandStream(
    String hostId,
    String command, {
    int timeoutSecs = 30,
    bool confirmed = false,
  });

  Future<List<TmuxSessionView>> listTmuxSessions(String hostId);

  Future<TmuxSessionView> ensureTmuxSession(
    String hostId,
    String sessionName,
    String workdir,
  );

  Future<AgentEnvironmentView> probeAgentEnvironment(String hostId);

  Future<List<AgentSessionView>> listAgentSessions(
    String hostId, {
    String source = 'opencode',
    int limit = 200,
  });

  Future<List<AgentConversationMessageView>> loadAgentConversation(
    String hostId,
    String sessionId, {
    String source = 'opencode',
    int limit = 60,
  });

  Future<TmuxSessionView> ensureAgentTmuxSession(
    String hostId,
    String source,
    String sessionId, {
    String directory = '',
  });

  Stream<AgentEventView> attachAgentTmux(
    String hostId,
    String attachmentId,
    String sessionName, {
    int cols = 90,
    int rows = 24,
  });

  Future<void> detachAgentTmux(String hostId, String attachmentId);

  Future<void> sendAgentInput(
    String hostId,
    String attachmentId,
    List<int> data, {
    required bool useBracketedPaste,
  });

  Future<void> resizeAgentPty(
    String hostId,
    String attachmentId,
    int cols,
    int rows,
  );
}

const String serviceProbeCommand = r'''
printf 'systemd\t'; systemctl is-system-running 2>/dev/null || true
printf 'docker\t'; if command -v docker >/dev/null 2>&1; then if docker info >/dev/null 2>&1; then echo running; else state=$(systemctl is-active docker 2>/dev/null || true); if [ -n "$state" ] && [ "$state" != "inactive" ] && [ "$state" != "unknown" ]; then echo "$state"; else echo stopped; fi; fi; else echo absent; fi
probe_unit() {
  for name in $1; do
    load=$(systemctl show -p LoadState --value "$name" 2>/dev/null || true)
    if [ -n "$load" ] && [ "$load" != "not-found" ]; then
      state=$(systemctl is-active "$name" 2>/dev/null || true)
      [ -z "$state" ] && state="$load"
      printf '%s\t%s\n' "$name" "$state"
      return
    fi
  done
}
probe_singbox() {
  for name in sing-box singbox sing-box-server singbox-server; do
    load=$(systemctl show -p LoadState --value "$name" 2>/dev/null || true)
    if [ -n "$load" ] && [ "$load" != "not-found" ]; then
      state=$(systemctl is-active "$name" 2>/dev/null || true)
      [ -z "$state" ] && state="$load"
      printf '%s\t%s\n' "$name" "$state"
      return
    fi
  done
  if ps -eo comm= 2>/dev/null | grep -Eq '^sing-?box'; then
    printf 'sing-box\tactive\n'
    return
  fi
  for bin in sing-box singbox /usr/local/bin/sing-box /usr/bin/sing-box /usr/local/sbin/sing-box /opt/sing-box/sing-box "$HOME/.local/bin/sing-box"; do
    if command -v "$bin" >/dev/null 2>&1 || [ -x "$bin" ]; then
      printf 'sing-box\tinstalled\n'
      return
    fi
  done
}
if command -v systemctl >/dev/null 2>&1; then
  probe_unit "xray"
  probe_unit "nginx"
  probe_unit "caddy"
  probe_unit "sshd ssh"
  probe_unit "fail2ban"
  probe_unit "mariadb mysql"
  probe_unit "redis-server redis"
  probe_unit "hysteria-server hysteria"
  probe_unit "mihomo clash"
fi
probe_singbox
''';

class RustHostConsoleGateway implements HostConsoleGateway {
  int _monitorSequence = 0;

  @override
  Stream<SystemMetricsView> watchMetrics(
    String hostId, {
    int intervalMs = 3000,
  }) {
    final subscriptionId =
        'monitor-${++_monitorSequence}-${DateTime.now().microsecondsSinceEpoch}';
    late final StreamController<SystemMetricsView> controller;
    StreamSubscription<frb_types.SystemMetrics>? upstream;
    controller = StreamController<SystemMetricsView>(
      onListen: () {
        upstream = frb_session
            .startMonitorStreamMs(
              hostId: hostId,
              subscriptionId: subscriptionId,
              intervalMs: BigInt.from(intervalMs),
            )
            .listen(
              (metrics) {
                if (!controller.isClosed) {
                  controller.add(SystemMetricsView.fromBridge(metrics));
                }
              },
              onError: (Object error, StackTrace stackTrace) {
                if (!controller.isClosed) {
                  controller.addError(error, stackTrace);
                }
              },
              onDone: () {
                if (!controller.isClosed) {
                  unawaited(controller.close());
                }
              },
            );
      },
      onCancel: () async {
        final current = upstream;
        upstream = null;
        await current?.cancel();
        try {
          await frb_session.stopMonitorStream(
            hostId: hostId,
            subscriptionId: subscriptionId,
          );
        } catch (_) {}
      },
    );
    return controller.stream;
  }

  @override
  Future<int?> uptimeSeconds(String hostId) async {
    final result = await executeCommand(
      hostId,
      "cut -d' ' -f1 /proc/uptime",
      timeoutSecs: 10,
      confirmed: true,
    );
    final seconds = double.tryParse(result.stdout.trim());
    return seconds?.round();
  }

  @override
  Future<List<ServiceStatusView>> loadServices(String hostId) async {
    final result = await executeCommand(
      hostId,
      serviceProbeCommand,
      timeoutSecs: 10,
      confirmed: true,
    );
    return parseServiceStatuses(result.stdout);
  }

  @override
  Future<MonitorDetailsView> loadMonitorDetails(String hostId) async {
    final processes = await executeCommand(
      hostId,
      monitorProcessProbeCommand,
      timeoutSecs: 10,
      confirmed: true,
    );
    final ports = await executeCommand(
      hostId,
      '(ss -ltnp 2>/dev/null || netstat -ltn 2>/dev/null) | head -n 8',
      timeoutSecs: 10,
      confirmed: true,
    );
    return MonitorDetailsView(
      processes: parseProcesses(processes.stdout),
      ports: parsePorts(ports.stdout),
    );
  }

  @override
  CommandRiskView evaluateCommandRisk(String command) {
    return CommandRiskView.fromBridge(
      frb_session.evaluateCommandRisk(command: command),
    );
  }

  @override
  Future<CommandBlockView> executeCommand(
    String hostId,
    String command, {
    int timeoutSecs = 30,
    bool confirmed = false,
  }) async {
    final result = await frb_session.executeCommandBlock(
      hostId: hostId,
      command: command,
      timeoutSecs: BigInt.from(timeoutSecs),
      confirmed: confirmed,
    );
    return CommandBlockView.fromBridge(result);
  }

  @override
  Stream<CommandStreamEventView> executeCommandStream(
    String hostId,
    String command, {
    int timeoutSecs = 30,
    bool confirmed = false,
  }) {
    return frb_session
        .executeCommandStream(
          hostId: hostId,
          command: command,
          timeoutSecs: BigInt.from(timeoutSecs),
          confirmed: confirmed,
        )
        .map(CommandStreamEventView.fromBridge);
  }

  @override
  Future<List<TmuxSessionView>> listTmuxSessions(String hostId) async {
    final sessions = await frb_session.listTmuxSessions(hostId: hostId);
    return sessions.map(TmuxSessionView.fromBridge).toList(growable: false);
  }

  @override
  Future<TmuxSessionView> ensureTmuxSession(
    String hostId,
    String sessionName,
    String workdir,
  ) async {
    final info = await frb_session.ensureTmuxSession(
      hostId: hostId,
      sessionName: sessionName,
      workdir: workdir,
    );
    return TmuxSessionView.fromBridge(info);
  }

  @override
  Future<AgentEnvironmentView> probeAgentEnvironment(String hostId) async {
    final env = await frb_session.probeAgentEnvironment(hostId: hostId);
    return AgentEnvironmentView(
      tmuxPath: env.tmuxPath,
      shell: env.shell,
      path: env.path,
    );
  }

  @override
  Future<List<AgentSessionView>> listAgentSessions(
    String hostId, {
    String source = 'opencode',
    int limit = 200,
  }) async {
    final sessions = await frb_session.listAgentSessions(
      hostId: hostId,
      source: source,
      limit: limit,
    );
    return sessions.map(AgentSessionView.fromBridge).toList(growable: false);
  }

  @override
  Future<List<AgentConversationMessageView>> loadAgentConversation(
    String hostId,
    String sessionId, {
    String source = 'opencode',
    int limit = 60,
  }) async {
    final messages = await frb_session.loadAgentConversation(
      hostId: hostId,
      source: source,
      sessionId: sessionId,
      limit: limit,
    );
    return messages
        .map(AgentConversationMessageView.fromBridge)
        .toList(growable: false);
  }

  @override
  Future<TmuxSessionView> ensureAgentTmuxSession(
    String hostId,
    String source,
    String sessionId, {
    String directory = '',
  }) async {
    final info = await frb_session.ensureAgentTmuxSession(
      hostId: hostId,
      source: source,
      sessionId: sessionId,
      directory: directory,
    );
    return TmuxSessionView.fromBridge(info);
  }

  @override
  Stream<AgentEventView> attachAgentTmux(
    String hostId,
    String attachmentId,
    String sessionName, {
    int cols = 90,
    int rows = 24,
  }) {
    return frb_session
        .attachAgentTmux(
          hostId: hostId,
          attachmentId: attachmentId,
          sessionName: sessionName,
          cols: cols,
          rows: rows,
        )
        .map(AgentEventView.fromBridge);
  }

  @override
  Future<void> detachAgentTmux(String hostId, String attachmentId) {
    return frb_session.detachAgentTmux(
      hostId: hostId,
      attachmentId: attachmentId,
    );
  }

  @override
  Future<void> sendAgentInput(
    String hostId,
    String attachmentId,
    List<int> data, {
    required bool useBracketedPaste,
  }) {
    return frb_session.sendAgentInput(
      hostId: hostId,
      attachmentId: attachmentId,
      data: data,
      useBracketedPaste: useBracketedPaste,
    );
  }

  @override
  Future<void> resizeAgentPty(
    String hostId,
    String attachmentId,
    int cols,
    int rows,
  ) {
    return frb_session.resizeAgentPty(
      hostId: hostId,
      attachmentId: attachmentId,
      cols: cols,
      rows: rows,
    );
  }
}

List<ServiceStatusView> parseServiceStatuses(String output) {
  const skippedStates = <String>{
    '',
    'absent',
    'not-found',
    'not found',
    'unknown',
    'offline',
  };
  final services = <ServiceStatusView>[];
  for (final line in output.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) {
      continue;
    }
    final fields = trimmed.split(RegExp(r'\s+'));
    if (fields.length < 2) {
      continue;
    }
    final name = fields.first.toLowerCase();
    final state = fields.skip(1).join(' ');
    final lower = state.toLowerCase();
    if (skippedStates.contains(lower)) {
      continue;
    }
    final ServiceHealth health;
    if (name == 'systemd') {
      if (lower.contains('running')) {
        health = ServiceHealth.healthy;
      } else if (lower.contains('degraded') ||
          lower.contains('starting') ||
          lower.contains('stopping') ||
          lower.contains('initializing') ||
          lower.contains('maintenance')) {
        health = ServiceHealth.warning;
      } else if (lower.contains('stopped') || lower.contains('failed')) {
        health = ServiceHealth.critical;
      } else {
        health = ServiceHealth.unknown;
      }
    } else if (name == 'docker') {
      if (lower.contains('running')) {
        health = ServiceHealth.healthy;
      } else if (lower == 'active') {
        health = ServiceHealth.healthy;
      } else if (lower.contains('activating') || lower.contains('reloading')) {
        health = ServiceHealth.warning;
      } else if (lower.contains('stopped') ||
          lower.contains('inactive') ||
          lower.contains('failed')) {
        health = ServiceHealth.critical;
      } else {
        health = ServiceHealth.unknown;
      }
    } else {
      if (lower == 'active' || lower.contains('running')) {
        health = ServiceHealth.healthy;
      } else if (lower.contains('activating') ||
          lower.contains('reloading') ||
          lower.contains('deactivating')) {
        health = ServiceHealth.warning;
      } else if (lower.contains('inactive') ||
          lower.contains('failed') ||
          lower.contains('stopped') ||
          lower.contains('dead')) {
        health = ServiceHealth.critical;
      } else if (lower == 'installed') {
        health = ServiceHealth.warning;
      } else {
        health = ServiceHealth.unknown;
      }
    }
    services.add(ServiceStatusView(name: name, health: health, detail: state));
  }
  return services;
}

const String monitorProcessProbeCommand =
    'out=\$(ps -eo pid=,comm=,pcpu=,pmem= 2>/dev/null); '
    "printf '%s\\n' \"\$out\" | sort -k3 -nr | head -n 6; "
    "printf '%s\\n' \"\$out\" | sort -k4 -nr | head -n 6";

List<ProcessInfoView> parseProcesses(String output) {
  final processes = <ProcessInfoView>[];
  final seenPids = <String>{};
  for (final line in output.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) {
      continue;
    }
    final fields = trimmed.split(RegExp(r'\s+'));
    if (fields.length < 2 || int.tryParse(fields[0]) == null) {
      continue;
    }
    if (!seenPids.add(fields[0])) {
      continue;
    }
    processes.add(
      ProcessInfoView(
        pid: fields[0],
        command: fields[1],
        cpuPercent: double.tryParse(fields.elementAtOrNull(2) ?? '') ?? 0,
        memPercent: double.tryParse(fields.elementAtOrNull(3) ?? '') ?? 0,
      ),
    );
  }
  return processes;
}

List<PortInfoView> parsePorts(String output) {
  final ports = <PortInfoView>[];
  for (final line in output.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) {
      continue;
    }
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('state ') ||
        lower.startsWith('proto ') ||
        lower.startsWith('netid ')) {
      continue;
    }
    ports.add(PortInfoView(label: trimmed));
  }
  return ports;
}
