import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/gateway/gateway_providers.dart';
import '../../../core/gateway/host_console_gateway.dart';
import '../../../core/platform/app_platform_policy.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/desktop_shell.dart';
import '../../../widgets/metric_sparkline.dart';
import '../../../widgets/skeleton_block.dart';
import '../../../widgets/surface_card.dart';
import '../../hosts/models/host_connection.dart';
import '../../hosts/models/host_health.dart';
import '../../hosts/models/host_profile.dart';
import '../../hosts/state/host_controllers.dart';

part 'metric_detail.dart';

class MonitorPage extends ConsumerStatefulWidget {
  const MonitorPage({super.key, required this.host, required this.isActive});

  final HostProfile host;
  final bool isActive;

  @override
  ConsumerState<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends ConsumerState<MonitorPage> {
  static const int _maxPoints = 24;

  StreamSubscription<SystemMetricsView>? _metricsSubscription;
  late final AppLifecycleListener _lifecycleListener;
  final _history = ValueNotifier<List<SystemMetricsView>>(const []);
  int? _uptimeSeconds;
  List<ServiceStatusView> _services = const <ServiceStatusView>[];
  String? _error;
  bool _refreshing = false;
  bool _probeFailed = false;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(onResume: _handleAppResume);
    unawaited(_loadAuxiliary());
    if (widget.isActive) {
      _startMonitoring();
    }
  }

