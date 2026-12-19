import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_info.dart';
import '../../../core/platform/app_platform_policy.dart';
import '../../../core/gateway/gateway_providers.dart';
import '../../../core/gateway/host_console_gateway.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../widgets/connection_status_banner.dart';
import '../../../widgets/desktop_shell.dart';
import '../../../widgets/empty_state.dart';
import '../../../widgets/skeleton_block.dart';
import '../../../widgets/surface_card.dart';
import '../models/host_connection.dart';
import '../models/host_health.dart';
import '../models/host_profile.dart';
import '../state/host_controllers.dart';
import '../../settings/presentation/settings_page.dart';
import '../../workspace/presentation/host_workspace_page.dart';
import 'host_card.dart';
import 'host_form_sheet.dart';
import 'tofu_trust_sheet.dart';

class HostsPage extends ConsumerStatefulWidget {
  const HostsPage({super.key});

  @override
  ConsumerState<HostsPage> createState() => _HostsPageState();
}

class _HostsPageState extends ConsumerState<HostsPage> {
  static const int _homeHealthMinIntervalMs = 5000;

  bool _connectingAll = false;
  bool _autoConnectStarted = false;
  final Set<String> _busyHostIds = <String>{};
  final Map<String, StreamSubscription<SystemMetricsView>>
  _healthSubscriptions = <String, StreamSubscription<SystemMetricsView>>{};
  final Map<String, SystemMetricsView> _latestMetrics =
      <String, SystemMetricsView>{};
  bool _healthSyncScheduled = false;
  bool _forceHealthResubscribe = false;
  bool _isCurrentRoute = true;

  @override
  void initState() {
    super.initState();
    unawaited(_maybeAutoConnectOnLaunch());
    _scheduleHealthSync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isCurrent = ModalRoute.isCurrentOf(context) ?? true;
    if (isCurrent != _isCurrentRoute) {
      _isCurrentRoute = isCurrent;
      _scheduleHealthSync();
    }
  }

  @override
  void dispose() {
    for (final subscription in _healthSubscriptions.values) {
      unawaited(subscription.cancel());
    }
    _healthSubscriptions.clear();
    _latestMetrics.clear();
    super.dispose();
  }

