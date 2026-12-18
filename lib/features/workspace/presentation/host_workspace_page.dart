import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/settings/app_settings.dart';
import '../../../core/theme/app_tokens.dart';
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
              '${widget.host.username}@${widget.host.port == 22 ? widget.host.host : widget.host.endpoint}',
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
      body: IndexedStack(
        index: _index,
        children: <Widget>[
          MonitorPage(host: widget.host, isActive: true),
          CommandDeckPage(host: widget.host, onHandoffToAgent: _handoffToAgent),
          AgentConsolePage(host: widget.host, draftNotifier: _agentDraft),
        ],
      ),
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
