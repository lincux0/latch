import 'package:latch/core/update/app_update.dart';

import 'windows_platform_bridge.dart';

/// Store-managed update channel: no manifest polling or installer execution.
class WindowsStoreManagedUpdateService implements AppUpdateService {
  const WindowsStoreManagedUpdateService([
    this.bridge = const WindowsPlatformBridge(),
  ]);

  final WindowsPlatformBridge bridge;

  @override
  Future<AppRelease?> fetchLatest() async => null;

  @override
  Future<String> downloadApk(
    AppRelease release, {
    void Function(double progress)? onProgress,
  }) {
    return Future<String>.error(
      UnsupportedError('Windows Store 版本的应用更新由 Microsoft Store 自动管理'),
    );
  }

  @override
  Future<UpdateInstallStatus> installApk(String path, {String? sha256}) {
    return Future<UpdateInstallStatus>.error(
      UnsupportedError('Windows Store 版本的应用更新由 Microsoft Store 自动管理'),
    );
  }

  @override
  Future<void> openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !(uri.isScheme('https') || uri.isScheme('http')) ||
        uri.host.isEmpty) {
      throw const FormatException('仅支持打开 HTTP/HTTPS 链接');
    }
    final opened = await bridge.openUrl(url);
    if (!opened) {
      throw StateError('系统未能打开链接');
    }
  }
}
