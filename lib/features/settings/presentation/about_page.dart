import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_info.dart';
import '../../../core/platform/app_platform_policy.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/update/app_update.dart';
import '../../../widgets/desktop_shell.dart';
import '../../../widgets/surface_card.dart';

class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  Future<void> _openGithub(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(appUpdateServiceProvider).openUrl(AppInfo.githubUrl);
    } catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('无法打开 GitHub：$error')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.latchColors;
    final text = context.latchText;
    final policy = ref.watch(appPlatformPolicyProvider);
    final children = <Widget>[
          const SizedBox(height: AppSpacing.lg),
          Center(
            child: Column(
              children: <Widget>[
                Image.asset(
                  AppInfo.iconAsset,
                  color: colors.isDark ? colors.accent : null,
                  key: const ValueKey<String>('about-app-icon'),
                  width: 76,
                  height: 76,
                  filterQuality: FilterQuality.high,
                  semanticLabel: AppInfo.name,
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  AppInfo.name,
                  style: text.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  AppInfo.tagline,
                  textAlign: TextAlign.center,
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                ListTile(
                  leading: Icon(Icons.tag_rounded, color: colors.accent),
                  title: Text('版本号', style: text.bodyMedium),
                  trailing: Text(
                    AppInfo.version,
                    key: const ValueKey<String>('about-version'),
                    style: AppTextStyles.mono(
                      size: 13,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                if (policy.storeManagedUpdates) ...<Widget>[
                  Divider(height: 1, color: colors.border),
                  ListTile(
                    key: const ValueKey<String>('about-store-update-tile'),
                    leading: Icon(
                      Icons.storefront_outlined,
                      color: colors.accent,
                    ),
                    title: Text('应用更新', style: text.bodyMedium),
                    subtitle: Text(
                      '由 Microsoft Store 自动提供更新',
                      style: text.bodySmall,
                    ),
                  ),
                ] else if (policy.showManualUpdateCheck) ...<Widget>[
                  Divider(height: 1, color: colors.border),
                  const _CheckUpdateTile(),
                ],
                Divider(height: 1, color: colors.border),
                ListTile(
                  leading: Icon(
                    Icons.person_outline_rounded,
                    color: colors.textSecondary,
                  ),
                  title: Text('开发者', style: text.bodyMedium),
                  trailing: Text(
                    AppInfo.developer,
                    key: const ValueKey<String>('about-developer'),
                    style: AppTextStyles.mono(
                      size: 13,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                Divider(height: 1, color: colors.border),
                ListTile(
                  key: const ValueKey<String>('about-github'),
                  contentPadding: const EdgeInsets.only(
                    left: AppSpacing.md,
                    right: AppSpacing.sm,
                  ),
                  leading: Icon(
                    Icons.code_rounded,
                    color: colors.textSecondary,
                  ),
                  title: Text('GitHub 仓库', style: text.bodyMedium),
                  trailing: OutlinedButton.icon(
                    key: const ValueKey<String>('about-github-button'),
                    onPressed: () => _openGithub(context, ref),
                    icon: const Icon(Icons.open_in_new_rounded, size: 15),
                    label: const Text('访问'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: text.labelLarge?.copyWith(fontSize: 12.5),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Center(
            child: Text('© 2026 ${AppInfo.developer}', style: text.bodySmall),
          ),
    ];
    if (useWideLayout(context, policy)) {
      return DesktopPageScaffold(
        title: '关于',
        subtitle: '版本、更新与开发者信息',
        navItems: desktopSettingsNavItems(
          context,
          selectedId: 'settings',
          onSettingsTap: () => Navigator.of(context).maybePop(),
        ),
        selectedNavId: 'settings',
        brandIconKey: const ValueKey<String>('desktop-about-brand-icon'),
        onBrandTap: () => Navigator.of(context).popUntil((route) => route.isFirst),
        showBack: Navigator.of(context).canPop(),
        body: ListView(
          key: const ValueKey<String>('about-wide-list'),
          padding: const EdgeInsets.fromLTRB(28, 8, 28, 32),
          children: <Widget>[
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '关于',
          style: text.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: children,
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
        policy: ref.read(appPlatformPolicyProvider),
      ),
    );
    if (!mounted) {
      return;
    }
    if (started == true) {
      _showMessage(ref.read(appPlatformPolicyProvider).updateInstalledMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    return ListTile(
      key: const ValueKey<String>('about-check-update-tile'),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xxs,
      ),
      leading: Icon(Icons.system_update_alt_rounded, color: colors.accent),
      title: Text('检查更新', style: text.bodyMedium),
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
    required this.policy,
  });

  final AppRelease release;
  final String currentVersion;
  final AppUpdateService service;
  final AppPlatformPolicy policy;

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
    return widget.policy.updateActionLabel;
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
                      widget.policy.updateChannelNotice,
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
                _progress == null
                    ? '${widget.policy.updateDownloadLabel}…'
                    : '${widget.policy.updateDownloadLabel} $percent%',
                style: text.bodySmall,
              ),
            ],
            if (_installing) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              Text(widget.policy.updateInstallingLabel, style: text.bodySmall),
            ],
            if (_waitingPermission) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              Text(widget.policy.updatePermissionHint, style: text.bodyMedium),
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
