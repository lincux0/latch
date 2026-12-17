import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_info.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/update/app_update.dart';
import '../../../widgets/surface_card.dart';
import '../../hosts/presentation/host_form_sheet.dart';
import '../../hosts/state/host_controllers.dart';
import 'about_page.dart';
import 'appearance_page.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  Future<void> _addHost(BuildContext context, WidgetRef ref) async {
    final submission = await showHostFormSheet(context);
    if (submission == null || !context.mounted) {
      return;
    }
    try {
      await ref.read(hostListProvider.future);
      await ref
          .read(hostListProvider.notifier)
          .saveHost(
            profile: submission.profile,
            credential: submission.credential,
          );
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('主机已添加')));
    } catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('保存主机失败：$error')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.latchColors;
    final text = context.latchText;
    final settings = ref.watch(appSettingsProvider);
    final controller = ref.read(appSettingsProvider.notifier);
    final seconds = settings.sampleIntervalSeconds;

    return Scaffold(
      appBar: AppBar(title: Text('设置', style: text.titleLarge)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: <Widget>[
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              key: const ValueKey<String>('settings-add-host-tile'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xxs,
              ),
              leading: Icon(Icons.add_rounded, color: colors.accent),
              title: Text('添加主机', style: text.titleMedium),
              subtitle: Text('配置新的 VPS SSH 连接与安全凭证', style: text.bodySmall),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: () => _addHost(context, ref),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SurfaceCard(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(child: Text('设备状态采样间隔', style: text.titleMedium)),
                    Text(
                      '${seconds.toStringAsFixed(1)} 秒',
                      key: const ValueKey<String>('settings-interval-value'),
                      style: AppTextStyles.mono(
                        size: 13,
                        weight: FontWeight.w600,
                        color: colors.accent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text('监控页刷新 CPU、内存、磁盘与网络的频率（0.5–3.0 秒）', style: text.bodySmall),
                const SizedBox(height: AppSpacing.xs),
                Slider(
                  key: const ValueKey<String>('settings-interval-slider'),
                  value: seconds.clamp(
                    AppSettings.minSampleIntervalMs / 1000,
                    AppSettings.maxSampleIntervalMs / 1000,
                  ),
                  min: AppSettings.minSampleIntervalMs / 1000,
                  max: AppSettings.maxSampleIntervalMs / 1000,
                  divisions:
                      (AppSettings.maxSampleIntervalMs -
                          AppSettings.minSampleIntervalMs) ~/
                      AppSettings.sampleIntervalStepMs,
                  label: '${seconds.toStringAsFixed(1)} 秒',
                  onChanged: (value) =>
                      controller.setSampleIntervalMs((value * 1000).round()),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text('0.5 秒', style: text.bodySmall),
                    Text('3.0 秒', style: text.bodySmall),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  key: const ValueKey<String>('settings-send-on-enter-switch'),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xxs,
                  ),
                  title: Text('回车键发送命令', style: text.titleMedium),
                  subtitle: Text(
                    settings.sendCommandOnEnter
                        ? '在命令台按回车直接执行当前命令'
                        : '在命令台按回车换行，使用发送按钮执行',
                    style: text.bodySmall,
                  ),
                  value: settings.sendCommandOnEnter,
                  onChanged: (value) => controller.setSendCommandOnEnter(value),
                ),
                Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: colors.hairline,
                ),
                SwitchListTile(
                  key: const ValueKey<String>(
                    'settings-skip-mutating-confirm-switch',
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xxs,
                  ),
                  title: Text('变更命令无需确认', style: text.titleMedium),
                  subtitle: Text(
                    settings.skipMutatingConfirmation
                        ? '变更类命令将直接执行，高危命令仍需滑动或生物识别放行'
                        : '变更类命令执行前需要轻确认',
                    style: text.bodySmall,
                  ),
                  value: settings.skipMutatingConfirmation,
                  onChanged: (value) =>
                      controller.setSkipMutatingConfirmation(value),
                ),
                Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: colors.hairline,
                ),
                SwitchListTile(
                  key: const ValueKey<String>('settings-quick-actions-switch'),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xxs,
                  ),
                  title: Text('快捷动作', style: text.titleMedium),
                  subtitle: Text(
                    settings.showQuickActions
                        ? '在命令台顶部显示快捷动作卡片'
                        : '已隐藏命令台顶部的快捷动作卡片',
                    style: text.bodySmall,
                  ),
                  value: settings.showQuickActions,
                  onChanged: (value) => controller.setShowQuickActions(value),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  key: const ValueKey<String>('settings-auto-connect-switch'),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xxs,
                  ),
                  title: Text('开启应用自动连接', style: text.titleMedium),
                  subtitle: Text(
                    settings.autoConnect
                        ? '打开应用时自动验证并连接全部主机'
                        : '关闭时打开应用不自动连接主机',
                    style: text.bodySmall,
                  ),
                  value: settings.autoConnect,
                  onChanged: (value) => controller.setAutoConnect(value),
                ),
                Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: colors.hairline,
                ),
                SwitchListTile(
                  key: const ValueKey<String>(
                    'settings-background-keep-alive-switch',
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xxs,
                  ),
                  title: Text('后台保持连接', style: text.titleMedium),
                  subtitle: Text(
                    settings.backgroundKeepAlive
                        ? '后台常驻通知并保持 SSH 连接与监控（Android 15+ 最长 6 小时）'
                        : '已关闭后台保活，切到后台后系统可能暂停连接',
                    style: text.bodySmall,
                  ),
                  value: settings.backgroundKeepAlive,
                  onChanged: (value) =>
                      controller.setBackgroundKeepAlive(value),
                ),
                Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: colors.hairline,
                ),
                SwitchListTile(
                  key: const ValueKey<String>('settings-host-region-switch'),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xxs,
                  ),
                  title: Text('显示主机地区', style: text.titleMedium),
                  subtitle: Text(
                    settings.showHostRegion
                        ? '将主机公网 IP 发送至 ipwho.is 查询国家/地区，内网地址不会发送'
                        : '默认关闭，不向第三方查询主机 IP 属地',
                    style: text.bodySmall,
                  ),
                  value: settings.showHostRegion,
                  onChanged: (value) => controller.setShowHostRegion(value),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  key: const ValueKey<String>(
                    'settings-agent-work-process-switch',
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xxs,
                  ),
                  title: Text('显示工作过程', style: text.titleMedium),
                  subtitle: Text(
                    settings.showAgentWorkProcess
                        ? '在 Agent 对话中展示推理与工具调用过程'
                        : '已隐藏 Agent 工作过程',
                    style: text.bodySmall,
                  ),
                  value: settings.showAgentWorkProcess,
                  onChanged: (value) =>
                      controller.setShowAgentWorkProcess(value),
                ),
                Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: colors.hairline,
                ),
                SwitchListTile(
                  key: const ValueKey<String>(
                    'settings-agent-work-collapse-switch',
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xxs,
                  ),
                  title: Text('默认折叠工作过程', style: text.titleMedium),
                  subtitle: Text(
                    settings.showAgentWorkProcess
                        ? (settings.collapseAgentWorkProcess
                              ? '工作过程默认收起，点击可展开'
                              : '工作过程默认展开，点击可收起')
                        : '开启“显示工作过程”后可设置',
                    style: text.bodySmall,
                  ),
                  value: settings.collapseAgentWorkProcess,
                  onChanged: settings.showAgentWorkProcess
                      ? (value) => controller.setCollapseAgentWorkProcess(value)
                      : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              key: const ValueKey<String>('settings-appearance-tile'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xxs,
              ),
              leading: Icon(Icons.palette_outlined, color: colors.accent),
              title: Text('外观', style: text.titleMedium),
              subtitle: Text('主题、配色深浅与液态玻璃', style: text.bodySmall),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const AppearancePage()),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          const SurfaceCard(
            padding: EdgeInsets.zero,
            child: _CheckUpdateTile(),
          ),
          const SizedBox(height: AppSpacing.sm),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              key: const ValueKey<String>('settings-about-tile'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xxs,
              ),
              leading: Icon(Icons.info_outline_rounded, color: colors.accent),
              title: Text('关于', style: text.titleMedium),
              subtitle: Text('版本与开发者信息', style: text.bodySmall),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const AboutPage()),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CheckUpdateTile extends ConsumerStatefulWidget {
  const _CheckUpdateTile();

  @override
  ConsumerState<_CheckUpdateTile> createState() => _CheckUpdateTileState();
}

