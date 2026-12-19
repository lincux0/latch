import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:latch/core/app_info.dart';
import 'package:latch/core/update/app_update.dart';
import 'windows_platform_bridge.dart';

typedef WindowsManifestFetcher = Future<String> Function(Uri uri);
typedef WindowsFileDownloader =
    Future<void> Function(
      Uri uri,
      File destination,
      void Function(double progress)? onProgress,
    );
typedef WindowsSignatureVerifier = Future<bool> Function(String path);
typedef WindowsInstallerLauncher = Future<void> Function(String path);
typedef WindowsExternalUrlLauncher = Future<bool> Function(String url);

class WindowsAppRelease extends AppRelease {
  const WindowsAppRelease({
    required super.version,
    required String installerUrl,
    required String sha256,
    super.notes,
    this.size,
  }) : super(apkUrl: installerUrl, sha256: sha256);

  final int? size;

  String get installerUrl => apkUrl;
}

class WindowsUpdateManifest {
  const WindowsUpdateManifest._();

  static final RegExp _versionPattern = RegExp(r'^[0-9]+(?:\.[0-9]+)*$');

  static WindowsAppRelease parse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Windows 更新清单必须为 JSON 对象');
    }
    final version = (decoded['version'] as String?)?.trim() ?? '';
    final installerUrl = (decoded['installerUrl'] as String?)?.trim() ?? '';
    final sha256 = (decoded['sha256'] as String?)?.trim() ?? '';
    final notes = (decoded['notes'] as String?)?.trim() ?? '';
    if (version.isEmpty || !_versionPattern.hasMatch(version)) {
      throw const FormatException('Windows 更新清单缺少有效的 version');
    }
    if (installerUrl.isEmpty) {
      throw const FormatException('Windows 更新清单缺少 installerUrl');
    }
    final uri = Uri.tryParse(installerUrl);
    if (uri == null || !uri.isScheme('https') || uri.host.isEmpty) {
      throw const FormatException('Windows 更新清单中的 installerUrl 必须使用 HTTPS');
    }
    if (!isValidSha256Hex(sha256)) {
      throw const FormatException('Windows 更新清单缺少有效的 sha256 校验值');
    }
    final rawSize = decoded['size'];
    int? size;
    if (rawSize != null) {
      if (rawSize is! int || rawSize <= 0) {
        throw const FormatException('Windows 更新清单中的 size 必须为正整数');
      }
      size = rawSize;
    }
    return WindowsAppRelease(
      version: version,
      installerUrl: installerUrl,
      sha256: sha256.toLowerCase(),
      notes: notes,
      size: size,
    );
  }
}

Future<String> sha256HexOfFile(File file) async {
  final digest = await sha256.bind(file.openRead()).first;
  return digest.toString();
}

class WindowsAppUpdateService implements AppUpdateService {
  WindowsAppUpdateService({
    WindowsManifestFetcher? manifestFetcher,
    WindowsFileDownloader? fileDownloader,
    WindowsSignatureVerifier? signatureVerifier,
    WindowsInstallerLauncher? installerLauncher,
    WindowsExternalUrlLauncher? urlLauncher,
    this.updatesDirectory,
    this.manifestUrl = defaultManifestUrl,
    this.relaunchAfterInstall = false,
    this.onInstallerLaunched,
    WindowsPlatformBridge bridge = const WindowsPlatformBridge(),
  }) : _fetchManifest = manifestFetcher ?? _defaultFetchManifest,
       _downloadFile = fileDownloader ?? _defaultDownloadFile,
       _verifySignature = signatureVerifier ?? bridge.verifyAuthenticode,
       _launchInstaller =
           installerLauncher ??
           ((path) => _defaultLaunchInstaller(
             path,
             relaunch: relaunchAfterInstall,
           )),
       _openExternalUrl = urlLauncher ?? bridge.openUrl;

  static const String defaultManifestUrl = 'https://latchapp.top/windows.json';
  static const int maxRedirects = 5;
  static const int maxManifestBytes = 256 * 1024;
  static const int maxInstallerBytes = 512 * 1024 * 1024;
  static const String relaunchArg = '/LATCH_RELAUNCH';
  static const List<String> silentInstallArgs = <String>[
    '/VERYSILENT',
    '/SUPPRESSMSGBOXES',
    '/NORESTART',
    '/CLOSEAPPLICATIONS',
    '/FORCECLOSEAPPLICATIONS',
  ];