  @override
  void didUpdateWidget(covariant MonitorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.host.id != widget.host.id) {
      _stopMonitoring();
      _history.value = const [];
      _uptimeSeconds = null;
      _services = const <ServiceStatusView>[];
      _error = null;
      _probeFailed = false;
      unawaited(_loadAuxiliary());
      if (widget.isActive) {
        _startMonitoring();
      }
      return;
    }
    if (oldWidget.isActive != widget.isActive) {
      if (widget.isActive) {
        _startMonitoring();
      } else {
        _stopMonitoring();
      }
    }
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    _stopMonitoring();
    _history.dispose();
    super.dispose();
  }

  void _startMonitoring() {
    if (_metricsSubscription != null) {
      return;
    }
    final gateway = ref.read(hostConsoleGatewayProvider);
    late final StreamSubscription<SystemMetricsView> subscription;
    subscription = gateway
        .watchMetrics(
          widget.host.id,
          intervalMs: ref.read(appSettingsProvider).sampleIntervalMs,
        )
        .listen(
          (metrics) {
            if (!mounted || !identical(_metricsSubscription, subscription)) {
              return;
            }
            if (_error != null) setState(() => _error = null);
            final samples = _history.value;
            _history.value = [
              ...samples.skip(samples.length >= _maxPoints ? 1 : 0),
              metrics,
            ];
          },
          onError: (Object error) {
            if (!mounted || !identical(_metricsSubscription, subscription)) {
              return;
            }
            setState(() => _error = error.toString());
          },
          onDone: () {
            if (identical(_metricsSubscription, subscription)) {
              _metricsSubscription = null;
            }
          },
        );
    _metricsSubscription = subscription;
  }

  void _restartMonitoring() {
    _stopMonitoring();
    if (mounted && _error != null) {
      setState(() => _error = null);
    }
    if (widget.isActive) {
      _startMonitoring();
    }
  }

  void _handleAppResume() {
    if (!mounted || !widget.isActive) {
      return;
    }
    final phase =
        ref.read(hostConnectionProvider)[widget.host.id]?.status.phase;
    if (phase != HostConnectionPhase.connected) {
      return;
    }
    final latest = _history.value.lastOrNull;
    final intervalMs = ref.read(appSettingsProvider).sampleIntervalMs;
    final stale =
        latest == null ||
        DateTime.now().difference(latest.timestamp).inMilliseconds >
            (intervalMs * 3).clamp(8000, 30000);
    if (_error != null || _metricsSubscription == null || stale) {
      _restartMonitoring();
    }
  }

  void _stopMonitoring() {
    final subscription = _metricsSubscription;
    _metricsSubscription = null;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
  }

  Future<void> _loadAuxiliary() async {
    final gateway = ref.read(hostConsoleGatewayProvider);
    final id = widget.host.id;
    setState(() => _refreshing = true);
    try {
      final results = await Future.wait<Object?>(<Future<Object?>>[
        gateway.uptimeSeconds(widget.host.id),
        gateway.loadServices(widget.host.id),
      ]);
      if (!mounted || id != widget.host.id) return;
      setState(() {
        _probeFailed = false;
        _uptimeSeconds = results[0] as int?;
        _services = results[1] as List<ServiceStatusView>;
      });
    } catch (_) {
      if (mounted && id == widget.host.id) setState(() => _probeFailed = true);
    } finally {
      if (mounted && id == widget.host.id) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    ref.listen<int>(
      appSettingsProvider.select((settings) => settings.sampleIntervalMs),
      (previous, next) {
        if (widget.isActive && previous != next) {
          _stopMonitoring();
          _startMonitoring();
        }
      },
    );
    ref.listen<HostConnectionPhase?>(
      hostConnectionProvider.select(
        (runtimes) => runtimes[widget.host.id]?.status.phase,
      ),
      (previous, next) {
        if (!widget.isActive) {
          return;
        }
        if (next == HostConnectionPhase.connected &&
            previous != HostConnectionPhase.connected &&
            (_metricsSubscription == null || _error != null)) {
          _restartMonitoring();
        }
      },
    );
    final sampleIntervalSeconds =
        ref.watch(
          appSettingsProvider.select((settings) => settings.sampleIntervalMs),
        ) /
        1000;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final scaler = MediaQuery.textScalerOf(context);
    final wide = useWideLayout(
      context,
      ref.watch(appPlatformPolicyProvider),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final compact = width < 360;
        final desktop = wide && width >= 560;
        final singleColumn = scaler.scale(14) > 21 || width < 310;
        final columns = desktop
            ? (width >= 900 ? 4 : 2)
            : (singleColumn ? 1 : 2);
        final scaleExtra =
            (scaler.scale(30) - 30).clamp(0.0, 90.0) * 1.5;
        final tileHeight = desktop
            ? (columns == 4 ? 176.0 : 186.0) + scaleExtra
            : (width * .45).clamp(150.0, 196.0) + scaleExtra;
        return ListView(
          padding: desktop
              ? EdgeInsets.fromLTRB(24, 18, 24, bottomInset + 28)
              : EdgeInsets.fromLTRB(16, 12, 16, bottomInset + 24),
          children: [
        ValueListenableBuilder(
          valueListenable: _history,
          builder: (context, history, _) {
            final latest = history.lastOrNull;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  key: const ValueKey('monitor-host-summary'),
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(_formatUptime(_uptimeSeconds), style: text.bodySmall),
                    Text(
                      latest == null
                          ? '等待采样'
                          : '最后采样 ${_clock(latest.timestamp)}',
                      key: const ValueKey('monitor-last-updated'),
                      style: text.bodySmall?.copyWith(
                        fontFeatures: AppTextStyles.tabular,
                        color: _error != null
                            ? colors.warning
                            : colors.textMuted,
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '监控流中断：$_error',
                          style: text.bodySmall?.copyWith(color: colors.danger),
                        ),
                      ),
                      TextButton(
                        key: const ValueKey<String>('monitor-retry-stream'),
                        onPressed: _restartMonitoring,
                        style: TextButton.styleFrom(
                          foregroundColor: colors.danger,
                          minimumSize: const Size(44, 32),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                GridView(
                  shrinkWrap: true,
                  primary: false,
                  padding: EdgeInsets.zero,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    mainAxisExtent: tileHeight,
                  ),
                  children: [
                    for (final metric in _Metric.values)
                      _MetricCard(
                        key: ValueKey('metric-card-${metric.name}'),
                        metric: metric,
                        samples: history,
                        compact: compact,
                        interval: sampleIntervalSeconds,
                        onTap: () =>
                            _openDetails(metric, sampleIntervalSeconds),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        SurfaceCard(
          padding: const EdgeInsets.fromLTRB(16, 4, 12, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '关键服务',
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('monitor-refresh-services'),
                    tooltip: '刷新服务状态',
                    onPressed: _refreshing ? null : _loadAuxiliary,
                    icon: _refreshing
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded, size: 20),
                  ),
                ],
              ),
              if (_probeFailed)
                Text(
                  '服务刷新失败，请重试',
                  style: text.bodySmall?.copyWith(color: colors.warning),
                ),
              if (_services.isEmpty && !_refreshing && !_probeFailed)
                Text('暂无服务数据', style: text.bodySmall),
              if (_services.isNotEmpty)
                Wrap(
                  key: const ValueKey('service-pills-wrap'),
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final service in _services) _ServicePill(service),
                  ],
                ),
            ],
          ),
        ),
          ],
        );
      },
    );
  }

  Future<void> _openDetails(_Metric metric, double interval) async {
    await AppBottomSheet.show<void>(
      context: context,
      title: widget.host.name,
      child: _MonitorDetailsSheet(
        metric: metric,
        interval: interval,
        history: _history,
        gateway: ref.read(hostConsoleGatewayProvider),
        hostId: widget.host.id,
      ),
    );
  }

  static String _formatUptime(int? seconds) {
    if (seconds == null || seconds < 0) {
      return '运行时长 --';
    }
    final days = seconds ~/ 86400;
    final hours = (seconds % 86400) ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    if (days > 0) {
      return '运行 $days天 $hours小时';
    }
    if (hours > 0) {
      return '运行 $hours小时 $minutes分';
    }
    return '运行 $minutes分';
  }
}

String _clock(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}

enum _Metric {
  cpu('CPU / 负载', 'CPU 使用率', Icons.memory_rounded),
  memory('内存 / Swap', '内存使用率', Icons.dns_outlined),
  disk('磁盘', '根分区使用率', Icons.storage_rounded),
  network('网络吞吐', '网络吞吐', Icons.swap_vert_rounded);

  const _Metric(this.title, this.label, this.icon);
  final String title;
  final String label;
  final IconData icon;

