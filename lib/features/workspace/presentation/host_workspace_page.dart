import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/app_platform_policy.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../widgets/desktop_shell.dart';
import '../../../widgets/liquid_glass.dart';
import '../../../widgets/status_pulse_dot.dart';
import '../../agent_console/presentation/agent_console_page.dart';
import '../../command_deck/presentation/command_deck_page.dart';
import '../../hosts/models/host_connection.dart';
import '../../hosts/models/host_profile.dart';
import '../../hosts/state/host_controllers.dart';
import '../../monitor/presentation/monitor_page.dart';

class HostWorkspacePage extends ConsumerStatefulWidget {
  const HostWorkspacePage({super.key, required this.host});

  final HostProfile host;

  @override
  ConsumerState<HostWorkspacePage> createState() => _HostWorkspacePageState();
}

class _HostWorkspacePageState extends ConsumerState<HostWorkspacePage> {
  int _index = 0;
  final GlobalKey _contentKey = GlobalKey();
  final ValueNotifier<String?> _agentDraft = ValueNotifier<String?>(null);

  @override
  void dispose() {
    _agentDraft.dispose();
    super.dispose();
  }

  void _handoffToAgent(String context) {
    _agentDraft.value = context;
    setState(() => _index = 2);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    final liquidGlass = ref.watch(
      appSettingsProvider.select((settings) => settings.liquidGlass),
    );
    final runtime = ref.watch(hostConnectionProvider)[widget.host.id];
    final phase = runtime?.status.phase ?? HostConnectionPhase.disconnected;
    final online = phase == HostConnectionPhase.connected;
    final statusLabel = switch (phase) {
      HostConnectionPhase.connected => '已连接',
      HostConnectionPhase.connecting => '连接中',
      HostConnectionPhase.reconnecting => '恢复中',
      HostConnectionPhase.failed => '连接失败',
      HostConnectionPhase.disconnected => '未连接',
    };
    final endpoint = '${widget.host.username}@'
        '${widget.host.port == 22 ? widget.host.host : widget.host.endpoint}';
    final content = IndexedStack(
      key: _contentKey,
      index: _index,
      children: <Widget>[
        MonitorPage(host: widget.host, isActive: true),
        CommandDeckPage(host: widget.host, onHandoffToAgent: _handoffToAgent),
        AgentConsolePage(host: widget.host, draftNotifier: _agentDraft),
      ],
    );
    final policy = ref.watch(appPlatformPolicyProvider);
    if (useWideLayout(context, policy)) {
      return _buildWideLayout(
        context,
        colors: colors,
        text: text,
        content: content,
        endpoint: endpoint,
        online: online,
        statusLabel: statusLabel,
      );
    }

    return Scaffold(
      extendBody: true,
      appBar: AppBar(
        toolbarHeight:
            64 +
            (MediaQuery.textScalerOf(context).scale(20) - 20).clamp(0, 32) * 2,
        titleSpacing: Navigator.canPop(context) ? 0 : AppSpacing.md,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              widget.host.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.titleLarge?.copyWith(fontSize: 20),
            ),
            Text(
              endpoint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodySmall?.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.md),
            child: Center(
              child: Tooltip(
                message: statusLabel,
                child: Container(
                  key: const ValueKey<String>('workspace-connection-status'),
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: (online ? colors.success : colors.textMuted)
                        .withValues(alpha: 0.11),
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                  child: StatusPulseDot(
                    color: online ? colors.success : colors.textMuted,
                    active: online,
                    size: 7,
                    semanticLabel: statusLabel,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: content,
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, 0),
        child: Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          child: LiquidGlass(
            key: const ValueKey<String>('workspace-navigation-glass'),
            enabled: liquidGlass,
            borderRadius: BorderRadius.circular(AppRadii.pill),
            color: colors.floatingSurface,
            shadow: AppShadows.floating(context),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AnimatedAlign(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : AppMotion.standard,
                      curve: AppMotion.curve,
                      alignment: AlignmentDirectional(_index - 1.0, 0),
                      child: FractionallySizedBox(
                        key: const ValueKey<String>(
                          'workspace-navigation-indicator',
                        ),
                        widthFactor: 1 / 3,
                        heightFactor: 1,
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: StadiumBorder(
                              side: BorderSide(
                                color: colors.accent.withValues(alpha: 0.42),
                              ),
                            ),
                            color: colors.accentSoft,
                            shadows: <BoxShadow>[
                              BoxShadow(
                                color: colors.accent.withValues(
                                  alpha: colors.isDark ? 0.26 : 0.20,
                                ),
                                blurRadius: 14,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  NavigationBar(
                    selectedIndex: _index,
                    onDestinationSelected: (index) =>
                        setState(() => _index = index),
                    height: 56,
                    labelPadding: const EdgeInsets.only(top: 1, bottom: 5),
                    elevation: 0,
                    overlayColor: const WidgetStatePropertyAll<Color>(
                      Colors.transparent,
                    ),
                    backgroundColor: Colors.transparent,
                    destinations: const <NavigationDestination>[
                      NavigationDestination(
                        key: ValueKey<String>('workspace-tab-monitor'),
                        icon: _PulseIcon(),
                        label: '监控',
                      ),
                      NavigationDestination(
                        key: ValueKey<String>('workspace-tab-command'),
                        icon: Icon(Icons.terminal_outlined),
                        label: '命令台',
                      ),
                      NavigationDestination(
                        key: ValueKey<String>('workspace-tab-agent'),
                        icon: Stack(
                          alignment: Alignment.center,
                          children: [
                            Icon(Icons.chat_bubble_outline_rounded),
                            Padding(
                              padding: EdgeInsets.only(bottom: 3),
                              child: Icon(Icons.more_horiz_rounded, size: 14),
                            ),
                          ],
                        ),
                        label: 'Agent',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWideLayout(
    BuildContext context, {
    required LatchColors colors,
    required TextTheme? text,
    required Widget content,
    required String endpoint,
    required bool online,
    required String statusLabel,
  }) {
    final statusColor = online ? colors.success : colors.textMuted;
    final items = <DesktopNavItem>[
      DesktopNavItem(
        id: 'monitor',
        label: '监控',
        icon: Icons.monitor_heart_outlined,
        navKey: const ValueKey<String>('workspace-tab-monitor'),
        onTap: () => setState(() => _index = 0),
      ),
      DesktopNavItem(
        id: 'command',
        label: '命令台',
        icon: Icons.terminal_outlined,
        navKey: const ValueKey<String>('workspace-tab-command'),
        onTap: () => setState(() => _index = 1),
      ),
      DesktopNavItem(
        id: 'agent',
        label: 'Agent',
        icon: Icons.chat_bubble_outline_rounded,
        navKey: const ValueKey<String>('workspace-tab-agent'),
        onTap: () => setState(() => _index = 2),
      ),
    ];
    final selectedId = switch (_index) {
      0 => 'monitor',
      1 => 'command',
      _ => 'agent',
    };
    return Scaffold(
      body: Row(
        children: <Widget>[
          DesktopSidebar(
            items: items,
            selectedId: selectedId,
            brandIconKey: const ValueKey<String>(
              'desktop-workspace-brand-icon',
            ),
            onBrandTap: () => Navigator.of(context).maybePop(),
            header: Container(
              key: const ValueKey<String>('workspace-desktop-host-summary'),
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: colors.surfaceRaised,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(Icons.dns_rounded, size: 19, color: colors.accent),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          widget.host.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text?.titleMedium?.copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    endpoint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.mono(
                      size: 11.5,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: <Widget>[
                      StatusPulseDot(
                        color: statusColor,
                        active: online,
                        size: 8,
                        semanticLabel: statusLabel,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Text(
                        statusLabel,
                        style: text?.bodySmall?.copyWith(
                          color: statusColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            footer: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey<String>('workspace-back-hosts'),
                onPressed: () => Navigator.of(context).maybePop(),
                style: TextButton.styleFrom(
                  foregroundColor: colors.textSecondary,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: const Text('返回主机列表'),
              ),
            ),
          ),
          Expanded(
            child: SafeArea(
              left: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(28, 18, 28, 10),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                widget.host.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text?.titleLarge?.copyWith(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.4,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                endpoint,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text?.bodySmall?.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Tooltip(
                          message: statusLabel,
                          child: Container(
                            key: const ValueKey<String>(
                              'workspace-connection-status',
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.11),
                              borderRadius: BorderRadius.circular(AppRadii.pill),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                StatusPulseDot(
                                  color: statusColor,
                                  active: online,
                                  size: 7,
                                  semanticLabel: statusLabel,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  statusLabel,
                                  style: text?.bodySmall?.copyWith(
                                    color: statusColor,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(child: content),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PulseIcon extends StatelessWidget {
  const _PulseIcon();

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    return CustomPaint(
      size: Size.square(theme.size ?? 24),
      painter: _PulsePainter(theme.color ?? context.latchColors.textSecondary),
    );
  }
}

class _PulsePainter extends CustomPainter {
  const _PulsePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final path = Path()
      ..moveTo(1, 12)
      ..lineTo(6, 12)
      ..lineTo(9, 3)
      ..lineTo(14, 21)
      ..lineTo(17, 12)
      ..lineTo(23, 12);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_PulsePainter oldDelegate) => color != oldDelegate.color;
}
