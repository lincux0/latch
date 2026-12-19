import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:latch/app.dart';
import 'package:latch/bridge/api/session.dart' as bridge;
import 'package:latch/bridge/frb_generated.dart';
import 'package:latch/core/security/credential_vault.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/update/app_update.dart';
import 'package:latch/features/hosts/data/host_session_gateway.dart';
import 'package:latch/features/hosts/models/host_connection.dart';
import 'package:latch/features/hosts/models/host_profile.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart'
    show FlutterError, WidgetsBinding, WidgetsFlutterBinding, runApp;

import 'platform/windows_app_update_service.dart';
import 'platform/windows_biometric_authenticator.dart';
import 'platform/windows_platform_bridge.dart';
import 'platform/windows_platform_policy.dart' show kWindowsStoreBuild;
import 'platform/windows_provider_overrides.dart';
import 'platform/windows_store_update_service.dart';

const bool kWindowsEnableSmoke = bool.fromEnvironment('LATCH_ENABLE_SMOKE');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final biometrics = WindowsBiometricAuthenticator();
  var packageFullName = '';
  try {
    packageFullName = await const WindowsPlatformBridge().getPackageFullName();
  } catch (_) {
    // Native bridge may not be ready yet; the compile-time Store flag still wins.
  }
  final storeManaged = kWindowsStoreBuild || packageFullName.isNotEmpty;
  final smokeMode =
      kWindowsEnableSmoke && Platform.environment['LATCH_W0_SMOKE'] == '1';
  final AppUpdateService updateService = storeManaged
      ? const WindowsStoreManagedUpdateService()
      : WindowsAppUpdateService(
          relaunchAfterInstall: !smokeMode,
          onInstallerLaunched: smokeMode
              ? null
              : () => Timer(const Duration(milliseconds: 250), () => exit(0)),
        );
  if (!smokeMode) {
    await RustLib.init();
    runApp(
      buildWindowsProviderScope(
        biometrics: biometrics,
        updateService: updateService,
        storeManagedUpdates: storeManaged,
        child: const LatchApp(),
      ),
    );
    return;
  }
  await _runSmoke(biometrics, updateService);
}

