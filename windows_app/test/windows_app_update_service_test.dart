import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/update/app_update.dart';
import 'package:latch_windows/platform/windows_app_update_service.dart';

const String _sha = 'a1b2c3d4e5f60718293a4b5c6d7e8f901234567890abcdefabcdef0123456789';

String _manifestJson({
  String version = '1.2.10.1',
  String installerUrl = 'https://dl.latchapp.top/downloads/Latch-Setup-x64.exe',
  String sha256 = _sha,
  Object? size = 5,
  String notes = '修复更新问题',
}) {
  return jsonEncode(<String, Object?>{
    'version': version,
    'installerUrl': installerUrl,
    'sha256': sha256,
    'size': size,
    'notes': notes,
  });
}

class _FakeDownloader {
  _FakeDownloader(this.bytesToWrite);

  List<int> bytesToWrite;
  int calls = 0;

  Future<void> call(
    Uri uri,
    File destination,
    void Function(double progress)? onProgress,
  ) async {
    calls++;
    onProgress?.call(0.5);
    await destination.writeAsBytes(bytesToWrite, flush: true);
    onProgress?.call(1);
  }
}

Future<Directory> _tempDir() => Directory.systemTemp.createTemp('latch-w2-');

void main() {
  test('parses valid Windows update manifest', () {
    final release = WindowsUpdateManifest.parse(_manifestJson());

    expect(release.version, '1.2.10.1');
    expect(release.installerUrl, 'https://dl.latchapp.top/downloads/Latch-Setup-x64.exe');
    expect(release.sha256, _sha);
    expect(release.size, 5);
    expect(release.notes, '修复更新问题');
    expect(release.isNewerThan('1.2.9.1'), isTrue);
    expect(release.isNewerThan('1.2.10.1'), isFalse);
  });

  test('rejects unsafe or malformed Windows manifests', () {
    expect(
      () => WindowsUpdateManifest.parse('not json'),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => WindowsUpdateManifest.parse(_manifestJson(version: 'v1.2.10')),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => WindowsUpdateManifest.parse(
        _manifestJson(installerUrl: 'http://example.com/setup.exe'),
      ),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => WindowsUpdateManifest.parse(_manifestJson(sha256: 'short')),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => WindowsUpdateManifest.parse(_manifestJson(size: 0)),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => WindowsUpdateManifest.parse(_manifestJson(size: '5')),
      throwsA(isA<FormatException>()),
    );
  });

  test('fetchLatest requests independent windows.json and maps release', () async {
    Uri? requested;
    final service = WindowsAppUpdateService(
      manifestFetcher: (uri) async {
        requested = uri;
        return _manifestJson();
      },
    );

    final release = await service.fetchLatest();

    expect(requested?.host, 'latchapp.top');
    expect(requested?.path, '/windows.json');
    expect(requested?.queryParameters['t'], isNotEmpty);
    expect(release, isA<WindowsAppRelease>());
    expect(release?.version, '1.2.10.1');
  });

  test('downloads, verifies digest, signature and launches installer', () async {
    final dir = await _tempDir();
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final bytes = utf8.encode('abc');
    final downloader = _FakeDownloader(bytes);
    final sha = (await sha256HexOfFileFromBytes(bytes));
    final installed = <String>[];
    final progress = <double>[];
    final service = WindowsAppUpdateService(
      manifestFetcher: (_) async =>
          _manifestJson(sha256: sha, size: bytes.length),
      fileDownloader: downloader.call,
      signatureVerifier: (path) async => true,
      installerLauncher: (path) async => installed.add(path),
      updatesDirectory: '${dir.path}/updates',
    );

    final release = await service.fetchLatest();
    final path = await service.downloadApk(
      release!,
      onProgress: progress.add,
    );
    expect(path, endsWith('latch-setup-1.2.10.1.exe'));
    expect(await File(path).length(), bytes.length);
    expect(await File(path).readAsBytes(), bytes);
    expect(progress, contains(1.0));

    final status = await service.installApk(path, sha256: sha);
    expect(status, UpdateInstallStatus.started);
    expect(installed, <String>[path]);
    expect(await File(path).exists(), isTrue);
  });

  test('download keeps manifest size and cleans stale installers', () async {
    final dir = await _tempDir();
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final updates = Directory('${dir.path}/updates');
    await updates.create(recursive: true);
    final stale = File('${updates.path}/latch-setup-old.exe');
    await stale.writeAsBytes(<int>[1, 2, 3]);
    final bytes = utf8.encode('abc');
    final service = WindowsAppUpdateService(
      manifestFetcher: (_) async =>
          _manifestJson(sha256: await sha256HexOfFileFromBytes(bytes), size: 4),
      fileDownloader: _FakeDownloader(bytes).call,
      updatesDirectory: updates.path,
    );

    final release = await service.fetchLatest();
    await expectLater(
      service.downloadApk(release!),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('大小校验失败'),
        ),
      ),
    );
    expect(await stale.exists(), isFalse);
    expect(
      await File('${updates.path}/latch-setup-1.2.10.1.exe').exists(),
      isFalse,
    );
  });

  test('digest mismatch deletes downloaded file and skips installer', () async {
    final dir = await _tempDir();
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final downloader = _FakeDownloader(utf8.encode('abc'));
    final installed = <String>[];
    final service = WindowsAppUpdateService(
      manifestFetcher: (_) async => _manifestJson(size: 3),
      fileDownloader: downloader.call,
      signatureVerifier: (_) async => true,
      installerLauncher: (path) async => installed.add(path),
      updatesDirectory: '${dir.path}/updates',
    );

    final release = await service.fetchLatest();
    await expectLater(
      service.downloadApk(release!),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('SHA-256 校验失败'),
        ),
      ),
    );
    expect(installed, isEmpty);
    expect(
      await File('${dir.path}/updates/latch-setup-1.2.10.1.exe').exists(),
      isFalse,
    );
  });

  test('install rejects tampered file before signature check', () async {
    final dir = await _tempDir();
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final file = File('${dir.path}/tampered.exe');
    await file.writeAsBytes(utf8.encode('abc'));
    var signatureCalls = 0;
    final installed = <String>[];
    final service = WindowsAppUpdateService(
      signatureVerifier: (_) async {
        signatureCalls++;
        return true;
      },
      installerLauncher: (path) async => installed.add(path),
    );

    await expectLater(
      service.installApk(file.path, sha256: _sha),
      throwsA(isA<FormatException>()),
    );
    expect(signatureCalls, 0);
    expect(installed, isEmpty);
    expect(await file.exists(), isFalse);
  });

  test('install rejects invalid or missing Authenticode signature', () async {
    final dir = await _tempDir();
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final file = File('${dir.path}/unsigned.exe');
    final bytes = utf8.encode('abc');
    await file.writeAsBytes(bytes);
    final sha = await sha256HexOfFileFromBytes(bytes);
    final installed = <String>[];
    final service = WindowsAppUpdateService(
      signatureVerifier: (_) async => false,
      installerLauncher: (path) async => installed.add(path),
    );

    await expectLater(
      service.installApk(file.path, sha256: sha),
      throwsA(
        isA<StateError>().having(
          (error) => error.toString(),
          'message',
          contains('Authenticode 签名校验失败'),
        ),
      ),
    );
    expect(installed, isEmpty);
    expect(await file.exists(), isFalse);

    await file.writeAsBytes(bytes);
    final throwing = WindowsAppUpdateService(
      signatureVerifier: (_) async => throw StateError('trust store error'),
      installerLauncher: (path) async => installed.add(path),
    );
    await expectLater(
      throwing.installApk(file.path, sha256: sha),
      throwsA(isA<StateError>()),
    );
    expect(installed, isEmpty);
    expect(await file.exists(), isFalse);
  });

  test('uses production manifest URL and silent installer arguments', () async {
    Uri? requested;
    final service = WindowsAppUpdateService(
      manifestFetcher: (uri) async {
        requested = uri;
        return _manifestJson();
      },
    );
    await service.fetchLatest();
    expect(WindowsAppUpdateService.defaultManifestUrl, 'https://latchapp.top/windows.json');
    expect(requested?.toString(), startsWith('https://latchapp.top/windows.json?t='));
    expect(WindowsAppUpdateService.silentInstallArgs, <String>[
      '/VERYSILENT',
      '/SUPPRESSMSGBOXES',
      '/NORESTART',
      '/CLOSEAPPLICATIONS',
      '/FORCECLOSEAPPLICATIONS',
    ]);
    expect(
      WindowsAppUpdateService.buildInstallArgs(relaunch: true),
      <String>[
        '/VERYSILENT',
        '/SUPPRESSMSGBOXES',
        '/NORESTART',
        '/CLOSEAPPLICATIONS',
        '/FORCECLOSEAPPLICATIONS',
        '/LATCH_RELAUNCH',
      ],
    );

    Uri? customRequested;
    final custom = WindowsAppUpdateService(
      manifestUrl: 'https://staging.latchapp.top/windows.json',
      manifestFetcher: (uri) async {
        customRequested = uri;
        return _manifestJson();
      },
    );
    await custom.fetchLatest();
    expect(customRequested?.host, 'staging.latchapp.top');
    expect(customRequested?.path, '/windows.json');
  });

  test('openUrl validates scheme before calling system launcher', () async {
    final opened = <String>[];
    final service = WindowsAppUpdateService(
      urlLauncher: (url) async {
        opened.add(url);
        return true;
      },
    );

    await expectLater(
      service.openUrl('file:///c:/windows/system32/calc.exe'),
      throwsA(isA<FormatException>()),
    );
    await expectLater(
      service.openUrl('https://'),
      throwsA(isA<FormatException>()),
    );
    expect(opened, isEmpty);

    await service.openUrl('https://latchapp.top');
    expect(opened, <String>['https://latchapp.top']);

    final rejecting = WindowsAppUpdateService(urlLauncher: (_) async => false);
    await expectLater(
      rejecting.openUrl('https://latchapp.top'),
      throwsA(isA<StateError>()),
    );
  });

  test('fetchLatest rejects non-HTTPS manifest URL', () async {
    var called = false;
    final service = WindowsAppUpdateService(
      manifestUrl: 'http://latchapp.top/windows.json',
      manifestFetcher: (_) async {
        called = true;
        return _manifestJson();
      },
    );
    await expectLater(
      service.fetchLatest(),
      throwsA(isA<FormatException>()),
    );
    expect(called, isFalse);
  });

  test('install triggers onInstallerLaunched callback after launch', () async {
    final dir = await _tempDir();
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final file = File('${dir.path}/setup.exe');
    final bytes = utf8.encode('installer');
    await file.writeAsBytes(bytes);
    final sha = await sha256HexOfFileFromBytes(bytes);
    var launchedCallbackCount = 0;
    final service = WindowsAppUpdateService(
      signatureVerifier: (_) async => true,
      installerLauncher: (_) async {},
      onInstallerLaunched: () => launchedCallbackCount++,
    );

    final status = await service.installApk(file.path, sha256: sha);
    expect(status, UpdateInstallStatus.started);
    expect(launchedCallbackCount, 1);
  });
}

Future<String> sha256HexOfFileFromBytes(List<int> bytes) async {
  final dir = await _tempDir();
  try {
    final file = File('${dir.path}/bytes.bin');
    await file.writeAsBytes(bytes);
    return await sha256HexOfFile(file);
  } finally {
    await dir.delete(recursive: true);
  }
}
