import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/settings/app_settings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../widgets/liquid_glass.dart';
import '../../../widgets/pill_badge.dart';
import '../../../widgets/status_pulse_dot.dart';
import '../models/host_connection.dart';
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
  });

  final HostProfile host;
  final HostRuntime runtime;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.latchColors;
    final text = context.latchText;
    final liquidGlass = ref.watch(
      appSettingsProvider.select((settings) => settings.liquidGlass),
    );
    final status = runtime.status;
    final (tone, label, pulse) = _statusVisual(status, colors);
    final busy = status.isBusy;
    final connected = status.phase == HostConnectionPhase.connected;

    return Semantics(
      container: true,
      child: LiquidGlass(
        key: ValueKey<String>('host-card-${host.id}'),
        enabled: liquidGlass,
        borderRadius: BorderRadius.circular(AppRadii.card),
        shadow: AppShadows.card(context),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          AppSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: colors.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.dns_rounded,
                    color: colors.accent,
                    size: 23,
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
                  tooltip: '主机操作',
                  color: colors.floatingSurface,
                  padding: EdgeInsets.zero,
                  iconSize: 18,
                  style: IconButton.styleFrom(
                    backgroundColor: colors.surfaceRaised,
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
                  label: runtime.latencyMs == null
                      ? '-- ms'
                      : '${runtime.latencyMs} ms',
                  color: colors.textSecondary,
                  icon: Icons.speed_rounded,
                  monospace: true,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: busy
                  ? OutlinedButton.icon(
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
                    )
                  : connected
                  ? Row(
                      children: <Widget>[
                        Expanded(
                          child: FilledButton.icon(
                            key: ValueKey<String>('host-open-${host.id}'),
                            onPressed: onOpen,
                            icon: const Icon(
                              Icons.dashboard_customize_outlined,
                              size: 18,
                            ),
                            label: const Text('进入控制台'),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: OutlinedButton.icon(
                            key: ValueKey<String>('host-disconnect-${host.id}'),
                            onPressed: onDisconnect,
                            icon: const Icon(Icons.link_off_rounded, size: 18),
                            label: const Text('断开连接'),
                          ),
                        ),
                      ],
                    )
                  : FilledButton.icon(
                      key: ValueKey<String>('host-connect-${host.id}'),
                      onPressed: onConnect,
                      icon: const Icon(Icons.bolt_rounded, size: 18),
                      label: const Text('快捷连接'),
                    ),
            ),
          ],
        ),
      ),
    );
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