Future<void> _runSmoke(
  WindowsBiometricAuthenticator biometrics,
  AppUpdateService updateService,
) async {
  final reportPath =
      Platform.environment['LATCH_W0_REPORT'] ??
      '${Directory.systemTemp.path}${Platform.pathSeparator}latch-w0-report.json';
  final flutterErrors = <String>[];
  final storeManaged = updateService is WindowsStoreManagedUpdateService;
  final report = <String, Object?>{
    'platform': Platform.operatingSystem,
    'store_build': kWindowsStoreBuild,
    'store_managed': storeManaged,
    'os_version': Platform.operatingSystemVersion,
    'timestamp': DateTime.now().toUtc().toIso8601String(),
  };

  report['rust'] = await _checkRustBridge();
  report['secure_storage'] = await _checkSecureStorage();
  report['windows_hello'] = await _checkWindowsHello(biometrics);
  report['credential_gate'] = await _checkCredentialGate(biometrics);
  report['credential_persistence'] = await _checkCredentialPersistence();
  report['native_bridge'] = await _checkNativeBridge(
    storeManaged: storeManaged,
  );
  report['update_flow'] = storeManaged
      ? <String, Object?>{
          'configured': false,
          'ok': true,
          'store_managed': true,
        }
      : await _checkUpdateFlow();
  report['store_update_policy'] = await _checkStoreUpdatePolicy(updateService);
  report['ssh_connection'] = await _checkSshConnection();
  report['windows_update_service_configured'] =
      updateService is WindowsAppUpdateService;
  report['store_managed_update_service'] = storeManaged;

  FlutterError.onError = (details) {
    flutterErrors.add(details.exceptionAsString());
  };

  var firstFrame = false;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    firstFrame = true;
  });
  runApp(
    buildWindowsProviderScope(
      biometrics: biometrics,
      updateService: updateService,
      storeManagedUpdates: storeManaged,
      child: const LatchApp(),
    ),
  );
  try {
    await WidgetsBinding.instance.endOfFrame.timeout(
      const Duration(seconds: 20),
    );
  } catch (error) {
    flutterErrors.add('first frame timeout: $error');
  }
  await Future<void>.delayed(const Duration(milliseconds: 800));

  final rust = report['rust']! as Map<String, Object?>;
  final storage = report['secure_storage']! as Map<String, Object?>;
  final hello = report['windows_hello']! as Map<String, Object?>;
  final gate = report['credential_gate']! as Map<String, Object?>;
  final persistence = report['credential_persistence']! as Map<String, Object?>;
  final nativeBridge = report['native_bridge']! as Map<String, Object?>;
  final updateFlow = report['update_flow']! as Map<String, Object?>;
  final storeUpdatePolicy =
      report['store_update_policy']! as Map<String, Object?>;
  final ssh = report['ssh_connection']! as Map<String, Object?>;
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final physicalSize = view.physicalSize;
  final pixelRatio = view.devicePixelRatio;
  final viewport = <String, Object?>{
    'physical_width': physicalSize.width,
    'physical_height': physicalSize.height,
    'device_pixel_ratio': pixelRatio,
    'logical_width': pixelRatio > 0 ? physicalSize.width / pixelRatio : 0,
    'logical_height': pixelRatio > 0 ? physicalSize.height / pixelRatio : 0,
  };
  final renderOk =
      firstFrame &&
      flutterErrors.isEmpty &&
      physicalSize.width > 0 &&
      physicalSize.height > 0;
  report['page_render'] = <String, Object?>{
    'first_frame': firstFrame,
    'flutter_errors': flutterErrors,
    'viewport': viewport,
    'ok': renderOk,
  };

  final persistenceOk =
      persistence['configured'] != true || persistence['ok'] == true;
  final sshOk = ssh['configured'] != true || ssh['ok'] == true;
  final ok =
      rust['ok'] == true &&
      storage['all_ok'] == true &&
      hello['ok'] == true &&
      gate['ok'] == true &&
      persistenceOk &&
      nativeBridge['ok'] == true &&
      (!kWindowsStoreBuild || storeManaged) &&
      (storeUpdatePolicy['configured'] != true ||
          storeUpdatePolicy['ok'] == true) &&
      (updateFlow['configured'] != true || updateFlow['ok'] == true) &&
      sshOk &&
      renderOk;
  report['ok'] = ok;

  try {
    await File(
      reportPath,
    ).writeAsString(const JsonEncoder.withIndent('  ').convert(report));
  } catch (_) {
    // Process exit code still reports the result if the report cannot be saved.
  }
  exit(ok ? 0 : 2);
}

Future<Map<String, Object?>> _checkRustBridge() async {
  final result = <String, Object?>{'ok': false};
  try {
    await RustLib.init();
    result['init'] = true;
  } catch (error) {
    result['init'] = false;
    result['init_error'] = error.toString();
    return result;
  }
  try {
    final safe = bridge.evaluateCommandRisk(command: 'ls -la');
    final dangerous = bridge.evaluateCommandRisk(command: 'rm -rf /');
    result['safe_level'] = safe.level.name;
    result['dangerous_level'] = dangerous.level.name;
    result['ok'] =
        safe.level.name == 'safeReadOnly' &&
        dangerous.level.name != 'safeReadOnly';
  } catch (error) {
    result['ffi_error'] = error.toString();
  }
  return result;
}

String _pseudoPrivateKey(int targetLength) {
  const header = '-----BEGIN OPENSSH PRIVATE KEY-----\n';
  const footer = '-----END OPENSSH PRIVATE KEY-----\n';
  const alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  final buffer = StringBuffer(header);
  var bodyIndex = 0;
  while (buffer.length + footer.length < targetLength) {
    if (bodyIndex > 0 &&
        bodyIndex % 70 == 0 &&
        buffer.length + 1 + footer.length <= targetLength) {
      buffer.write('\n');
    }
    if (buffer.length + footer.length >= targetLength) {
      break;
    }
    buffer.write(alphabet[(bodyIndex * 17 + 5) % alphabet.length]);
    bodyIndex++;
  }
  final remaining = targetLength - buffer.length - footer.length;
  if (remaining > 0) {
    buffer.write(List<String>.filled(remaining, 'A').join());
  }
  buffer.write(footer);
  return buffer.toString();
}

