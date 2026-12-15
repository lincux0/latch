import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'biometric_authenticator.dart';
import 'credential_vault.dart';
import 'key_value_store.dart';

final secureKeyValueStoreProvider = Provider<SecureKeyValueStore>(
  (ref) => FlutterSecureKeyValueStore(),
);

final biometricAuthenticatorProvider = Provider<BiometricAuthenticator>(
  (ref) => LocalAuthBiometricAuthenticator(),
);

final credentialVaultProvider = Provider<CredentialVault>(
  (ref) => CredentialVault(
    ref.watch(secureKeyValueStoreProvider),
    ref.watch(biometricAuthenticatorProvider),
  ),
);
