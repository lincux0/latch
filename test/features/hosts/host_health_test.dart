import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/gateway/host_console_gateway.dart';
import 'package:latch/features/hosts/models/host_health.dart';

SystemMetricsView _metrics({
  double cpu = 20,
  double memoryPercent = 50,
  double disk = 40,
}) {
  return SystemMetricsView(
    timestamp: DateTime(2026, 1, 1),
    cpuUsagePercent: cpu,
    loadAvg1m: 0.4,
    memUsedMb: (1000 * memoryPercent / 100).round(),
    memTotalMb: 1000,
    swapUsedMb: 0,
    diskRootPercent: disk,
    netRxKbps: 1,
    netTxKbps: 1,
  );
}

void main() {
  test('no metrics is unknown', () {
    final health = HostHealth.fromMetrics(null);
    expect(health.hasMetrics, isFalse);
    expect(health.normal, isFalse);
    expect(health.abnormal, isFalse);
  });

  test('metrics within thresholds are normal', () {
    final health = HostHealth.fromMetrics(
      _metrics(cpu: 95, memoryPercent: 95, disk: 90),
    );
    expect(health.hasMetrics, isTrue);
    expect(health.cpuAbnormal, isFalse);
    expect(health.memoryAbnormal, isFalse);
    expect(health.diskAbnormal, isFalse);
    expect(health.normal, isTrue);
    expect(health.abnormal, isFalse);
  });

  test('cpu above 95 percent is abnormal', () {
    final health = HostHealth.fromMetrics(_metrics(cpu: 95.1));
    expect(health.cpuAbnormal, isTrue);
    expect(health.memoryAbnormal, isFalse);
    expect(health.diskAbnormal, isFalse);
    expect(health.abnormal, isTrue);
    expect(health.normal, isFalse);
  });

  test('memory above 95 percent is abnormal', () {
    final health = HostHealth.fromMetrics(_metrics(memoryPercent: 95.1));
    expect(health.memoryAbnormal, isTrue);
    expect(health.cpuAbnormal, isFalse);
    expect(health.diskAbnormal, isFalse);
  });

  test('disk above 90 percent is abnormal', () {
    final health = HostHealth.fromMetrics(_metrics(disk: 90.1));
    expect(health.diskAbnormal, isTrue);
    expect(health.cpuAbnormal, isFalse);
    expect(health.memoryAbnormal, isFalse);
  });
}