Future<Map<String, Object?>> _checkSecureStorage() async {
  final store = FlutterSecureKeyValueStore();
  final results = <Object?>[];
  var allOk = true;
  final prefix = 'latch.w0.${DateTime.now().microsecondsSinceEpoch}';
  final createdKeys = <String>[];
  for (final size in <int>[4096, 16384]) {
    final key = '$prefix.$size';
    createdKeys.add(key);
    try {
      final value = _pseudoPrivateKey(size);
      await store.write(key, value);
      final read = await store.read(key);
      final contained = await store.containsKey(key);
      await store.delete(key);
      final deleted = !await store.containsKey(key);
      final matches = read == value && value.length == size;
      final ok = matches && contained && deleted;
      if (!ok) {
        allOk = false;
      }
      results.add(<String, Object?>{
        'size': size,
        'written_chars': value.length,
        'read_chars': read?.length,
        'matches': matches,
        'contains': contained,
        'deleted': deleted,
        'ok': ok,
      });
    } catch (error) {
      allOk = false;
      results.add(<String, Object?>{
        'size': size,
        'error': error.toString(),
        'ok': false,
      });
    }
  }
  for (final key in createdKeys) {
    try {
      await store.delete(key);
    } catch (_) {
      // Best-effort cleanup only.
    }
  }
  return <String, Object?>{'checks': results, 'all_ok': allOk};
}

Future<Map<String, Object?>> _checkWindowsHello(
  WindowsBiometricAuthenticator adapter,
) async {
  final result = <String, Object?>{'plugin_callable': false, 'ok': false};
  try {
    final auth = LocalAuthentication();
    final supported = await auth.isDeviceSupported();
    final biometrics = await auth.getAvailableBiometrics();
    result['plugin_callable'] = true;
    result['is_device_supported'] = supported;
    result['can_check_biometrics'] = await auth.canCheckBiometrics;
    result['available_biometrics'] = <String>[
      for (final type in biometrics) type.name,
    ];
    result['authenticate_tested'] = false;
    final adapterAvailable = await adapter.isAvailable();
    final message = adapter.lastFailureMessage ?? '';
    result['adapter_available'] = adapterAvailable;
    result['adapter_failure_message'] = adapter.lastFailureMessage;
    result['ok'] =
        adapterAvailable ||
        (message.contains('Windows Hello') && message.contains('Windows 设置'));
  } catch (error) {
    result['error'] = error.toString();
  }
  return result;
}

Future<Map<String, Object?>> _checkCredentialGate(
  WindowsBiometricAuthenticator biometrics,
) async {
  const hostId = 'w2-gate-host';
  final store = FlutterSecureKeyValueStore();
  final vault = CredentialVault(store, biometrics);
  final reference = vault.newReference();
  final result = <String, Object?>{'ok': false};
  try {
    await vault.saveCredential(
      hostId,
      const HostCredential(
        authMethod: HostAuthMethod.password,
        secret: 'w2-gate-secret',
      ),
      reference: reference,
    );
    final available = await biometrics.isAvailable();
    result['available'] = available;
    if (available) {
      final plain = await CredentialVault(
        store,
        biometrics,
        requireBiometric: false,
      ).readCredential(hostId, reference: reference);
      final saved = plain?.secret == 'w2-gate-secret';
      result['interactive_skipped'] = true;
      result['saved'] = saved;
      result['ok'] = saved;
      return result;
    }
    try {
      await vault.readCredential(
        hostId,
        reason: 'W2 smoke credential gate',
        reference: reference,
      );
      result['denied'] = false;
      result['error'] = 'credential unexpectedly readable without Windows Hello';
    } on CredentialAccessDeniedException catch (error) {
      final message = error.message;
      result['denied'] = true;
      result['message'] = message;
      result['ok'] =
          message.contains('Windows Hello') && message.contains('Windows 设置');
    }
  } catch (error) {
    result['error'] = error.toString();
  } finally {
    try {
      await vault.deleteCredentialBestEffort(hostId, reference: reference);
    } catch (_) {}
  }
  return result;
}

