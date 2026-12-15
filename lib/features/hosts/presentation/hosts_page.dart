import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../../../widgets/connection_status_banner.dart';
import '../../../widgets/empty_state.dart';
import '../../../widgets/skeleton_block.dart';
import '../models/host_connection.dart';
import '../models/host_profile.dart';
import '../state/host_controllers.dart';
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
  @override
  Widget build(BuildContext context) {
    final hostsAsync = ref.watch(hostListProvider);
    final runtimes = ref.watch(hostConnectionProvider);
    final colors = context.latchColors;
    final hosts = hostsAsync.value;
    final reconnecting = _findReconnectingHost(hosts, runtimes);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: AppSpacing.md,
        title: Row(
          children: <Widget>[
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: colors.accentSoft,
                borderRadius: BorderRadius.circular(AppRadii.control),
                border: Border.all(
                  color: colors.accent.withValues(alpha: 0.25),
                ),
              ),
              child: Icon(
                Icons.terminal_rounded,
                size: 20,
                color: colors.accent,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Latch', style: context.latchText.titleLarge),
                  Text(
                    '主机 · VPS 运维与 CLI Agent 控制台',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.latchText.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('theme-toggle-button'),
            tooltip: '切换浅色 / 深色主题',
            onPressed: () => ref.read(themeModeProvider.notifier).toggle(),
            icon: Icon(
              Theme.of(context).brightness == Brightness.dark
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey<String>('add-host-button'),
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('添加主机'),
      ),
      body: Stack(
        children: <Widget>[
          Positioned.fill(child: _buildBody(hostsAsync, runtimes)),
          Positioned(
            top: AppSpacing.xs,
            left: AppSpacing.md,
            right: AppSpacing.md,
            child: SafeArea(
              bottom: false,
              child: AnimatedSwitcher(
                duration: AppMotion.standard,
                switchInCurve: AppMotion.curve,
                switchOutCurve: AppMotion.curve,
                child: reconnecting == null
                    ? const SizedBox.shrink(
                        key: ValueKey<String>('no-reconnect-banner'),
                      )
                    : ConnectionStatusBanner(
                        key: ValueKey<String>(
                          'banner-${reconnecting.$1.id}',
                        ),
                        hostName: reconnecting.$1.name,
                        attempt: reconnecting.$2,
                      ),
              ),
            ),
          ),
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
            final runtime =
                runtimes[host.id] ?? const HostRuntime();
            return HostCard(
              host: host,
              runtime: runtime,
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

  void _openWorkspace(HostProfile host) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HostWorkspacePage(host: host),
      ),
    );
  }

  Future<void> _openForm({HostProfile? host}) async {
    final submission = await AppBottomSheet.show<HostFormSubmission>(
      context: context,
      title: host == null ? '添加主机' : '编辑主机',
      subtitle: '配置 SSH 连接与安全凭证',
      child: HostFormSheet(initialHost: host),
    );
    if (submission == null || !mounted) {
      return;
    }
    try {
      await ref.read(hostListProvider.notifier).saveHost(
            profile: submission.profile,
            credential: submission.credential,
          );
    } catch (error) {
      if (mounted) {
        _showError('保存主机失败：$error');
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
    await ref.read(hostConnectionProvider.notifier).disconnect(host.id);
    await ref.read(hostListProvider.notifier).deleteHost(host.id);
  }

  Future<void> _quickConnect(HostProfile host, HostRuntime runtime) async {
    final controller = ref.read(hostConnectionProvider.notifier);
    if (runtime.status.phase == HostConnectionPhase.connected) {
      await controller.disconnect(host.id);
      return;
    }
    if (runtime.status.isBusy) {
      return;
    }
    final result = await controller.connect(host);
    if (!mounted) {
      return;
    }
    if (result.isConnected) {
      final fingerprint = result.fingerprint;
      if (host.knownFingerprint == null &&
          fingerprint != null &&
          fingerprint.isNotEmpty) {
        final trusted = await showTofuTrustSheet(
          context,
          host: host,
          fingerprint: fingerprint,
        );
        if (!mounted) {
          return;
        }
        if (trusted == true) {
          await ref
              .read(hostListProvider.notifier)
              .trustFingerprint(host.id, fingerprint);
        } else {
          await ref.read(hostConnectionProvider.notifier).disconnect(host.id);
        }
      }
    } else {
      _showError(result.error ?? result.status.reason ?? '连接失败');
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}
