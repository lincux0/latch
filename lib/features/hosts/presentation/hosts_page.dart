import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_info.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/connection_status_banner.dart';
import '../../../widgets/empty_state.dart';
import '../../../widgets/skeleton_block.dart';
import '../models/host_connection.dart';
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
  bool _connectingAll = false;
  bool _autoConnectStarted = false;
  final Set<String> _busyHostIds = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(_maybeAutoConnectOnLaunch());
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
    final hosts = hostsAsync.value;
    final reconnecting = _findReconnectingHost(hosts, runtimes);
    final canAddHost =
        hostsAsync is AsyncData<List<HostProfile>> &&
        hostsAsync.value.isNotEmpty;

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
            height: 34,
            width: 34,
            filterQuality: FilterQuality.high,
            semanticLabel: AppInfo.name,
          ),
        ),
        actions: <Widget>[
          _AppBarAction(
            key: const ValueKey<String>('settings-button'),
            tooltip: '设置',
            onPressed: () => _openSettings(),
            icon: const Icon(Icons.settings_outlined, size: 20),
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
                : const Icon(Icons.hub_rounded, size: 20),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      floatingActionButton: canAddHost
          ? FloatingActionButton.extended(
              key: const ValueKey<String>('add-host-button'),
              onPressed: () => _openForm(),
              icon: const Icon(Icons.add_rounded),
              label: const Text('添加主机'),
            )
          : null,
      body: Column(
        children: <Widget>[
          SafeArea(
            bottom: false,
            child: AnimatedSwitcher(
              duration: AppMotion.standard,
              switchInCurve: AppMotion.curve,
              switchOutCurve: AppMotion.curve,
              child: reconnecting == null
                  ? const SizedBox.shrink(
                      key: ValueKey<String>('no-reconnect-banner'),
                    )
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.xs,
                        AppSpacing.md,
                        0,
                      ),
                      child: ConnectionStatusBanner(
                        key: ValueKey<String>('banner-${reconnecting.$1.id}'),
                        hostName: reconnecting.$1.name,
                        attempt: reconnecting.$2,
                      ),
                    ),
            ),
          ),
          Expanded(child: _buildBody(hostsAsync, runtimes)),
        ],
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
    Map<String, HostRuntime> runtimes,
  ) {
    return hostsAsync.when(
      loading: () => const SkeletonCardList(),
      error: (error, _) => EmptyState(
        icon: Icons.cloud_off_rounded,
        title: '加载主机失败',
        message: error.toString(),
        actionLabel: '重试',
        onAction: () => ref.invalidate(hostListProvider),
      ),
      data: (hosts) {
        if (hosts.isEmpty) {
          return EmptyState(
            icon: Icons.dns_rounded,
            title: '还没有主机',
            message: '添加一台 VPS，凭证只保存在系统安全存储中，连接时再验证生物识别。',
            actionLabel: '添加第一台主机',
            actionKey: const ValueKey<String>('empty-add-host'),
            onAction: () => _openForm(),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
            104,
          ),
          itemCount: hosts.length,
          separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
          itemBuilder: (context, index) {
            final host = hosts[index];
            final runtime = runtimes[host.id] ?? const HostRuntime();
            return HostCard(
              host: host,
              runtime: runtime,
              busy: _busyHostIds.contains(host.id),
              onConnect: () => _quickConnect(host, runtime),
              onDisconnect: () =>
                  ref.read(hostConnectionProvider.notifier).disconnect(host.id),
              onOpen: () => _openWorkspace(host),
              onEdit: () => _openForm(host: host),
              onDelete: () => _deleteHost(host),
            );
          },
        );
      },
    );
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
    final submission = await AppBottomSheet.show<HostFormSubmission>(
      context: context,
      title: host == null ? '添加主机' : '编辑主机',
      subtitle: '配置 SSH 连接与安全凭证',
      child: HostFormSheet(initialHost: host),
    );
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
    if (confirmed != true || !mounted) {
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
        backgroundColor: colors.accent.withValues(alpha: 0.10),
        foregroundColor: colors.accent,
        disabledBackgroundColor: colors.surfaceRaised.withValues(alpha: 0.5),
        minimumSize: const Size(40, 40),
        padding: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
      ),
      icon: icon,
    );
  }
}
