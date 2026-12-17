import 'package:flutter_test/flutter_test.dart';
import 'package:latch/bridge/api/types.dart' as frb_types;
import 'package:latch/core/gateway/host_console_gateway.dart';

void main() {
  test('parses detected services and skips undetected ones', () {
    final services = parseServiceStatuses(
      'systemd\tdegraded\n'
      'docker\trunning\n'
      'xray\tactive\n'
      'sing-box\tactive\n'
      'nginx\tinactive\n'
      'caddy\treloading\n'
      'fail2ban\tnot-found\n'
      'mariadb\tabsent\n',
    );
    expect(services.map((service) => service.name).toList(), <String>[
      'systemd',
      'docker',
      'xray',
      'sing-box',
      'nginx',
      'caddy',
    ]);
    expect(services[0].health, ServiceHealth.warning);
    expect(services[1].health, ServiceHealth.healthy);
    expect(services[2].health, ServiceHealth.healthy);
    expect(services[3].health, ServiceHealth.healthy);
    expect(services[4].health, ServiceHealth.critical);
    expect(services[5].health, ServiceHealth.warning);

    expect(
      parseServiceStatuses(
        'systemd\toffline\ndocker\tabsent\nxray\tnot-found\nunknown\tunknown\n',
      ),
      isEmpty,
    );
    final installed = parseServiceStatuses('sing-box\tinstalled');
    expect(installed.single.name, 'sing-box');
    expect(installed.single.health, ServiceHealth.warning);
    final running = parseServiceStatuses('sing-box\tactive');
    expect(running.single.health, ServiceHealth.healthy);
  });

  test('parses process rows, deduplicates PIDs and skips malformed lines', () {
    final processes = parseProcesses(
      '  123 nginx 12.5 3.2\n'
      'not-a-pid foo 1 1\n'
      '  456 sshd 0.4 0.6\n'
      '  123 nginx 12.5 3.2\n'
      '  789 redis-server 0.1 48.9\n',
    );
    expect(processes, hasLength(3));
    expect(processes.first.pid, '123');
    expect(processes.first.command, 'nginx');
    expect(processes.first.cpuPercent, 12.5);
    expect(processes[1].memPercent, 0.6);
    expect(processes.last.pid, '789');
    expect(processes.last.memPercent, 48.9);
    expect(monitorProcessProbeCommand, contains('sort -k3 -nr | head -n 6'));
    expect(monitorProcessProbeCommand, contains('sort -k4 -nr | head -n 6'));
  });

  test('parses listening ports and skips ss/netstat headers', () {
    final ports = parsePorts(
      'State Recv-Q Send-Q Local Address:Port Peer Address:Port Process\n'
      'LISTEN 0 128 0.0.0.0:22 0.0.0.0:* users:(("sshd",pid=1,fd=3))\n'
      'Proto Recv-Q Send-Q Local Address Foreign Address State\n'
      'tcp 0 0 0.0.0.0:443 0.0.0.0:* LISTEN\n',
    );
    expect(ports, hasLength(2));
    expect(ports.first.label, contains('0.0.0.0:22'));
    expect(ports.last.label, contains('0.0.0.0:443'));
  });

  test('maps bridge conversation messages and tool calls', () {
    const message = frb_types.AgentConversationMessage(
      id: 'm1',
      role: 'assistant',
      text: '完成',
      reasoning: '先检查',
      toolCalls: <frb_types.AgentToolCall>[
        frb_types.AgentToolCall(
          name: 'shell',
          status: 'completed',
          detail: 'ls -la',
        ),
      ],
      workItems: <frb_types.AgentWorkItem>[
        frb_types.AgentWorkItem(
          kind: 'thought',
          text: '先检查',
          toolName: '',
          toolStatus: '',
          toolDetail: '',
        ),
        frb_types.AgentWorkItem(
          kind: 'tool',
          text: '',
          toolName: 'shell',
          toolStatus: 'completed',
          toolDetail: 'ls -la',
        ),
      ],
      timestampMs: 1234,
    );
    final view = AgentConversationMessageView.fromBridge(message);
    expect(view.id, 'm1');
    expect(view.role, 'assistant');
    expect(view.isUser, isFalse);
    expect(view.text, '完成');
    expect(view.reasoning, '先检查');
    expect(view.toolCalls.single.name, 'shell');
    expect(view.toolCalls.single.status, 'completed');
    expect(view.toolCalls.single.detail, 'ls -la');
    expect(view.workItems, hasLength(2));
    expect(view.workItems.first.kind, AgentWorkItemKind.thought);
    expect(view.workItems.last.toolCall?.name, 'shell');
    expect(view.timestampMs, 1234);
  });

  test('maps bridge agent sessions into view model', () {
    const info = frb_types.AgentSessionInfo(
      id: 'ses_abc',
      title: '修复登录',
      directory: '/srv/app',
      updatedAtMs: 123456,
      source: 'opencode',
    );
    final view = AgentSessionView.fromBridge(info);
    expect(view.id, 'ses_abc');
    expect(view.title, '修复登录');
    expect(view.directory, '/srv/app');
    expect(view.updatedAtMs, 123456);
    expect(view.source, 'opencode');
  });

  test('command block combines output and reports failure', () {
    const block = CommandBlockView(
      command: 'false',
      exitCode: 1,
      stdout: 'out',
      stderr: 'err',
      durationMs: 12,
      truncated: false,
    );
    expect(block.failed, isTrue);
    expect(block.combinedOutput, 'out\nerr');
  });
  test('maps bridge metrics timestamp from rust timestampMs', () {
    final metrics = frb_types.SystemMetrics(
      timestampMs: 1700000000123,
      cpuUsagePercent: 1,
      loadAvg1M: 2,
      memUsedMb: BigInt.from(3),
      memTotalMb: BigInt.from(4),
      swapUsedMb: BigInt.from(5),
      diskRootPercent: 6,
      netRxKbps: 7,
      netTxKbps: 8,
    );
    final view = SystemMetricsView.fromBridge(metrics);
    expect(view.timestamp.millisecondsSinceEpoch, 1700000000123);
  });
}
