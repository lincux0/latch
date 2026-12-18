import 'package:latch/core/platform/app_platform_policy.dart';

const AppPlatformPolicy windowsPlatformPolicy = AppPlatformPolicy(
  showBackgroundKeepAlive: false,
  updateChannelNotice: '继续操作将从官网下载 Windows 安装包，校验通过后将启动系统安装程序。',
  updateDownloadLabel: '正在下载安装包',
  updateInstallingLabel: '正在启动 Windows 安装程序…',
  updateInstalledMessage: '已启动 Windows 安装程序',
  updatePermissionHint: '安装程序需要确认权限时，请在系统提示中允许。',
  updateActionLabel: '下载并更新',
);
