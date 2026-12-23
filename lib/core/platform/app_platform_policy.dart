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
    this.biometricActionLabel = '使用生物识别放行',
    this.biometricPrompt = '验证生物识别以执行高危命令',
    this.biometricFailureFallback = '生物识别未通过',
    this.credentialStorageHint = '凭证仅写入系统安全存储，连接时需要通过生物识别验证。',
    this.emptyHostsMessage = '添加一台 VPS，凭证只保存在系统安全存储中，连接时再验证生物识别。',
    this.skipMutatingConfirmationHint = '变更类命令将直接执行，高危命令仍需滑动或生物识别放行',
    this.storeManagedUpdates = false,
    this.wideLayout = false,
    this.showManualUpdateCheck = true,
    this.fontFamily,
    this.fontFamilyFallback = const <String>[],
  });

  final bool showBackgroundKeepAlive;
  final String updateChannelNotice;
  final String updateDownloadLabel;
  final String updateInstallingLabel;
  final String updateInstalledMessage;
  final String updatePermissionHint;
  final String updateActionLabel;
  final String biometricActionLabel;
  final String biometricPrompt;
  final String biometricFailureFallback;
  final String credentialStorageHint;
  final String emptyHostsMessage;
  final String skipMutatingConfirmationHint;
  final bool storeManagedUpdates;
  final bool wideLayout;
  final bool showManualUpdateCheck;
  final String? fontFamily;
  final List<String> fontFamilyFallback;
}

final appPlatformPolicyProvider = Provider<AppPlatformPolicy>(
  (ref) => const AppPlatformPolicy(),
);