class _CheckUpdateTileState extends ConsumerState<_CheckUpdateTile> {
  bool _checking = false;

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _checkForUpdate() async {
    if (_checking) {
      return;
    }
    setState(() => _checking = true);
    final service = ref.read(appUpdateServiceProvider);
    AppRelease? release;
    try {
      release = await service.fetchLatest();
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _checking = false);
      _showMessage('检查更新失败：$error');
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() => _checking = false);
    if (release == null || !release.isNewerThan(AppInfo.version)) {
      _showMessage('当前已是最新版本（v${AppInfo.version}）');
      return;
    }
    final started = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _UpdateDialog(
        release: release!,
        currentVersion: AppInfo.version,
        service: service,
      ),
    );
    if (!mounted) {
      return;
    }
    if (started == true) {
      _showMessage('已调起系统安装器');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    return ListTile(
      key: const ValueKey<String>('settings-check-update-tile'),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xxs,
      ),
      leading: Icon(Icons.system_update_alt_rounded, color: colors.accent),
      title: Text('检查更新', style: text.titleMedium),
      subtitle: Text('当前版本 v${AppInfo.version}', style: text.bodySmall),
      trailing: _checking
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chevron_right_rounded, size: 20),
      onTap: _checking ? null : _checkForUpdate,
    );
  }
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({
    required this.release,
    required this.currentVersion,
    required this.service,
  });

  final AppRelease release;
  final String currentVersion;
  final AppUpdateService service;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  late final AppLifecycleListener _lifecycleListener;
  bool _downloading = false;
  bool _installing = false;
  bool _waitingPermission = false;
  double? _progress;
  String? _downloadedPath;
  String? _error;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        if (_waitingPermission && mounted) {
          unawaited(_install());
        }
      },
    );
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  Future<void> _startUpdate() async {
    if (_downloading || _installing) {
      return;
    }
    setState(() {
      _downloading = true;
      _installing = false;
      _waitingPermission = false;
      _progress = 0;
      _error = null;
    });
    try {
      var path = _downloadedPath;
      if (path == null) {
        path = await widget.service.downloadApk(
          widget.release,
          onProgress: (progress) {
            if (mounted) {
              setState(() => _progress = progress);
            }
          },
        );
        _downloadedPath = path;
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _downloading = false;
        _progress = 1;
      });
      await _install();
    } catch (error) {
      if (mounted) {
        setState(() {
          _downloading = false;
          _installing = false;
          _error = '下载失败：$error';
        });
      }
    }
  }

  Future<void> _install() async {
    final path = _downloadedPath;
    if (path == null) {
      return;
    }
    if (mounted) {
      setState(() {
        _installing = true;
        _error = null;
      });
    }
    try {
      final status = await widget.service.installApk(
        path,
        sha256: widget.release.sha256,
      );
      if (!mounted) {
        return;
      }
      if (status == UpdateInstallStatus.permissionRequired) {
        setState(() {
          _waitingPermission = true;
          _installing = false;
        });
        return;
      }
      _waitingPermission = false;
      Navigator.of(context).pop(true);
    } catch (error) {
      // Clear cached path so "Retry" downloads a fresh APK instead of looping on a corrupt file.
      _downloadedPath = null;
      unawaited(_deleteCachedApk(path));
      if (mounted) {
        setState(() {
          _installing = false;
          _waitingPermission = false;
          _error = '启动安装失败：$error';
        });
      }
    }
  }

  Future<void> _deleteCachedApk(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  String get _actionLabel {
    if (_waitingPermission) {
      return '继续安装';
    }
    if (_error != null) {
      return '重试';
    }
    if (_downloadedPath != null) {
      return '安装更新';
    }
    return '仍从官网更新';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    final busy = _downloading || _installing;
    final percent = ((_progress ?? 0) * 100).clamp(0, 100).round();
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        key: const ValueKey<String>('update-dialog'),
      title: Text('发现新版本 v${widget.release.version}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '当前版本 v${widget.currentVersion} → 最新版本 v${widget.release.version}',
              style: text.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.all(AppSpacing.xs),
              decoration: BoxDecoration(
                color: colors.warning.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: colors.warning,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '继续操作将从官网下载安装包并调起系统安装器，这会绕过 F-Droid 的更新检查。如果你通过 F-Droid 安装 Latch，建议改用 F-Droid 客户端更新。',
                      key: const ValueKey<String>('update-fdroid-notice'),
                      style: text.bodySmall?.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (widget.release.notes.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Text(widget.release.notes, style: text.bodyMedium),
            ],
            if (_downloading) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              LinearProgressIndicator(
                key: const ValueKey<String>('update-progress'),
                value: _progress?.clamp(0.0, 1.0),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                _progress == null ? '正在下载安装包…' : '正在下载安装包 $percent%',
                style: text.bodySmall,
              ),
            ],
            if (_installing) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              Text('正在调起系统安装器…', style: text.bodySmall),
            ],
            if (_waitingPermission) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              Text('请在系统设置中允许 Latch 安装应用，返回后将自动继续安装。', style: text.bodyMedium),
            ],
            if (_error != null) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              Text(
                _error!,
                key: const ValueKey<String>('update-error'),
                style: text.bodySmall?.copyWith(color: colors.danger),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        OutlinedButton(
          key: const ValueKey<String>('update-cancel-button'),
          onPressed: busy
              ? null
              : () {
                  final cached = _downloadedPath;
                  _downloadedPath = null;
                  if (cached != null) {
                    unawaited(_deleteCachedApk(cached));
                  }
                  Navigator.of(context).pop(false);
                },
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
          child: const Text('暂不更新'),
        ),
        FilledButton(
          key: const ValueKey<String>('update-install-button'),
          onPressed: busy ? null : _startUpdate,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
          child: Text(_actionLabel),
        ),
      ],
      ),
    );
  }
}
