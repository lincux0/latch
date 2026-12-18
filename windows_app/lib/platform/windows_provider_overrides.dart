import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latch/core/platform/app_platform_policy.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/core/update/app_update.dart';

import 'windows_app_update_service.dart';
import 'windows_biometric_authenticator.dart';
import 'windows_platform_policy.dart';

ProviderScope buildWindowsProviderScope({
  required Widget child,
  WindowsBiometricAuthenticator? biometrics,
  AppUpdateService? updateService,
  SecureKeyValueStore? secureStore,
}) {
  return ProviderScope(
    overrides: [
      appPlatformPolicyProvider.overrideWithValue(windowsPlatformPolicy),
      biometricAuthenticatorProvider.overrideWithValue(
        biometrics ?? WindowsBiometricAuthenticator(),
      ),
      appUpdateServiceProvider.overrideWithValue(
        updateService ?? WindowsAppUpdateService(),
      ),
      if (secureStore != null)
        secureKeyValueStoreProvider.overrideWithValue(secureStore),
    ],
    child: child,
  );
}
