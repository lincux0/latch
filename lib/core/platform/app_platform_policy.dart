import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Platform-specific copy and capabilities. Defaults preserve Android behavior.
class AppPlatformPolicy {
  const AppPlatformPolicy({
    this.showBackgroundKeepAlive = true,
    this.updateChannelNotice =
        '继续操作将从官网下载安装包并调起系统安装器，这会绕过 F-Droid 的更新检查。如果你通过 F-Droid 安装 Latch，建议改用 F-Droid 客户端更新。',
    this.updateDownloadLabel = '正在下载安装包',
    this.updateInstallingLabel = '正在调起系统安装器…',
    this.updateInstalledMessage = '已调起系统安装器',
    this.updatePermissionHint = '请在系统设置中允许 Latch 安装应用，返回后将自动继续安装。',
    this.updateActionLabel = '仍从官网更新',
  });

  final bool showBackgroundKeepAlive;
  final String updateChannelNotice;
  final String updateDownloadLabel;
  final String updateInstallingLabel;
  final String updateInstalledMessage;
  final String updatePermissionHint;
  final String updateActionLabel;
}

final appPlatformPolicyProvider = Provider<AppPlatformPolicy>(
  (ref) => const AppPlatformPolicy(),
);
