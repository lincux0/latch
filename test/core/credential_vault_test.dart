import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/security/credential_vault.dart';
import 'package:latch/core/security/key_value_store.dart';

import '../support/fakes.dart';

class _SpySecureKeyValueStore implements SecureKeyValueStore {
  final Map<String, String> values = <String, String>{};
  final List<String> readKeys = <String>[];
  final List<String> containsKeys = <String>[];

  @override
  Future<bool> containsKey(String key) async {
    containsKeys.add(key);
    return values.containsKey(key);
  }

  @override
  Future<String?> read(String key) async {
    readKeys.add(key);
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

void main() {
  const credential = HostCredential(
    authMethod: HostAuthMethod.password,
    secret: 'super-secret',
  );

  test('biometric denial never reads stored credential values', () async {
    final store = _SpySecureKeyValueStore();
    final biometrics = FakeBiometricAuthenticator(allowed: false);
    final vault = CredentialVault(store, biometrics);
    await vault.saveCredential('host-1', credential);
    store.readKeys.clear();

    await expectLater(
      vault.readCredential('host-1'),
      throwsA(isA<CredentialAccessDeniedException>()),
    );
    await expectLater(
      vault.readCredentials(<String>['host-1', 'host-2']),
      throwsA(isA<CredentialAccessDeniedException>()),
    );

    expect(biometrics.authenticateCalls, 2);
    expect(store.readKeys, isEmpty);
  });

  test(
    'batch credentials authenticate once and read values afterwards',
    () async {
      final store = _SpySecureKeyValueStore();
      final biometrics = FakeBiometricAuthenticator();
      final vault = CredentialVault(store, biometrics);
      await vault.saveCredential('host-1', credential);
      await vault.saveCredential('host-2', credential);
      store.readKeys.clear();
      biometrics.authenticateCalls = 0;

      final credentials = await vault.readCredentials(<String>[
        'host-1',
        'host-2',
        'missing',
      ]);

      expect(biometrics.authenticateCalls, 1);
      expect(credentials.keys.toSet(), <String>{'host-1', 'host-2'});
      expect(credentials['host-1']!.secret, 'super-secret');
      expect(store.readKeys, <String>[
        'latch.credential.v1.host-1',
        'latch.credential.v1.host-2',
      ]);
    },
  );

  test('missing credential returns null without biometric prompt', () async {
    final store = _SpySecureKeyValueStore();
    final biometrics = FakeBiometricAuthenticator();
    final vault = CredentialVault(store, biometrics);

    final result = await vault.readCredential('missing');

    expect(result, isNull);
    expect(biometrics.authenticateCalls, 0);
    expect(store.readKeys, isEmpty);
  });
}
