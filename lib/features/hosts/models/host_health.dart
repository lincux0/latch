import '../../../core/gateway/host_console_gateway.dart';

const double kHostCpuAbnormalThreshold = 95;
const double kHostMemoryAbnormalThreshold = 95;
const double kHostDiskAbnormalThreshold = 90;

class HostHealth {
  const HostHealth({
    this.hasMetrics = false,
    this.cpuAbnormal = false,
    this.memoryAbnormal = false,
    this.diskAbnormal = false,
  });

  factory HostHealth.fromMetrics(SystemMetricsView? metrics) {
    if (metrics == null) {
      return const HostHealth();
    }
    return HostHealth(
      hasMetrics: true,
      cpuAbnormal: metrics.cpuUsagePercent > kHostCpuAbnormalThreshold,
      memoryAbnormal: metrics.memoryPercent > kHostMemoryAbnormalThreshold,
      diskAbnormal: metrics.diskRootPercent > kHostDiskAbnormalThreshold,
    );
  }

  final bool hasMetrics;
  final bool cpuAbnormal;
  final bool memoryAbnormal;
  final bool diskAbnormal;

  bool get abnormal => cpuAbnormal || memoryAbnormal || diskAbnormal;
  bool get normal => hasMetrics && !abnormal;
}