  static List<String> buildInstallArgs({bool relaunch = false}) => <String>[
    ...silentInstallArgs,
    if (relaunch) relaunchArg,
  ];

  final WindowsManifestFetcher _fetchManifest;
  final WindowsFileDownloader _downloadFile;
  final WindowsSignatureVerifier _verifySignature;
  final WindowsInstallerLauncher _launchInstaller;
  final WindowsExternalUrlLauncher _openExternalUrl;
  final void Function()? onInstallerLaunched;
  final String? updatesDirectory;
  final String manifestUrl;
  final bool relaunchAfterInstall;

  @override
  Future<AppRelease?> fetchLatest() async {
    final parsed = Uri.tryParse(manifestUrl);
    if (parsed == null || !parsed.isScheme('https') || parsed.host.isEmpty) {
      throw const FormatException('Windows 更新清单地址必须使用 HTTPS');
    }
    final uri = parsed.replace(
      queryParameters: <String, String>{
        ...parsed.queryParameters,
        't': '${DateTime.now().millisecondsSinceEpoch}',
      },
    );
    final body = await _fetchManifest(uri);
    return WindowsUpdateManifest.parse(body);
  }

  @override
  Future<String> downloadApk(
    AppRelease release, {
    void Function(double progress)? onProgress,
  }) async {
    final uri = Uri.tryParse(release.apkUrl);
    if (uri == null || !uri.isScheme('https') || uri.host.isEmpty) {
      throw const FormatException('Windows 安装包下载地址必须使用 HTTPS');
    }
    final expected = release.sha256?.trim().toLowerCase();
    if (!isValidSha256Hex(expected)) {
      throw const FormatException('缺少有效的安装包 SHA-256 校验值');
    }
    final dir = Directory(updatesDirectory ?? _defaultUpdatesDirectory());
    await dir.create(recursive: true);
    await _cleanupCachedInstallers(dir);
    final safeVersion = release.version.replaceAll(
      RegExp(r'[^0-9A-Za-z._-]'),
      '_',
    );
    final file = File(
      '${dir.path}${Platform.pathSeparator}latch-setup-$safeVersion.exe',
    );
    if (await file.exists()) {
      await file.delete();
    }
    try {
      await _downloadFile(uri, file, onProgress);
      if (!await file.exists()) {
        throw StateError('安装包下载未生成文件');
      }
      if (release is WindowsAppRelease && release.size != null) {
        final length = await file.length();
        if (length != release.size) {
          throw FormatException(
            '安装包大小校验失败：预期 ${release.size} 字节，实际 $length 字节',
          );
        }
      }
      final digest = await sha256HexOfFile(file);
      if (digest != expected) {
        throw FormatException(
          '安装包 SHA-256 校验失败：预期 $expected，实际 $digest',
        );
      }
      onProgress?.call(1);
      return file.path;
    } catch (_) {
      try {
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}
      rethrow;
    }
  }

  @override
  Future<UpdateInstallStatus> installApk(String path, {String? sha256}) async {
    final expected = sha256?.trim().toLowerCase();
    if (!isValidSha256Hex(expected)) {
      throw const FormatException('缺少有效的安装包 SHA-256 校验值');
    }
    final file = File(path);
    if (!await file.exists()) {
      throw StateError('安装包文件不存在：$path');
    }
    final digest = await sha256HexOfFile(file);
    if (digest != expected) {
      await _deleteQuietly(file);
      throw const FormatException('安装包 SHA-256 校验失败，已删除下载文件');
    }
    bool signed;
    try {
      signed = await _verifySignature(path);
    } catch (error) {
      await _deleteQuietly(file);
      throw StateError('安装包 Authenticode 签名校验失败，已拒绝启动：$error');
    }
    if (!signed) {
      await _deleteQuietly(file);
      throw StateError('安装包 Authenticode 签名校验失败，已拒绝启动');
    }
    await _launchInstaller(path);
    onInstallerLaunched?.call();
    return UpdateInstallStatus.started;
  }

