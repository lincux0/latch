import 'package:latch/core/platform/app_platform_policy.dart';

const bool kWindowsStoreBuild = bool.fromEnvironment('LATCH_STORE_BUILD');

AppPlatformPolicy _windowsPolicy({required bool storeManagedUpdates}) {
  return AppPlatformPolicy(
    showBackgroundKeepAlive: false,
    updateChannelNotice: '继续操作将从官网下载 Windows 安装包，校验通过后将启动系统安装程序。',
    updateDownloadLabel: '正在下载安装包',
    updateInstallingLabel: '正在启动 Windows 安装程序…',
    updateInstalledMessage: '已启动 Windows 安装程序',
    updatePermissionHint: '安装程序需要确认权限时，请在系统提示中允许。',
    updateActionLabel: '下载并更新',
    biometricActionLabel: '使用 Windows Hello 放行',
    biometricPrompt: '验证 Windows Hello 以执行高危命令',
    biometricFailureFallback: 'Windows Hello 未通过',
    credentialStorageHint: '凭证仅写入 Windows 受保护的安全存储，连接时需要通过 Windows Hello 验证。',
    emptyHostsMessage:
        '添加一台 VPS，凭证只保存在 Windows 受保护的安全存储中，连接时再验证 Windows Hello。',
    skipMutatingConfirmationHint: '变更类命令将直接执行，高危命令仍需滑动或 Windows Hello 放行',
    storeManagedUpdates: storeManagedUpdates,
    wideLayout: true,
    showManualUpdateCheck: false,
    fontFamily: 'Segoe UI',
    fontFamilyFallback: const <String>['Microsoft YaHei UI', 'Microsoft YaHei'],
  );
}

final AppPlatformPolicy windowsPlatformPolicy = _windowsPolicy(
  storeManagedUpdates: false,
);

final AppPlatformPolicy windowsStorePlatformPolicy = _windowsPolicy(
  storeManagedUpdates: true,
);
