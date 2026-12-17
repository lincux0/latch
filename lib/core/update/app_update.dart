import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_info.dart';

final RegExp _sha256HexPattern = RegExp(r'^[0-9a-fA-F]{64}$');

bool isValidSha256Hex(String? value) {
  if (value == null) {
    return false;
  }
  return _sha256HexPattern.hasMatch(value.trim());
}

class AppRelease {
  const AppRelease({
    required this.version,
    required this.apkUrl,
    this.sha256,
    this.notes = '',
    this.versionCode,
  });

  factory AppRelease.fromJson(Map<String, dynamic> json) {
    final version = (json['version'] as String?)?.trim() ?? '';
    final apkUrl = (json['apkUrl'] as String?)?.trim() ?? '';
    final sha256 = (json['sha256'] as String?)?.trim() ?? '';
    if (version.isEmpty || apkUrl.isEmpty) {
      throw const FormatException('版本信息缺少 version 或 apkUrl');
    }
    final uri = Uri.tryParse(apkUrl);
    if (uri == null || !uri.isScheme('https')) {
      throw const FormatException('版本信息中的 apkUrl 必须使用 HTTPS');
    }
    if (!isValidSha256Hex(sha256)) {
      throw const FormatException('版本信息缺少有效的 sha256 校验值');
    }
    return AppRelease(
      version: version,
      apkUrl: apkUrl,
      sha256: sha256.toLowerCase(),
      notes: (json['notes'] as String?)?.trim() ?? '',
      versionCode: (json['versionCode'] as num?)?.toInt(),
    );
  }

  final String version;
  final String apkUrl;
  final String? sha256;
  final String notes;
  final int? versionCode;

  bool isNewerThan(String currentVersion) =>
      compareVersions(version, currentVersion) > 0;
}

int compareVersions(String first, String second) {
  List<int> parse(String value) {
    return value
        .split(RegExp(r'[^0-9]+'))
        .where((part) => part.isNotEmpty)
        .map((part) => int.tryParse(part) ?? 0)
        .toList(growable: false);
  }

  final a = parse(first);
  final b = parse(second);
  final length = a.length > b.length ? a.length : b.length;
  for (var index = 0; index < length; index++) {
    final left = index < a.length ? a[index] : 0;
    final right = index < b.length ? b[index] : 0;
    if (left != right) {
      return left > right ? 1 : -1;
    }
  }
  return 0;
}

enum UpdateInstallStatus { started, permissionRequired }

abstract interface class AppUpdateService {
  Future<AppRelease?> fetchLatest();

  Future<String> downloadApk(
    AppRelease release, {
    void Function(double progress)? onProgress,
  });

  Future<UpdateInstallStatus> installApk(String path, {String? sha256});

  Future<void> openUrl(String url);
}

class HttpAppUpdateService implements AppUpdateService {
  const HttpAppUpdateService();

  static const MethodChannel _channel = MethodChannel(
    'com.latch.latch/app_updater',
  );

  @override
  Future<AppRelease?> fetchLatest() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.parse(AppInfo.updateManifestUrl).replace(
        queryParameters: <String, String>{
          't': '${DateTime.now().millisecondsSinceEpoch}',
        },
      );
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 8));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'Latch/${AppInfo.version}',
      );
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      if (response.statusCode != 200) {
        throw HttpException('版本服务器返回 HTTP ${response.statusCode}');
      }
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 8));
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('版本信息格式不正确');
      }
      return AppRelease.fromJson(decoded);
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<String> downloadApk(
    AppRelease release, {
    void Function(double progress)? onProgress,
  }) async {
    final cacheDir = await _channel.invokeMethod<String>('getCacheDir');
    if (cacheDir == null || cacheDir.isEmpty) {
      throw StateError('无法获取应用缓存目录');
    }
    final safeVersion = release.version.replaceAll(
      RegExp(r'[^0-9A-Za-z._-]'),
      '_',
    );
    await _cleanupCachedUpdateApks(cacheDir);
    final file = File('$cacheDir/latch-update-$safeVersion.apk');
    if (await file.exists()) {
      await file.delete();
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    IOSink? sink;
    try {
      final request = await client
          .getUrl(Uri.parse(release.apkUrl))
          .timeout(const Duration(seconds: 15));
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'Latch/${AppInfo.version}',
      );
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      if (response.statusCode != 200) {
        throw HttpException('下载安装包失败（HTTP ${response.statusCode}）');
      }
      final total = response.contentLength;
      sink = file.openWrite();
      var received = 0;
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          onProgress?.call((received / total).clamp(0.0, 1.0).toDouble());
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (total > 0 && received != total) {
        throw HttpException('安装包下载不完整');
      }
      onProgress?.call(1);
      return file.path;
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _cleanupCachedUpdateApks(String cacheDir) async {
    try {
      final dir = Directory(cacheDir);
      if (!await dir.exists()) {
        return;
      }
      await for (final entity in dir.list()) {
        if (entity is File) {
          final name = entity.uri.pathSegments.last;
          if (name.startsWith('latch-update-') && name.endsWith('.apk')) {
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }

  @override
  Future<UpdateInstallStatus> installApk(String path, {String? sha256}) async {
    if (!isValidSha256Hex(sha256)) {
      throw const FormatException('缺少有效的安装包 SHA-256 校验值');
    }
    final result = await _channel.invokeMethod<String>(
      'installApk',
      <String, Object?>{'path': path, 'sha256': sha256!.trim().toLowerCase()},
    );
    return switch (result) {
      'permission_required' => UpdateInstallStatus.permissionRequired,
      'started' => UpdateInstallStatus.started,
      _ => throw StateError('安装器返回未知状态：$result'),
    };
  }

  @override
  Future<void> openUrl(String url) async {
    await _channel.invokeMethod<void>('openUrl', <String, Object?>{'url': url});
  }
}

final appUpdateServiceProvider = Provider<AppUpdateService>(
  (ref) => const HttpAppUpdateService(),
);
