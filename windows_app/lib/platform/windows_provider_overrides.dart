import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latch/core/platform/app_platform_policy.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/core/update/app_update.dart';

import 'windows_app_update_service.dart';
import 'windows_biometric_authenticator.dart';
import 'windows_platform_policy.dart';
import 'windows_store_update_service.dart';

ProviderScope buildWindowsProviderScope({
  required Widget child,
  WindowsBiometricAuthenticator? biometrics,
  AppUpdateService? updateService,
  SecureKeyValueStore? secureStore,
  bool? storeManagedUpdates,
}) {
  final storeManaged = storeManagedUpdates ?? kWindowsStoreBuild;
  return ProviderScope(
    overrides: [
      appPlatformPolicyProvider.overrideWithValue(
        storeManaged ? windowsStorePlatformPolicy : windowsPlatformPolicy,
      ),
      biometricAuthenticatorProvider.overrideWithValue(
        biometrics ?? WindowsBiometricAuthenticator(),
      ),
      appUpdateServiceProvider.overrideWithValue(
        updateService ??
            (storeManaged
                ? const WindowsStoreManagedUpdateService()
                : WindowsAppUpdateService()),
      ),
      if (secureStore != null)
        secureKeyValueStoreProvider.overrideWithValue(secureStore),
    ],
    child: child,
  );
}