  void _scheduleHealthSync() {
    if (_healthSyncScheduled) {
      return;
    }
    _healthSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _healthSyncScheduled = false;
      if (mounted) {
        _syncHealthSubscriptions();
      }
    });
  }

  void _syncHealthSubscriptions() {
    if (!mounted) {
      return;
    }
    if (_forceHealthResubscribe) {
      _forceHealthResubscribe = false;
      for (final subscription in _healthSubscriptions.values) {
        unawaited(subscription.cancel());
      }
      _healthSubscriptions.clear();
      _latestMetrics.clear();
    }
    if (!_isCurrentRoute) {
      for (final subscription in _healthSubscriptions.values) {
        unawaited(subscription.cancel());
      }
      _healthSubscriptions.clear();
      return;
    }
    final hosts = ref.read(hostListProvider).value;
    final runtimes = ref.read(hostConnectionProvider);
    final activeIds = <String>{};
    if (hosts != null) {
      for (final host in hosts) {
        if (runtimes[host.id]?.status.phase == HostConnectionPhase.connected) {
          activeIds.add(host.id);
        }
      }
    }
    final staleIds = _healthSubscriptions.keys
        .where((id) => !activeIds.contains(id))
        .toList(growable: false);
    for (final id in staleIds) {
      unawaited(_healthSubscriptions.remove(id)?.cancel());
      _latestMetrics.remove(id);
    }
    final configuredIntervalMs = ref.read(appSettingsProvider).sampleIntervalMs;
    final intervalMs = configuredIntervalMs < _homeHealthMinIntervalMs
        ? _homeHealthMinIntervalMs
        : configuredIntervalMs;
    final gateway = ref.read(hostConsoleGatewayProvider);
    for (final id in activeIds) {
      if (_healthSubscriptions.containsKey(id)) {
        continue;
      }
      late final StreamSubscription<SystemMetricsView> subscription;
      subscription = gateway.watchMetrics(id, intervalMs: intervalMs).listen(
        (metrics) {
          if (!mounted || !identical(_healthSubscriptions[id], subscription)) {
            return;
          }
          setState(() => _latestMetrics[id] = metrics);
        },
        onError: (Object error, StackTrace stackTrace) {},
        onDone: () {
          if (identical(_healthSubscriptions[id], subscription)) {
            _healthSubscriptions.remove(id);
          }
        },
        cancelOnError: false,
      );
      _healthSubscriptions[id] = subscription;
    }
  }

  Future<void> _maybeAutoConnectOnLaunch() async {
    await ref.read(appSettingsProvider.notifier).loaded;
    if (!mounted || _autoConnectStarted) {
      return;
    }
    if (!ref.read(appSettingsProvider).autoConnect) {
      return;
    }
    List<HostProfile> hosts;
    try {
      hosts = await ref.read(hostListProvider.future);
    } catch (_) {
      return;
    }
    if (!mounted || hosts.isEmpty || _autoConnectStarted) {
      return;
    }
    _autoConnectStarted = true;
    await _connectAll(automatic: true);
  }

  @override
  Widget build(BuildContext context) {
    final hostsAsync = ref.watch(hostListProvider);
    final runtimes = ref.watch(hostConnectionProvider);
    ref.listen<Map<String, HostRuntime>>(
      hostConnectionProvider,
      (_, _) => _scheduleHealthSync(),
    );
    ref.listen<AsyncValue<List<HostProfile>>>(
      hostListProvider,
      (_, _) => _scheduleHealthSync(),
    );
    ref.listen<int>(
      appSettingsProvider.select((settings) => settings.sampleIntervalMs),
      (previous, next) {
        if (previous != next) {
          _forceHealthResubscribe = true;
          _scheduleHealthSync();
        }
      },
    );
    final hosts = hostsAsync.value;
    final reconnecting = _findReconnectingHost(hosts, runtimes);
    final policy = ref.watch(appPlatformPolicyProvider);
    final wide = useWideLayout(context, policy);

    if (wide) {
      return _buildWideScaffold(
        hostsAsync: hostsAsync,
        hosts: hosts,
        runtimes: runtimes,
        reconnecting: reconnecting,
      );
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: AppSpacing.md,
        title: Align(
          alignment: Alignment.centerLeft,
          child: Image.asset(
            AppInfo.iconAsset,
            color: context.latchColors.isDark
                ? context.latchColors.accent
                : null,
            key: const ValueKey<String>('home-app-icon'),
            height: 42,
            width: 42,
            filterQuality: FilterQuality.high,
            semanticLabel: AppInfo.name,
          ),
        ),
        actions: <Widget>[
          _AppBarAction(
            key: const ValueKey<String>('settings-button'),
            tooltip: '设置',
            onPressed: () => _openSettings(),
            icon: const Icon(Icons.settings_outlined, size: 24),
          ),
          const SizedBox(width: AppSpacing.xs),
          _AppBarAction(
            key: const ValueKey<String>('connect-all-hosts-button'),
            tooltip: '连接全部 VPS',
            onPressed: _connectingAll || hosts == null || hosts.isEmpty
                ? null
                : _connectAll,
            icon: _connectingAll
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.link_rounded, size: 24),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: Column(
        children: <Widget>[
          SafeArea(
            bottom: false,
            child: _buildReconnectBanner(reconnecting, horizontal: AppSpacing.md),
          ),
          Expanded(child: _buildBody(hostsAsync, runtimes)),
        ],
      ),
    );
  }

  Widget _buildWideScaffold({
    required AsyncValue<List<HostProfile>> hostsAsync,
    required List<HostProfile>? hosts,
    required Map<String, HostRuntime> runtimes,
    required (HostProfile, int?)? reconnecting,
  }) {
    final colors = context.latchColors;
    final text = context.latchText;
    final total = hosts?.length ?? 0;
    final connected = runtimes.values
        .where(
          (runtime) => runtime.status.phase == HostConnectionPhase.connected,
        )
        .length;
    return DesktopPageScaffold(
      title: '主机',
      subtitle: total == 0
          ? '添加并管理你的 Linux VPS 工作台'
          : '共 $total 台 VPS · 已连接 $connected 台',
      navItems: <DesktopNavItem>[
        const DesktopNavItem(
          id: 'hosts',
          label: '主机',
          icon: Icons.dns_outlined,
          navKey: ValueKey<String>('desktop-nav-hosts'),
        ),
        DesktopNavItem(
          id: 'settings',
          label: '设置',
          icon: Icons.settings_outlined,
          navKey: const ValueKey<String>('settings-button'),
          onTap: _openSettings,
        ),
      ],
      selectedNavId: 'hosts',
      brandIconKey: const ValueKey<String>('home-app-icon'),
      sidebarFooter: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            key: const ValueKey<String>('desktop-connection-summary'),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: colors.surfaceRaised,
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
            child: Row(
              children: <Widget>[
                Icon(Icons.lan_outlined, size: 18, color: colors.accent),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    total == 0 ? '暂无主机' : '$connected / $total 已连接',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'Latch ${AppInfo.version}',
              style: text.bodySmall?.copyWith(color: colors.textMuted),
            ),
          ),
        ],
      ),
      actions: <Widget>[
        FilledButton.icon(
          key: const ValueKey<String>('connect-all-hosts-button'),
          onPressed: _connectingAll || hosts == null || hosts.isEmpty
              ? null
              : _connectAll,
          icon: _connectingAll
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.link_rounded, size: 18),
          label: Text(_connectingAll ? '连接中…' : '连接全部 VPS'),
        ),
      ],
      body: Column(
        children: <Widget>[
          _buildReconnectBanner(reconnecting, horizontal: 28),
          Expanded(child: _buildBody(hostsAsync, runtimes, wide: true)),
        ],
      ),
    );
  }

  Widget _buildReconnectBanner(
    (HostProfile, int?)? reconnecting, {
    required double horizontal,
  }) {
    return AnimatedSwitcher(
      duration: AppMotion.standard,
      switchInCurve: AppMotion.curve,
      switchOutCurve: AppMotion.curve,
      child: reconnecting == null
          ? const SizedBox.shrink(key: ValueKey<String>('no-reconnect-banner'))
          : Padding(
              padding: EdgeInsets.fromLTRB(
                horizontal,
                AppSpacing.xs,
                horizontal,
                0,
              ),
              child: ConnectionStatusBanner(
                key: ValueKey<String>('banner-${reconnecting.$1.id}'),
                hostName: reconnecting.$1.name,
                attempt: reconnecting.$2,
              ),
            ),
    );
  }

  (HostProfile, int?)? _findReconnectingHost(
    List<HostProfile>? hosts,
    Map<String, HostRuntime> runtimes,
  ) {
    if (hosts == null) {
      return null;
    }
    for (final entry in runtimes.entries) {
      if (entry.value.status.phase != HostConnectionPhase.reconnecting) {
        continue;
      }
      final host = hosts.cast<HostProfile?>().firstWhere(
        (candidate) => candidate?.id == entry.key,
        orElse: () => null,
      );
      if (host != null) {
        final attempt = entry.value.status.attempt;
        return (host, attempt > 1 ? attempt : null);
      }
    }
    return null;
  }

  Widget _buildBody(
    AsyncValue<List<HostProfile>> hostsAsync,
    Map<String, HostRuntime> runtimes, {
    bool wide = false,
  }) {
    final emptyPadding = wide ? const EdgeInsets.all(AppSpacing.lg) : EdgeInsets.zero;
    return hostsAsync.when(
      loading: () => Padding(
        padding: emptyPadding,
        child: const SkeletonCardList(),
      ),
      error: (error, _) => Padding(
        padding: emptyPadding,
        child: EmptyState(
          icon: Icons.cloud_off_rounded,
          title: '加载主机失败',
          message: error.toString(),
          actionLabel: '重试',
          onAction: () => ref.invalidate(hostListProvider),
        ),
      ),
      data: (hosts) {
        if (hosts.isEmpty) {
          return Padding(
            padding: emptyPadding,
            child: EmptyState(
              icon: Icons.dns_rounded,
              title: '还没有主机',
              message: ref.watch(appPlatformPolicyProvider).emptyHostsMessage,
              actionLabel: '添加第一台主机',
              actionKey: const ValueKey<String>('empty-add-host'),
              onAction: () => _openForm(),
            ),
          );
        }
        if (wide) {
          return LayoutBuilder(
            builder: (context, constraints) {
              final contentWidth = (constraints.maxWidth - 56)
                  .clamp(0.0, 1320.0)
                  .toDouble();
              final columns = contentWidth >= 940
                  ? 3
                  : contentWidth >= 620
                  ? 2
                  : 1;
              const gap = 16.0;
              final cardWidth = columns == 1
                  ? contentWidth
                  : (contentWidth - gap * (columns - 1)) / columns;
              return SingleChildScrollView(
                key: const ValueKey<String>('hosts-wide-scroll'),
                padding: const EdgeInsets.fromLTRB(28, 4, 28, 32),
                child: Center(
                  child: SizedBox(
                    width: contentWidth,
                    child: Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: <Widget>[
                        for (final host in hosts)
                          SizedBox(
                            width: cardWidth,
                            child: _buildWideHostItem(
                              host: host,
                              runtimes: runtimes,
                              cardWidth: cardWidth,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        }
        return ReorderableListView.builder(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.lg,
          ),
          buildDefaultDragHandles: false,
          onReorderItem: _reorderHosts,
          itemCount: hosts.length,
          itemBuilder: (context, index) {
            final host = hosts[index];
            return Padding(
              key: ValueKey<String>('host-reorder-${host.id}'),
              padding: EdgeInsets.only(
                bottom: index == hosts.length - 1 ? 0 : AppSpacing.sm,
              ),
              child: ReorderableDelayedDragStartListener(
                index: index,
                child: _buildHostCard(host, runtimes),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildHostCard(
    HostProfile host,
    Map<String, HostRuntime> runtimes,
  ) {
    final runtime = runtimes[host.id] ?? const HostRuntime();
    return HostCard(
      host: host,
      runtime: runtime,
      health: HostHealth.fromMetrics(_latestMetrics[host.id]),
      busy: _busyHostIds.contains(host.id),
      onConnect: () => _quickConnect(host, runtime),
      onDisconnect: () =>
          ref.read(hostConnectionProvider.notifier).disconnect(host.id),
      onOpen: () => _openWorkspace(host),
      onEdit: () => _openForm(host: host),
      onDelete: () => _deleteHost(host),
    );
  }

  Widget _buildWideHostItem({
    required HostProfile host,
    required Map<String, HostRuntime> runtimes,
    required double cardWidth,
  }) {
    final colors = context.latchColors;
    final text = context.latchText;
    final card = _buildHostCard(host, runtimes);
    return DragTarget<String>(
      onWillAcceptWithDetails: (details) => details.data != host.id,
      onAcceptWithDetails: (details) =>
          unawaited(_reorderHostById(details.data, host.id)),
      builder: (context, candidates, rejected) {
        final active = candidates.isNotEmpty;
        final child = AnimatedContainer(
          duration: AppMotion.fast,
          curve: AppMotion.curve,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.card),
            boxShadow: active
                ? <BoxShadow>[
                    BoxShadow(
                      color: colors.accent.withValues(
                        alpha: colors.isDark ? 0.34 : 0.22,
                      ),
                      blurRadius: 18,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
          ),
          child: card,
        );
        return LongPressDraggable<String>(
          data: host.id,
          feedback: Material(
            color: Colors.transparent,
            child: SizedBox(
              width: cardWidth,
              child: SurfaceCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                highlighted: true,
                child: Row(
                  children: <Widget>[
                    Icon(Icons.dns_rounded, color: colors.accent, size: 22),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        host.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.35, child: child),
          child: child,
        );
      },
    );
  }

  Future<void> _reorderHostById(String draggedId, String targetId) async {
    final hosts = ref.read(hostListProvider).value ?? const <HostProfile>[];
    final oldIndex = hosts.indexWhere((host) => host.id == draggedId);
    final newIndex = hosts.indexWhere((host) => host.id == targetId);
    if (oldIndex < 0 || newIndex < 0 || oldIndex == newIndex) {
      return;
    }
    await _reorderHosts(oldIndex, newIndex);
  }

  Future<void> _reorderHosts(int oldIndex, int newIndex) async {
    try {
      await ref
          .read(hostListProvider.notifier)
          .reorderHosts(oldIndex, newIndex);
    } catch (error) {
      if (mounted) {
        _showError('保存主机排序失败：$error');
      }
    }
  }

  void _openSettings() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));
  }

  void _openWorkspace(HostProfile host) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => HostWorkspacePage(host: host)),
    );
  }

  Future<void> _connectAll({bool automatic = false}) async {
    final hosts = ref.read(hostListProvider).value ?? const <HostProfile>[];
    if (hosts.isEmpty || _connectingAll || _busyHostIds.isNotEmpty) {
      return;
    }
    setState(() => _connectingAll = true);
    try {
      final result = await ref
          .read(hostConnectionProvider.notifier)
          .connectAll(hosts, confirmHostKey: _confirmHostKey);
      if (!mounted) {
        return;
      }
      if (result.error != null) {
        _showError(result.error!);
        return;
      }
      if (result.attempts.isEmpty) {
        if (!automatic) {
          _showMessage(result.alreadyConnected > 0 ? '所有 VPS 已连接' : '没有可连接的主机');
        }
      } else {
        final buffer = StringBuffer('已连接 ${result.connectedCount} 台');
        if (result.failedCount > 0) {
          buffer.write('，${result.failedCount} 台失败');
        }
        _showMessage(buffer.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _connectingAll = false);
      }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openForm({HostProfile? host}) async {
    if (host != null && _busyHostIds.contains(host.id)) {
      return;
    }
    final submission = await showHostFormSheet(context, host: host);
    if (submission == null || !mounted) {
      return;
    }
    final hostId = submission.profile.id;
    setState(() => _busyHostIds.add(hostId));
    try {
      if (host != null && _connectionChanged(host, submission)) {
        try {
          await ref
              .read(hostConnectionProvider.notifier)
              .disconnect(host.id, requireClosed: true);
        } catch (error) {
          if (mounted) {
            _showError('关闭旧连接失败，未保存修改：$error');
          }
          return;
        }
        if (!mounted) {
          return;
        }
      }
      try {
        await ref
            .read(hostListProvider.notifier)
            .saveHost(
              profile: submission.profile,
              credential: submission.credential,
            );
      } catch (error) {
        if (mounted) {
          _showError('保存主机失败：$error');
        }
      }
    } finally {
      if (mounted) {
        setState(() => _busyHostIds.remove(hostId));
      }
    }
  }

  Future<void> _deleteHost(HostProfile host) async {
    if (_busyHostIds.contains(host.id)) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除主机'),
        content: Text('将同时删除 ${host.name} 的已保存凭证与已知指纹，此操作不可撤销。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            key: const ValueKey<String>('confirm-delete-host'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              '删除',
              style: TextStyle(color: context.latchColors.danger),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busyHostIds.contains(host.id)) {
      return;
    }
    setState(() => _busyHostIds.add(host.id));
    try {
      await ref.read(hostConnectionProvider.notifier).removeHost(host.id);
      await ref.read(hostListProvider.notifier).deleteHost(host.id);
    } catch (error) {
      if (mounted) {
        _showError('删除主机失败：$error');
      }
    } finally {
      if (mounted) {
        setState(() => _busyHostIds.remove(host.id));
      }
    }
  }

  Future<void> _quickConnect(HostProfile host, HostRuntime runtime) async {
    if (_busyHostIds.contains(host.id)) {
      return;
    }
    final controller = ref.read(hostConnectionProvider.notifier);
    if (runtime.status.phase == HostConnectionPhase.connected) {
      await controller.disconnect(host.id);
      return;
    }
    if (runtime.status.isBusy) {
      return;
    }
    final result = await controller.connect(
      host,
      confirmHostKey: _confirmHostKey,
    );
    if (!mounted) {
      return;
    }
    if (!result.isConnected) {
      _showError(result.error ?? result.status.reason ?? '连接失败');
    }
  }

  bool _connectionChanged(HostProfile original, HostFormSubmission submission) {
    final updated = submission.profile;
    return original.host != updated.host ||
        original.port != updated.port ||
        original.username != updated.username ||
        submission.credential != null;
  }

  Future<bool> _confirmHostKey(HostProfile host, String fingerprint) async {
    if (!mounted) {
      return false;
    }
    final trusted = await showTofuTrustSheet(
      context,
      host: host,
      fingerprint: fingerprint,
    );
    return mounted && trusted == true;
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _AppBarAction extends StatelessWidget {
  const _AppBarAction({
    super.key,
    required this.tooltip,
    required this.onPressed,
    required this.icon,
  });

  final String tooltip;
  final VoidCallback? onPressed;
  final Widget icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        foregroundColor: colors.accent,
        disabledForegroundColor: colors.textMuted,
        minimumSize: const Size(40, 40),
        padding: EdgeInsets.zero,
      ),
      icon: icon,
    );
  }
}
