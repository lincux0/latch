import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show FlutterError, WidgetsBinding, WidgetsFlutterBinding, runApp;
import 'package:latch/app.dart';
import 'package:latch/bridge/api/session.dart' as bridge;
import 'package:latch/bridge/frb_generated.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:local_auth/local_auth.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final smokeMode = Platform.environment['LATCH_W0_SMOKE'] == '1';
  if (!smokeMode) {
    await RustLib.init();
    runApp(const ProviderScope(child: LatchApp()));
    return;
  }
  await _runW0Smoke();
}

Future<void> _runW0Smoke() async {
  final reportPath =
      Platform.environment['LATCH_W0_REPORT'] ??
      '${Directory.systemTemp.path}${Platform.pathSeparator}latch-w0-report.json';
  final flutterErrors = <String>[];
  final report = <String, Object?>{
    'platform': Platform.operatingSystem,
    'os_version': Platform.operatingSystemVersion,
    'timestamp': DateTime.now().toUtc().toIso8601String(),
  };

  report['rust'] = await _checkRustBridge();
  report['secure_storage'] = await _checkSecureStorage();
  report['windows_hello'] = await _checkWindowsHello();

  FlutterError.onError = (details) {
    flutterErrors.add(details.exceptionAsString());
  };

  var firstFrame = false;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    firstFrame = true;
  });
  runApp(const ProviderScope(child: LatchApp()));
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
  final renderOk = firstFrame && flutterErrors.isEmpty;
  report['page_render'] = <String, Object?>{
    'first_frame': firstFrame,
    'flutter_errors': flutterErrors,
    'ok': renderOk,
  };

  final ok =
      rust['ok'] == true &&
      storage['all_ok'] == true &&
      hello['plugin_callable'] == true &&
      hello['error'] == null &&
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

Future<Map<String, Object?>> _checkWindowsHello() async {
  final result = <String, Object?>{'plugin_callable': false};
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
  } catch (error) {
    result['error'] = error.toString();
  }
  return result;
}