  @override
  Future<void> openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !(uri.isScheme('https') || uri.isScheme('http')) ||
        uri.host.isEmpty) {
      throw const FormatException('仅支持打开 HTTP/HTTPS 链接');
    }
    final opened = await _openExternalUrl(url);
    if (!opened) {
      throw StateError('系统未能打开链接');
    }
  }

  Future<void> _cleanupCachedInstallers(Directory dir) async {
    try {
      await for (final entity in dir.list()) {
        if (entity is File) {
          final name = entity.uri.pathSegments.last;
          if (name.startsWith('latch-setup-') && name.endsWith('.exe')) {
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  static String _defaultUpdatesDirectory() {
    final localAppData = Platform.environment['LOCALAPPDATA'];
    if (localAppData != null && localAppData.isNotEmpty) {
      return '$localAppData\\Latch\\updates';
    }
    return '${Directory.systemTemp.path}${Platform.pathSeparator}Latch'
        '${Platform.pathSeparator}updates';
  }

  static Future<HttpClientResponse> _openHttpsGet(
    HttpClient client,
    Uri initialUri, {
    String? accept,
    required Duration timeout,
  }) async {
    const redirectStatuses = <int>{
      HttpStatus.movedPermanently,
      HttpStatus.found,
      HttpStatus.seeOther,
      HttpStatus.temporaryRedirect,
      HttpStatus.permanentRedirect,
    };
    var current = initialUri;
    for (var hop = 0; hop <= maxRedirects; hop++) {
      if (!current.isScheme('https') || current.host.isEmpty) {
        throw const FormatException('更新请求仅允许使用 HTTPS');
      }
      final request = await client.getUrl(current).timeout(timeout);
      request.followRedirects = false;
      if (accept != null) {
        request.headers.set(HttpHeaders.acceptHeader, accept);
      }
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'Latch/${AppInfo.version}',
      );
      final response = await request.close().timeout(timeout);
      if (redirectStatuses.contains(response.statusCode)) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        await response.drain<void>().timeout(timeout);
        if (location == null || location.isEmpty) {
          throw HttpException('更新重定向缺少 Location（HTTP ${response.statusCode}）');
        }
        if (hop == maxRedirects) {
          throw const HttpException('更新请求重定向次数过多');
        }
        current = current.resolve(location);
        continue;
      }
      return response;
    }
    throw const HttpException('更新请求重定向次数过多');
  }

  static Future<String> _defaultFetchManifest(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final response = await _openHttpsGet(
        client,
        uri,
        accept: 'application/json',
        timeout: const Duration(seconds: 8),
      );
      if (response.statusCode != 200) {
        await response.drain<void>().timeout(const Duration(seconds: 8));
        throw HttpException('Windows 版本服务器返回 HTTP ${response.statusCode}');
      }
      if (response.contentLength > maxManifestBytes) {
        await response.drain<void>().timeout(const Duration(seconds: 8));
        throw const FormatException('Windows 更新清单超出允许大小');
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 8))) {
        if (builder.length + chunk.length > maxManifestBytes) {
          throw const FormatException('Windows 更新清单超出允许大小');
        }
        builder.add(chunk);
      }
      return utf8.decode(builder.takeBytes());
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> _defaultDownloadFile(
    Uri uri,
    File destination,
    void Function(double progress)? onProgress,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    IOSink? sink;
    try {
      final response = await _openHttpsGet(
        client,
        uri,
        timeout: const Duration(seconds: 15),
      );
      if (response.statusCode != 200) {
        await response.drain<void>().timeout(const Duration(seconds: 15));
        throw HttpException('下载安装包失败（HTTP ${response.statusCode}）');
      }
      final total = response.contentLength;
      if (total > maxInstallerBytes) {
        await response.drain<void>().timeout(const Duration(seconds: 15));
        throw const FormatException('Windows 安装包超出允许大小');
      }
      sink = destination.openWrite();
      var received = 0;
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        received += chunk.length;
        if (received > maxInstallerBytes) {
          throw const FormatException('Windows 安装包超出允许大小');
        }
        sink.add(chunk);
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
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {}
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> _defaultLaunchInstaller(
    String path, {
    bool relaunch = false,
  }) async {
    await Process.start(
      path,
      buildInstallArgs(relaunch: relaunch),
      mode: ProcessStartMode.detached,
    );
  }
}
