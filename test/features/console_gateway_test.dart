import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/gateway/host_console_gateway.dart';

void main() {
  test('parses systemd and docker probe output', () {
    final services = parseServiceStatuses(
      'systemd\tdegraded\ndocker\trunning\n',
    );
    expect(services, hasLength(2));
    expect(services[0].name, 'systemd');
    expect(services[0].health, ServiceHealth.warning);
    expect(services[1].name, 'docker');
    expect(services[1].health, ServiceHealth.healthy);

    final absent = parseServiceStatuses('docker\tabsent');
    expect(absent.single.health, ServiceHealth.warning);
  });

  test('parses process rows and skips malformed lines', () {
    final processes = parseProcesses(
      '  123 nginx 12.5 3.2\nnot-a-pid foo 1 1\n  456 sshd 0.4 0.6\n',
    );
    expect(processes, hasLength(2));
    expect(processes.first.pid, '123');
    expect(processes.first.command, 'nginx');
    expect(processes.first.cpuPercent, 12.5);
    expect(processes.last.memPercent, 0.6);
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
}
