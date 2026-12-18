import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/settings/app_settings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../widgets/pill_badge.dart';
import '../../../widgets/status_pulse_dot.dart';
import '../../../widgets/surface_card.dart';
import '../data/host_geo_lookup.dart';
import '../models/host_connection.dart';
import '../models/host_health.dart';
import '../models/host_profile.dart';

class HostCard extends ConsumerWidget {
  const HostCard({
    super.key,
    required this.host,
    required this.runtime,
    required this.onConnect,
    required this.onDisconnect,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
    this.busy = false,
    this.health = const HostHealth(),
  });

  final HostProfile host;
  final HostRuntime runtime;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final bool busy;
  final HostHealth health;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.latchColors;
    final text = context.latchText;
    final showHostRegion = ref.watch(
      appSettingsProvider.select((settings) => settings.showHostRegion),
    );
    final geo = showHostRegion
        ? ref.watch(hostGeoProvider(host.host)).value
        : null;
    final flagEmoji = geo?.flagEmoji ?? '';
    final status = runtime.status;
    final (tone, label, pulse) = _statusVisual(status, colors);
    final isBusy = busy || status.isBusy;
    final connected = status.phase == HostConnectionPhase.connected;
    final canOpen = connected && !isBusy;
    final (healthColor, healthLabel, healthIcon) = _healthVisual(
      connected,
      health,
      colors,
    );

    return SurfaceCard(
      key: ValueKey<String>('host-card-${host.id}'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.md,
      ),
      onTap: canOpen ? onOpen : null,
      semanticLabel: canOpen ? '${host.name}，点击进入控制台' : host.name,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: flagEmoji.isNotEmpty
                      ? Text(
                          flagEmoji,
                          key: ValueKey<String>('host-flag-${host.id}'),
                          style: const TextStyle(fontSize: 28, height: 1),
                          semanticsLabel: geo?.country,
                        )
                      : Icon(
                          Icons.dns_rounded,
                          color: colors.accent,
                          size: 25,
                        ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      host.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: <Widget>[
                        StatusPulseDot(
                          color: tone,
                          active: pulse,
                          size: 8,
                          semanticLabel: label,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Flexible(
                          child: Text(
                            label,
                            key: ValueKey<String>('host-status-${host.id}'),
                            style: text.bodySmall?.copyWith(color: tone),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                key: ValueKey<String>('host-menu-${host.id}'),
                enabled: !busy,
                tooltip: '主机操作',
                color: colors.floatingSurface,
                elevation: 0,
                shadowColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                padding: EdgeInsets.zero,
                iconSize: 18,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  foregroundColor: colors.textSecondary,
                  minimumSize: const Size(32, 32),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: colors.hairline),
                ),
                onSelected: (value) {
                  if (value == 'edit') {
                    onEdit();
                  } else if (value == 'disconnect') {
                    onDisconnect();
                  } else if (value == 'delete') {
                    onDelete();
                  }
                },
                itemBuilder: (context) => <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(
                    value: 'edit',
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.edit_outlined,
                          size: 18,
                          color: colors.textSecondary,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Text(
                          '编辑主机',
                          style: TextStyle(color: colors.textPrimary),
                        ),
                      ],
                    ),
                  ),
                  if (connected)
                    PopupMenuItem<String>(
                      key: ValueKey<String>('host-menu-disconnect-${host.id}'),
                      value: 'disconnect',
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Icons.link_off_rounded,
                            size: 18,
                            color: colors.textPrimary,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Text(
                            '断开连接',
                            style: TextStyle(color: colors.textPrimary),
                          ),
                        ],
                      ),
                    ),
                  PopupMenuItem<String>(
                    value: 'delete',
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: colors.danger,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Text('删除主机', style: TextStyle(color: colors.danger)),
                      ],
                    ),
                  ),
                ],
                icon: Icon(
                  Icons.more_horiz_rounded,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
          if (status.phase == HostConnectionPhase.failed &&
              status.reason != null) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: colors.danger.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                status.reason!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall?.copyWith(color: colors.danger),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              PillBadge(
                label: host.osTag,
                color: colors.info,
                icon: Icons.memory_rounded,
              ),
              PillBadge(
                key: ValueKey<String>('host-latency-${host.id}'),
                label: runtime.latencyMs == null
                    ? '-- ms'
                    : '${runtime.latencyMs} ms',
                color: hostLatencyColor(runtime.latencyMs, colors),
                icon: Icons.speed_rounded,
                monospace: true,
              ),
            ],
          ),
          if (isBusy) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: null,
                icon: SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: colors.textMuted,
                  ),
                ),
                label: Text(
                  status.phase == HostConnectionPhase.reconnecting
                      ? '正在恢复连接'
                      : '正在连接',
                ),
              ),
            ),
          ] else if (!connected) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: ValueKey<String>('host-connect-${host.id}'),
                onPressed: onConnect,
                icon: const Icon(Icons.bolt_rounded, size: 18),
                label: const Text('快捷连接'),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: PillBadge(
              key: ValueKey<String>('host-health-${host.id}'),
              label: healthLabel,
              color: healthColor,
              icon: healthIcon,
            ),
          ),
        ],
      ),
    );
  }

  (Color, String, IconData) _healthVisual(
    bool connected,
    HostHealth health,
    LatchColors colors,
  ) {
    if (!connected) {
      return (colors.textMuted, '状态未知', Icons.help_outline_rounded);
    }
    if (!health.hasMetrics) {
      return (colors.textMuted, '检测中', Icons.hourglass_empty_rounded);
    }
    if (health.abnormal) {
      return (colors.danger, '状态异常', Icons.error_outline_rounded);
    }
    return (colors.success, '运行正常', Icons.check_circle_outline_rounded);
  }

  (Color, String, bool) _statusVisual(
    HostConnectionStatus status,
    LatchColors colors,
  ) {
    return switch (status.phase) {
      HostConnectionPhase.disconnected => (colors.textMuted, '未连接', false),
      HostConnectionPhase.connecting => (colors.warning, '连接中', true),
      HostConnectionPhase.connected => (colors.success, '在线', true),
      HostConnectionPhase.reconnecting => (
        colors.warning,
        '恢复中 #${status.attempt}',
        true,
      ),
      HostConnectionPhase.failed => (colors.danger, '连接失败', false),
    };
  }
}

Color hostLatencyColor(int? latencyMs, LatchColors colors) {
  if (latencyMs == null) {
    return colors.textSecondary;
  }
  if (latencyMs > 5000) {
    return colors.warning;
  }
  if (latencyMs > 2500) {
    return colors.textSecondary;
  }
  return colors.success;
}
