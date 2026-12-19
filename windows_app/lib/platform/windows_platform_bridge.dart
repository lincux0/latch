import 'package:flutter/services.dart';

/// Native Windows runner channel for WinVerifyTrust and ShellExecute.
class WindowsPlatformBridge {
  const WindowsPlatformBridge();

  static const MethodChannel _channel = MethodChannel(
    'com.latch.latch/windows_platform',
  );

  Future<bool> verifyAuthenticode(String path) async {
    final result = await _channel.invokeMethod<bool>(
      'verifyAuthenticode',
      path,
    );
    return result ?? false;
  }

  Future<bool> openUrl(String url) async {
    final result = await _channel.invokeMethod<bool>('openUrl', url);
    return result ?? false;
  }

  Future<String> getPackageFullName() async {
    // Native handler validates a string argument for every method call.
    final result = await _channel.invokeMethod<String>('getPackageFullName', '');
    return result ?? '';
  }
}
