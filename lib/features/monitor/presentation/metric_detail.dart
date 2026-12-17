part of 'monitor_page.dart';

class _MonitorDetailsSheet extends StatefulWidget {
  const _MonitorDetailsSheet({
    required this.metric,
    required this.interval,
    required this.history,
    required this.gateway,
    required this.hostId,
  });

  final _Metric metric;
  final double interval;
  final ValueNotifier<List<SystemMetricsView>> history;
  final HostConsoleGateway gateway;
  final String hostId;

  @override
  State<_MonitorDetailsSheet> createState() => _MonitorDetailsSheetState();
}

class _MonitorDetailsSheetState extends State<_MonitorDetailsSheet> {
  late final _details = widget.gateway.loadMonitorDetails(widget.hostId);

  @override
  Widget build(BuildContext context) {
    final metric = widget.metric;
    final text = context.latchText;
    final colors = context.latchColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        const SizedBox(height: 20),
        ValueListenableBuilder(
          valueListenable: widget.history,
          builder: (context, samples, _) {
            final latest = samples.lastOrNull;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(metric.label, style: text.titleMedium),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _Reading(
                        metric,
                        latest,
                        color: metric.color(colors),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  latest == null ? '等待采样' : metric.description(latest),
                  style: text.bodyMedium,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 134,
                  child: _Trend(
                    metric,
                    samples,
                    widget.interval,
                    expanded: true,
                  ),
                ),
                if (latest != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (samples.length > 1)
                        Text(
                          _clock(samples.first.timestamp),
                          style: text.bodySmall,
                        )
                      else
                        const Spacer(),
                      Text(_clock(latest.timestamp), style: text.bodySmall),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        FutureBuilder<MonitorDetailsView>(
          future: _details,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Text(
                '加载详情失败：${snapshot.error}',
                style: text.bodyMedium?.copyWith(color: colors.danger),
              );
            }
            if (!snapshot.hasData) return const SkeletonBlock(height: 110);
            final data = snapshot.requireData;
            final portsFirst =
                metric == _Metric.network || metric == _Metric.disk;
            final sortedProcesses = [...data.processes];
            if (metric == _Metric.memory) {
              sortedProcesses.sort(
                (a, b) => b.memPercent.compareTo(a.memPercent),
              );
            } else {
              sortedProcesses.sort(
                (a, b) => b.cpuPercent.compareTo(a.cpuPercent),
              );
            }
            final processes = sortedProcesses.take(6).toList(growable: false);
            final processList = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _ProcessRow(),
                if (processes.isEmpty) Text('暂无进程数据', style: text.bodySmall),
                for (final process in processes) _ProcessRow(process: process),
              ],
            );
            final ports = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('监听端口', style: text.titleSmall),
                const SizedBox(height: 8),
                if (data.ports.isEmpty) Text('暂无监听端口数据', style: text.bodySmall),
                for (final port in data.ports)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: SelectableText(
                      port.label,
                      style: AppTextStyles.mono(
                        size: 12,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
              ],
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (portsFirst) ports else processList,
                const SizedBox(height: 20),
                if (portsFirst) processList else ports,
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ProcessRow extends StatelessWidget {
  const _ProcessRow({this.process});
  final ProcessInfoView? process;

  @override
  Widget build(BuildContext context) {
    final p = process;
    final text = context.latchText;
    final style = p == null
        ? text.bodySmall
        : text.bodyMedium?.copyWith(
            color: context.latchColors.textPrimary,
            fontFeatures: AppTextStyles.tabular,
          );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: p == null
                ? Text('Top 进程', style: style)
                : Tooltip(
                    message: '${p.command} · PID ${p.pid}',
                    child: Text(
                      p.command,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
                  ),
          ),
          for (final label in [
            p == null ? '内存' : '${p.memPercent.toStringAsFixed(1)}%',
            p == null ? 'CPU' : '${p.cpuPercent.toStringAsFixed(1)}%',
          ])
            Expanded(
              child: Text(label, textAlign: TextAlign.end, style: style),
            ),
        ],
      ),
    );
  }
}