Future<Map<String, Object?>> _checkCredentialPersistence() async {
  final action = Platform.environment['LATCH_W2_PERSIST_ACTION'] ?? '';
  if (action.isEmpty) {
    return <String, Object?>{'configured': false, 'ok': true};
  }
  final marker = Platform.environment['LATCH_W2_PERSIST_MARKER'] ?? '';
  if (marker.isEmpty) {
    return <String, Object?>{
      'configured': true,
      'ok': false,
      'error': 'missing LATCH_W2_PERSIST_MARKER',
    };
  }
  const hostId = 'w2-persist-host';
  const reference = 'w2-persist';
  final store = FlutterSecureKeyValueStore();
  final vault = CredentialVault(
    store,
    WindowsBiometricAuthenticator(),
    requireBiometric: false,
  );
  final result = <String, Object?>{
    'configured': true,
    'action': action,
    'ok': false,
  };
  try {
    if (action == 'write') {
      await vault.saveCredential(
        hostId,
        HostCredential(authMethod: HostAuthMethod.password, secret: marker),
        reference: reference,
      );
      result['written'] = true;
      result['ok'] = true;
    } else if (action == 'verify') {
      final credential = await vault.readCredential(
        hostId,
        reason: 'W2 smoke persistence verification',
        reference: reference,
      );
      final matches = credential?.secret == marker;
      result['matches'] = matches;
      result['ok'] = matches;
    } else {
      result['error'] = 'unknown action: $action';
    }
  } catch (error) {
    result['error'] = error.toString();
  } finally {
    if (action == 'verify') {
      try {
        await vault.deleteCredentialBestEffort(hostId, reference: reference);
      } catch (_) {}
    }
  }
  return result;
}

Future<Map<String, Object?>> _checkNativeBridge({
  required bool storeManaged,
}) async {
  const bridge = WindowsPlatformBridge();
  final result = <String, Object?>{
    'verify_authenticode_callable': false,
    'ok': false,
  };
  try {
    final verified = await bridge.verifyAuthenticode(
      Platform.resolvedExecutable,
    );
    result['verify_authenticode_callable'] = true;
    result['current_exe_verified'] = verified;
    result['unsigned_exe_rejected'] = !verified;
    final packageFullName = await bridge.getPackageFullName();
    result['package_full_name'] = packageFullName;
    result['packaged'] = packageFullName.isNotEmpty;
    final opened = await bridge.openUrl('not-http://invalid');
    result['invalid_url_rejected'] = !opened;

    final installerPath =
        Platform.environment['LATCH_W4_INSTALLER_PATH'] ?? '';
    final expectSigned =
        Platform.environment['LATCH_W4_EXPECT_SIGNED'] == '1';
    result['expected_signed'] = expectSigned;
    var installerVerified = true;
    if (installerPath.isNotEmpty) {
      installerVerified = await bridge.verifyAuthenticode(installerPath);
      result['installer_verified'] = installerVerified;
    }
    var unsignedRejected = true;
    if (expectSigned) {
      final unsignedFile = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}'
        'latch-w4-unsigned-${DateTime.now().microsecondsSinceEpoch}.bin',
      );
      try {
        await unsignedFile.writeAsString('unsigned test payload', flush: true);
        final unsignedVerified = await bridge.verifyAuthenticode(
          unsignedFile.path,
        );
        unsignedRejected = !unsignedVerified;
        result['unsigned_file_verified'] = unsignedVerified;
        result['unsigned_file_rejected'] = unsignedRejected;
      } finally {
        try {
          if (await unsignedFile.exists()) {
            await unsignedFile.delete();
          }
        } catch (_) {}
      }
    }
    result['ok'] =
        !opened &&
        (!storeManaged || packageFullName.isNotEmpty) &&
        (!expectSigned ||
            (verified && installerVerified && unsignedRejected));
  } catch (error) {
    result['error'] = error.toString();
  }
  return result;
}

