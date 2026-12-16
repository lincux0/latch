import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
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
    final runtime = ref.watch(hostConnectionProvider)[widget.host.id];
    final phase = runtime?.status.phase ?? HostConnectionPhase.disconnected;
    final online = phase == HostConnectionPhase.connected;
    final statusLabel = switch (phase) {
      HostConnectionPhase.connected => '在线',
      HostConnectionPhase.connecting => '连接中',
      HostConnectionPhase.reconnecting => '恢复中',
      HostConnectionPhase.failed => '连接失败',
      HostConnectionPhase.disconnected => '未连接',
    };

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              widget.host.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.titleMedium,
            ),
            Text(
              widget.host.endpoint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.mono(
                size: 11,
                color: colors.textMuted,
              ),
            ),
          ],
        ),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.md),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: (online ? colors.success : colors.textMuted)
                      .withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    StatusPulseDot(
                      color: online ? colors.success : colors.textMuted,
                      active: online,
                      size: 7,
                      semanticLabel: statusLabel,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      statusLabel,
                      style: text.bodySmall?.copyWith(
                        color: online ? colors.success : colors.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: IndexedStack(
        index: _index,
        children: <Widget>[
          MonitorPage(host: widget.host, isActive: _index == 0),
          CommandDeckPage(
            host: widget.host,
            onHandoffToAgent: _handoffToAgent,
          ),
          AgentConsolePage(
            host: widget.host,
            draftNotifier: _agentDraft,
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.xs,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AppRadii.sheet),
            boxShadow: AppShadows.floating(context),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadii.sheet),
            child: NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: (index) =>
                  setState(() => _index = index),
              height: 64,
              elevation: 0,
              backgroundColor: Colors.transparent,
              destinations: const <NavigationDestination>[
                NavigationDestination(
                  key: ValueKey<String>('workspace-tab-monitor'),
                  icon: Icon(Icons.monitor_heart_outlined),
                  selectedIcon: Icon(Icons.monitor_heart_rounded),
                  label: '监控',
                ),
                NavigationDestination(
                  key: ValueKey<String>('workspace-tab-command'),
                  icon: Icon(Icons.terminal_outlined),
                  selectedIcon: Icon(Icons.terminal_rounded),
                  label: '命令台',
                ),
                NavigationDestination(
                  key: ValueKey<String>('workspace-tab-agent'),
                  icon: Icon(Icons.smart_toy_outlined),
                  selectedIcon: Icon(Icons.smart_toy_rounded),
                  label: 'Agent',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