  Color color(LatchColors colors) => switch (this) {
    cpu =>
      colors.isDark ? const Color(0xFF4DE1BC) : LatchPalette.teal.lightAccent,
    memory => colors.info,
    disk => colors.isDark ? const Color(0xFFFFB959) : colors.warning,
    network =>
      colors.isDark ? const Color(0xFFC29BFF) : LatchPalette.violet.lightAccent,
  };

  double read(SystemMetricsView m) => switch (this) {
    cpu => m.cpuUsagePercent,
    memory => m.memoryPercent,
    disk => m.diskRootPercent,
    network => m.networkKbps,
  };

  // Rust reports kilobits per second. Display decimal byte rates.
  static (String, String) rate(double kbps) {
    final kb = kbps / 8;
    if (kb >= 1000000) return ((kb / 1000000).toStringAsFixed(2), 'GB/s');
    if (kb >= 1000) return ((kb / 1000).toStringAsFixed(2), 'MB/s');
    return (kb.toStringAsFixed(1), 'KB/s');
  }

  String description(SystemMetricsView m) {
    String speed(double value) {
      final (number, unit) = rate(value);
      return '$number $unit';
    }

    return switch (this) {
      cpu => '1 分钟平均负载  ${m.loadAvg1m.toStringAsFixed(2)}',
      memory => '${m.memUsedMb} / ${m.memTotalMb} MB · Swap ${m.swapUsedMb} MB',
      disk => '挂载点  /',
      network => '↓ ${speed(m.netRxKbps)}    ↑ ${speed(m.netTxKbps)}',
    };
  }
}

class _Reading extends StatelessWidget {
  const _Reading(this.metric, this.sample, {this.color});
  final _Metric metric;
  final SystemMetricsView? sample;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final value = sample == null ? null : metric.read(sample!);
    final (number, unit) = value == null
        ? ('—', '')
        : metric == _Metric.network
        ? _Metric.rate(value)
        : (value.toStringAsFixed(1), '%');
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: color == null ? Alignment.centerLeft : Alignment.centerRight,
      child: Text.rich(
        TextSpan(
          text: number,
          children: [
            TextSpan(
              text: unit == '%' ? unit : ' $unit',
              style: const TextStyle(
                fontSize: 14,
                letterSpacing: 0,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        style: context.latchText.headlineMedium?.copyWith(
          fontSize: 30,
          height: 1.15,
          letterSpacing: -0.8,
          fontFeatures: AppTextStyles.tabular,
          color: color ?? context.latchColors.textPrimary,
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    super.key,
    required this.metric,
    required this.samples,
    required this.compact,
    required this.interval,
    required this.onTap,
  });

  final _Metric metric;
  final List<SystemMetricsView> samples;
  final bool compact;
  final double interval;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final color = metric.color(colors);
    final health = HostHealth.fromMetrics(samples.lastOrNull);
    final abnormal = switch (metric) {
      _Metric.cpu => health.cpuAbnormal,
      _Metric.memory => health.memoryAbnormal,
      _Metric.disk => health.diskAbnormal,
      _Metric.network => false,
    };
    final abnormalTint = abnormal
        ? Color.alphaBlend(
            colors.danger.withValues(alpha: colors.isDark ? 0.16 : 0.10),
            colors.surface,
          )
        : null;
    return SurfaceCard(
      backgroundColor: abnormalTint,
      padding: EdgeInsets.all(compact ? 12 : 16),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(metric.icon, size: 20, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  metric.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.latchText.bodyMedium?.copyWith(
                    fontSize: compact ? 12 : 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _Reading(metric, samples.lastOrNull),
          const SizedBox(height: 10),
          Expanded(child: _Trend(metric, samples, interval)),
        ],
      ),
    );
  }
}

class _Trend extends StatelessWidget {
  const _Trend(
    this.metric,
    this.samples,
    this.interval, {
    this.expanded = false,
  });
  final _Metric metric;
  final List<SystemMetricsView> samples;
  final double interval;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    if (samples.isEmpty) return const SkeletonBlock(height: 48);
    return MetricSparkline(
      values: samples.map(metric.read).toList(),
      timestamps: samples.map((m) => m.timestamp).toList(),
      color: metric.color(context.latchColors),
      maxY: metric == _Metric.network ? null : 100,
      sampleIntervalSeconds: interval,
      showGrid: expanded,
    );
  }
}

class _ServicePill extends StatelessWidget {
  const _ServicePill(this.service);
  final ServiceStatusView service;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final color = switch (service.health) {
      ServiceHealth.healthy => colors.success,
      ServiceHealth.warning => colors.warning,
      ServiceHealth.critical => colors.danger,
      ServiceHealth.unknown => colors.textMuted,
    };
    return Tooltip(
      message: '${service.name} · ${service.detail}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: ShapeDecoration(
          color: colors.surfaceRaised,
          shape: const StadiumBorder(),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 8, color: color),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                service.health == ServiceHealth.healthy
                    ? service.name
                    : '${service.name} · ${service.detail}',
                overflow: TextOverflow.ellipsis,
                style: context.latchText.bodySmall?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