Future<Map<String, Object?>> _checkStoreUpdatePolicy(
  AppUpdateService updateService,
) async {
  if (!kWindowsStoreBuild &&
      updateService is! WindowsStoreManagedUpdateService) {
    return <String, Object?>{'configured': false, 'ok': true};
  }
  const release = AppRelease(
    version: '1.2.9.2',
    apkUrl: 'https://example.invalid/Latch-Setup-x64.exe',
    sha256: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  );
  final result = <String, Object?>{
    'configured': true,
    'store_service': updateService is WindowsStoreManagedUpdateService,
    'ok': false,
  };
  try {
    final latest = await updateService.fetchLatest();
    result['fetch_latest_null'] = latest == null;
    var downloadRejected = false;
    try {
      await updateService.downloadApk(release);
    } on UnsupportedError {
      downloadRejected = true;
    }
    result['download_rejected'] = downloadRejected;
    var installRejected = false;
    try {
      await updateService.installApk(release.apkUrl);
    } on UnsupportedError {
      installRejected = true;
    }
    result['install_rejected'] = installRejected;
    result['ok'] =
        updateService is WindowsStoreManagedUpdateService &&
        latest == null &&
        downloadRejected &&
        installRejected;
  } catch (error) {
    result['error'] = error.toString();
  }
  return result;
}

