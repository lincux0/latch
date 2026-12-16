import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/gateway/gateway_providers.dart';
import '../../../core/gateway/host_console_gateway.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/metric_sparkline.dart';
import '../../../widgets/pill_badge.dart';
import '../../../widgets/skeleton_block.dart';
import '../../../widgets/status_pulse_dot.dart';
import '../../../widgets/surface_card.dart';
import '../../hosts/models/host_connection.dart';
import '../../hosts/models/host_profile.dart';
import '../../hosts/state/host_controllers.dart';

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
  final List<SystemMetricsView> _history = <SystemMetricsView>[];
  SystemMetricsView? _latest;
  int? _uptimeSeconds;
  List<ServiceStatusView> _services = const <ServiceStatusView>[];
  String? _error;

  @override
  void initState() {
    super.initState();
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
      _history.clear();
      _latest = null;
      _uptimeSeconds = null;
      _services = const <ServiceStatusView>[];
      _error = null;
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
    _stopMonitoring();
    super.dispose();
  }

  void _startMonitoring() {
    if (_metricsSubscription != null) {
      return;
    }
    final gateway = ref.read(hostConsoleGatewayProvider);
    _metricsSubscription = gateway
        .watchMetrics(
          widget.host.id,
          intervalMs: ref.read(appSettingsProvider).sampleIntervalMs,
        )
        .listen(
          (metrics) {
            if (!mounted) {
              return;
            }
            setState(() {
              _latest = metrics;
              _error = null;
              _history.add(metrics);
              if (_history.length > _maxPoints) {
                _history.removeAt(0);
              }
            });
          },
          onError: (Object error) {
            if (!mounted) {
              return;
            }
            setState(() => _error = error.toString());
          },
        );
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
    try {
      final results = await Future.wait<Object?>(<Future<Object?>>[
        gateway.uptimeSeconds(widget.host.id),
        gateway.loadServices(widget.host.id),
      ]);
      if (!mounted) {
        return;
      }
      setState(() {
        _uptimeSeconds = results[0] as int?;
        _services = results[1] as List<ServiceStatusView>;
      });
    } catch (_) {
      // Auxiliary status is optional; metrics keep flowing when probes fail.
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
    final sampleIntervalSeconds =
        ref.watch(
          appSettingsProvider.select((settings) => settings.sampleIntervalMs),
        ) /
        1000;
    final runtime = ref.watch(hostConnectionProvider)[widget.host.id];
    final online = runtime?.status.phase == HostConnectionPhase.connected;
    final latest = _latest;
    final history = _history;
    final timestamps = history.map((metrics) => metrics.timestamp).toList();

    final cpuSeries = history.map((m) => m.cpuUsagePercent).toList();
    final memSeries = history.map((m) => m.memoryPercent).toList();
    final diskSeries = history.map((m) => m.diskRootPercent).toList();
    final netSeries = history.map((m) => m.networkKbps).toList();
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.lg + bottomInset,
      ),
      children: <Widget>[
        SurfaceCard(
          key: const ValueKey<String>('monitor-host-summary'),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: 14,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              StatusPulseDot(
                color: online ? colors.success : colors.textMuted,
                active: online,
                size: 9,
                semanticLabel: online ? '在线' : '离线',
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      widget.host.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: <Widget>[
                        Icon(
                          Icons.schedule_rounded,
                          size: 13,
                          color: colors.textMuted,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            _formatUptime(_uptimeSeconds),
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.mono(
                              size: 11.5,
                              color: colors.textMuted,
                            ),
                          ),
                        ),
                        if (latest != null) ...<Widget>[
                          const SizedBox(width: AppSpacing.xs),
                          Flexible(
                            child: Text(
                              '最后采样 ${_formatClock(latest.timestamp)}',
                              key: const ValueKey<String>(
                                'monitor-last-updated',
                              ),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.mono(
                                size: 11.5,
                                color: _error != null
                                    ? colors.warning
                                    : colors.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              PillBadge(
                label: online ? '在线' : '离线',
                color: online ? colors.success : colors.textMuted,
              ),
            ],
          ),
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          Text(
            '监控流中断：$_error',
            style: text.bodySmall?.copyWith(color: colors.danger),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        GridView(
          shrinkWrap: true,
          primary: false,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: AppSpacing.sm,
            crossAxisSpacing: AppSpacing.sm,
            mainAxisExtent: 144,
          ),
          children: <Widget>[
            _MetricCard(
              key: const ValueKey<String>('metric-card-cpu'),
              title: 'CPU / 负载',
              icon: Icons.memory_rounded,
              color: colors.accent,
              value: latest == null
                  ? '--'
                  : '${latest.cpuUsagePercent.toStringAsFixed(1)}%',
              subtitle: latest == null
                  ? '等待采样'
                  : 'Load ${latest.loadAvg1m.toStringAsFixed(2)} · 1m',
              values: cpuSeries,
              timestamps: timestamps,
              maxY: 100,
              sampleIntervalSeconds: sampleIntervalSeconds,
              onTap: () => _openDetails('CPU 与 Top 进程'),
            ),
            _MetricCard(
              key: const ValueKey<String>('metric-card-memory'),
              title: '内存 / Swap',
              icon: Icons.layers_rounded,
              color: colors.info,
              value: latest == null
                  ? '--'
                  : '${latest.memoryPercent.toStringAsFixed(1)}%',
              subtitle: latest == null
                  ? '等待采样'
                  : '${latest.memUsedMb} / ${latest.memTotalMb} MB\nSwap ${latest.swapUsedMb} MB',
              subtitleMaxLines: 2,
              values: memSeries,
              timestamps: timestamps,
              maxY: 100,
              sampleIntervalSeconds: sampleIntervalSeconds,
              onTap: () => _openDetails('内存与 Top 进程'),
            ),
            _MetricCard(
              key: const ValueKey<String>('metric-card-disk'),
              title: '磁盘',
              icon: Icons.storage_rounded,
              color: colors.warning,
              value: latest == null
                  ? '--'
                  : '${latest.diskRootPercent.toStringAsFixed(1)}%',
              subtitle: '根分区 /',
              values: diskSeries,
              timestamps: timestamps,
              maxY: 100,
              sampleIntervalSeconds: sampleIntervalSeconds,
              onTap: () => _openDetails('磁盘与监听端口'),
            ),
            _MetricCard(
              key: const ValueKey<String>('metric-card-network'),
              title: '网络吞吐',
              icon: Icons.swap_vert_rounded,
              color: colors.success,
              value: latest == null
                  ? '--'
                  : '${_formatRate(latest.netRxKbps)} KB/s',
              subtitle: latest == null
                  ? '等待采样'
                  : '↓ ${_formatRate(latest.netRxKbps)}  ↑ ${_formatRate(latest.netTxKbps)}',
              values: netSeries,
              timestamps: timestamps,
              sampleIntervalSeconds: sampleIntervalSeconds,
              onTap: () => _openDetails('网络与监听端口'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xxs),
        Row(
          children: <Widget>[
            Text(
              '关键服务',
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const Spacer(),
            IconButton(
              key: const ValueKey<String>('monitor-refresh-services'),
              tooltip: '刷新服务状态',
              onPressed: _loadAuxiliary,
              style: IconButton.styleFrom(
                backgroundColor: colors.surfaceRaised,
                foregroundColor: colors.textSecondary,
                minimumSize: const Size(34, 34),
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              icon: const Icon(Icons.refresh_rounded, size: 18),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        _ServicePills(services: _services),
      ],
    );
  }

  Future<void> _openDetails(String title) async {
    if (!mounted) {
      return;
    }
    await AppBottomSheet.show<void>(
      context: context,
      title: '监控详情',
      subtitle: title,
      child: _MonitorDetailsSheet(
        hostId: widget.host.id,
        gateway: ref.read(hostConsoleGatewayProvider),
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

  static String _formatRate(double kbps) {
    if (kbps >= 1024) {
      return (kbps / 1024).toStringAsFixed(1);
    }
    return kbps.toStringAsFixed(1);
  }

  static String _formatClock(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    super.key,
    required this.title,
    required this.icon,
    required this.color,
    required this.value,
    required this.subtitle,
    required this.values,
    required this.timestamps,
    required this.sampleIntervalSeconds,
    required this.onTap,
    this.maxY,
    this.subtitleMaxLines = 1,
  });

  final String title;
  final IconData icon;
  final Color color;
  final String value;
  final String subtitle;
  final List<double> values;
  final List<DateTime> timestamps;
  final double sampleIntervalSeconds;
  final double? maxY;
  final VoidCallback onTap;
  final int subtitleMaxLines;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    return SurfaceCard(
      padding: const EdgeInsets.all(10),
      onTap: onTap,
      semanticLabel: '$title $value，点击查看详情',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 16, color: colors.textSecondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(
                    color: colors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: AnimatedSwitcher(
              duration: AppMotion.standard,
              switchInCurve: AppMotion.curve,
              switchOutCurve: AppMotion.curve,
              child: Text(
                value,
                key: ValueKey<String>(value),
                style: AppTextStyles.mono(
                  size: 24,
                  weight: FontWeight.w700,
                  color: colors.textPrimary,
                  height: 1.05,
                ),
              ),
            ),
          ),
          const SizedBox(height: 1),
          Text(
            subtitle,
            maxLines: subtitleMaxLines,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.mono(
              size: 10.5,
              color: colors.textMuted,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: MetricSparkline(
              values: values,
              timestamps: timestamps,
              color: color,
              maxY: maxY,
              sampleIntervalSeconds: sampleIntervalSeconds,
            ),
          ),
        ],
      ),
    );
  }
}

class _ServicePills extends StatelessWidget {
  const _ServicePills({required this.services});

  static const int _maxRows = 2;

  final List<ServiceStatusView> services;

  @override
  Widget build(BuildContext context) {
    if (services.isEmpty) {
      return const SizedBox.shrink();
    }
    final style = context.latchText.bodySmall?.copyWith(
      fontWeight: FontWeight.w600,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final visible = <ServiceStatusView>[];
        if (!maxWidth.isFinite) {
          visible.addAll(services);
        } else {
          var row = 0;
          var used = 0.0;
          for (final service in services) {
            final label = '${service.name} · ${service.detail}';
            final painter = TextPainter(
              text: TextSpan(text: label, style: style),
              textDirection: TextDirection.ltr,
              maxLines: 1,
            )..layout();
            const overhead = 46.0;
            final pillWidth = painter.width + overhead;
            painter.dispose();
            final needed = used <= 0
                ? pillWidth
                : used + AppSpacing.xs + pillWidth;
            if (used > 0 && needed > maxWidth) {
              row++;
              used = 0;
            }
            if (row >= _maxRows) {
              break;
            }
            visible.add(service);
            used = used <= 0 ? pillWidth : used + AppSpacing.xs + pillWidth;
          }
        }
        return Wrap(
          key: const ValueKey<String>('service-pills-wrap'),
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: <Widget>[
            for (final service in visible) _buildPill(context, service),
          ],
        );
      },
    );
  }

  Widget _buildPill(BuildContext context, ServiceStatusView service) {
    final colors = context.latchColors;
    final (Color color, IconData icon) = switch (service.health) {
      ServiceHealth.healthy => (colors.success, Icons.check_circle_rounded),
      ServiceHealth.warning => (colors.warning, Icons.error_outline_rounded),
      ServiceHealth.critical => (colors.danger, Icons.cancel_rounded),
      ServiceHealth.unknown => (colors.textMuted, Icons.help_outline_rounded),
    };
    return PillBadge(
      label: '${service.name} · ${service.detail}',
      color: color,
      icon: icon,
    );
  }
}

class _MonitorDetailsSheet extends StatefulWidget {
  const _MonitorDetailsSheet({required this.hostId, required this.gateway});

  final String hostId;
  final HostConsoleGateway gateway;

  @override
  State<_MonitorDetailsSheet> createState() => _MonitorDetailsSheetState();
}

class _MonitorDetailsSheetState extends State<_MonitorDetailsSheet> {
  late final Future<MonitorDetailsView> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.gateway.loadMonitorDetails(widget.hostId);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    return FutureBuilder<MonitorDetailsView>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Column(
            children: <Widget>[
              SkeletonBlock(height: 22),
              SizedBox(height: AppSpacing.xs),
              SkeletonBlock(height: 140),
              SizedBox(height: AppSpacing.md),
              SkeletonBlock(height: 22),
              SizedBox(height: AppSpacing.xs),
              SkeletonBlock(height: 110),
            ],
          );
        }
        if (snapshot.hasError) {
          return Text(
            '加载详情失败：${snapshot.error}',
            style: text.bodyMedium?.copyWith(color: colors.danger),
          );
        }
        final details = snapshot.data!;
        final sectionTitleStyle = text.bodySmall?.copyWith(
          color: colors.textSecondary,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Top 进程', style: sectionTitleStyle),
            const SizedBox(height: AppSpacing.xs),
            if (details.processes.isEmpty)
              Text('暂无进程数据', style: text.bodySmall)
            else
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xxs,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceRaised,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: <Widget>[
                    for (
                      var index = 0;
                      index < details.processes.length;
                      index++
                    ) ...<Widget>[
                      if (index > 0) Divider(height: 1, color: colors.hairline),
                      _DetailRow(
                        leading: 'PID ${details.processes[index].pid}',
                        title: details.processes[index].command,
                        trailing:
                            '${details.processes[index].cpuPercent.toStringAsFixed(1)}% CPU · ${details.processes[index].memPercent.toStringAsFixed(1)}% MEM',
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            Text('监听端口', style: sectionTitleStyle),
            const SizedBox(height: AppSpacing.xs),
            if (details.ports.isEmpty)
              Text('暂无监听端口数据', style: text.bodySmall)
            else
              ...details.ports.map(
                (port) => Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceRaised,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    port.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.mono(
                      size: 11.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.leading,
    required this.title,
    required this.trailing,
  });

  final String leading;
  final String title;
  final String trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 68,
            child: Text(
              leading,
              style: AppTextStyles.mono(size: 11, color: colors.textMuted),
            ),
          ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.mono(
                size: 12.5,
                weight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Text(
            trailing,
            style: AppTextStyles.mono(size: 10.5, color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}