Future<Map<String, Object?>> _checkUpdateFlow() async {
  final manifestUrl =
      Platform.environment['LATCH_W4_UPDATE_MANIFEST_URL'] ?? '';
  if (manifestUrl.isEmpty) {
    return <String, Object?>{'configured': false, 'ok': true};
  }
  final expectedVersion =
      Platform.environment['LATCH_W4_EXPECT_VERSION'] ?? '';
  final expectedInstallExe =
      Platform.environment['LATCH_W4_EXPECTED_INSTALL_EXE'] ?? '';
  final autoInstall = Platform.environment['LATCH_W4_AUTO_INSTALL'] == '1';
  const bridge = WindowsPlatformBridge();
  final tempDir = await Directory.systemTemp.createTemp('latch-w4-update-');
  final result = <String, Object?>{'configured': true, 'ok': false};
  try {
    final captured = <String>[];
    final progress = <double>[];
    final service = WindowsAppUpdateService(
      manifestUrl: manifestUrl,
      updatesDirectory: tempDir.path,
      signatureVerifier: bridge.verifyAuthenticode,
      installerLauncher: (path) async => captured.add(path),
    );
    final release = await service.fetchLatest();
    if (release == null) {
      throw StateError('Windows update manifest returned no release');
    }
    result['version'] = release.version;
    result['version_matches'] =
        expectedVersion.isEmpty || release.version == expectedVersion;
    final path = await service.downloadApk(
      release,
      onProgress: progress.add,
    );
    final downloaded = File(path);
    final actualSha = await sha256HexOfFile(downloaded);
    final actualSize = await downloaded.length();
    result['sha256'] = release.sha256;
    result['actual_sha256'] = actualSha;
    result['size'] = actualSize;
    result['sha_matches'] = actualSha == release.sha256;
    result['progress_complete'] = progress.isNotEmpty && progress.last == 1;

    final tampered = File('${downloaded.path}.tampered');
    final bytes = await downloaded.readAsBytes();
    final modified = List<int>.from(bytes);
    modified[modified.length ~/ 2] ^= 0xFF;
    await tampered.writeAsBytes(modified, flush: true);
    var tamperRejected = false;
    var tamperError = '';
    try {
      await service.installApk(tampered.path, sha256: release.sha256);
    } catch (error) {
      tamperRejected =
          !await tampered.exists() &&
          error.toString().contains('SHA-256');
      tamperError = error.toString();
    }
    result['tampered_rejected'] = tamperRejected;
    result['tamper_error'] = tamperError;

    final installerVerified = await bridge.verifyAuthenticode(downloaded.path);
    result['installer_verified'] = installerVerified;
    final status = await service.installApk(
      downloaded.path,
      sha256: release.sha256,
    );
    result['stub_launch_started'] = status == UpdateInstallStatus.started;
    result['stub_launcher_captured'] =
        captured.length == 1 && captured.single == downloaded.path;

    var autoOk = true;
    if (autoInstall) {
      if (expectedInstallExe.isEmpty) {
        throw StateError('missing LATCH_W4_EXPECTED_INSTALL_EXE');
      }
      final installedService = WindowsAppUpdateService(
        signatureVerifier: bridge.verifyAuthenticode,
      );
      final installedStatus = await installedService.installApk(
        downloaded.path,
        sha256: release.sha256,
      );
      result['auto_update_launched'] =
          installedStatus == UpdateInstallStatus.started;
      var installedPresent = false;
      for (var i = 0; i < 120; i++) {
        if (await File(expectedInstallExe).exists()) {
          installedPresent = true;
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      result['installed_exe_present'] = installedPresent;
      result['expected_install_exe'] = expectedInstallExe;
      autoOk =
          installedPresent &&
          installedStatus == UpdateInstallStatus.started;
    }
    result['ok'] =
        result['version_matches'] == true &&
        result['sha_matches'] == true &&
        result['progress_complete'] == true &&
        tamperRejected &&
        installerVerified &&
        result['stub_launch_started'] == true &&
        result['stub_launcher_captured'] == true &&
        autoOk;
  } catch (error) {
    result['error'] = error.toString();
  } finally {
    try {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    } catch (_) {}
  }
  return result;
}

Future<Map<String, Object?>> _checkSshConnection() async {
  final rawPort = Platform.environment['LATCH_W2_SSH_PORT'] ?? '';
  if (rawPort.isEmpty) {
    return <String, Object?>{'configured': false, 'ok': true};
  }
  final port = int.tryParse(rawPort);
  final result = <String, Object?>{
    'configured': true,
    'port': port,
    'ok': false,
  };
  if (port == null || port <= 0) {
    result['error'] = 'invalid LATCH_W2_SSH_PORT: $rawPort';
    return result;
  }
  final username = Platform.environment['LATCH_W2_SSH_USER'] ?? 'latch';
  final password =
      Platform.environment['LATCH_W2_SSH_PASSWORD'] ?? 'latch-test-pass';
  final gateway = RustHostSessionGateway();
  var host = HostProfile(
    id: 'w2-ssh-smoke',
    name: 'W2 loopback SSH',
    host: '127.0.0.1',
    port: port,
    username: username,
    osTag: 'Linux',
  );
  try {
    final probe = await gateway.probeHostKey(host).timeout(
      const Duration(seconds: 15),
    );
    result['fingerprint'] = probe.fingerprint;
    result['probe_ok'] = probe.fingerprint.isNotEmpty;
    host = host.copyWith(knownFingerprint: probe.fingerprint);
    final status = await gateway
        .connect(
          host: host,
          credential: HostCredential(
            authMethod: HostAuthMethod.password,
            secret: password,
          ),
        )
        .firstWhere(
          (value) =>
              value.phase == HostConnectionPhase.connected ||
              value.phase == HostConnectionPhase.failed,
        )
        .timeout(const Duration(seconds: 20));
    result['phase'] = status.phase.name;
    result['reason'] = status.reason;
    result['connected'] = status.phase == HostConnectionPhase.connected;
    result['ok'] =
        result['probe_ok'] == true && status.phase == HostConnectionPhase.connected;
  } catch (error) {
    result['error'] = error.toString();
  } finally {
    try {
      await gateway.removeHost('w2-ssh-smoke');
    } catch (_) {}
  }
  return result;
}
