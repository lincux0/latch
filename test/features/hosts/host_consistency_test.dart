import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/security/credential_vault.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/features/hosts/data/host_repository.dart';
import 'package:latch/features/hosts/models/host_profile.dart';
import 'package:latch/features/hosts/state/host_controllers.dart';

import '../../support/fakes.dart';

class _FaultyStore implements SecureKeyValueStore {
  final InMemorySecureKeyValueStore inner = InMemorySecureKeyValueStore();
  final Set<String> failWriteKeys = <String>{};
  final Set<String> failDeletePrefixes = <String>{};

  Map<String, String> snapshot() => inner.snapshot();

  @override
  Future<bool> containsKey(String key) => inner.containsKey(key);

  @override
  Future<String?> read(String key) => inner.read(key);

  @override
  Future<void> write(String key, String value) async {
    if (failWriteKeys.remove(key)) {
      throw StateError('injected write failure: $key');
    }
    await inner.write(key, value);
  }

  @override
  Future<void> delete(String key) async {
    if (failDeletePrefixes.any(key.startsWith)) {
      throw StateError('injected delete failure: $key');
    }
    await inner.delete(key);
  }
}

void main() {
  const host = HostProfile(
    id: 'host-1',
    name: '东京生产',
    host: '203.0.113.10',
    port: 22,
    username: 'deploy',
    osTag: 'Ubuntu 24.04',
  );
  const secondHost = HostProfile(
    id: 'host-2',
    name: '欧洲节点',
    host: '203.0.113.20',
    port: 22,
    username: 'deploy',
    osTag: 'Debian 12',
  );
  const credential = HostCredential(
    authMethod: HostAuthMethod.password,
    secret: 'super-secret',
  );

  Future<bool> acceptHostKey(HostProfile host, String fingerprint) async =>
      true;

  test('failed host list write rolls back staged credential', () async {
    final store = _FaultyStore();
    final biometrics = FakeBiometricAuthenticator();
    final gateway = FakeHostSessionGateway();
    final container = ProviderContainer(
      overrides: [
        secureKeyValueStoreProvider.overrideWithValue(store),
        biometricAuthenticatorProvider.overrideWithValue(biometrics),
        hostSessionGatewayProvider.overrideWithValue(gateway),
      ],
    );
    addTearDown(container.dispose);
    await container.read(hostListProvider.future);
    final controller = container.read(hostListProvider.notifier);

    store.failWriteKeys.add('latch.hosts.v1');
    await expectLater(
      controller.saveHost(profile: host, credential: credential),
      throwsA(isA<StateError>()),
    );
    expect(container.read(hostListProvider).value, isEmpty);
    expect(
      store.snapshot().keys.where(
        (key) => key.startsWith('latch.credential.v2.'),
      ),
      isEmpty,
    );

    await controller.saveHost(profile: host, credential: credential);
    final saved = container.read(hostListProvider).value!.single;
    expect(saved.credentialRef, isNotNull);
    final secret = await container
        .read(credentialVaultProvider)
        .readCredential(host.id, reference: saved.credentialRef);
    expect(secret?.secret, 'super-secret');
  });

  test('concurrent host writes serialize without losing changes', () async {
    final store = _FaultyStore();
    final biometrics = FakeBiometricAuthenticator();
    final gateway = FakeHostSessionGateway();
    final container = ProviderContainer(
      overrides: [
        secureKeyValueStoreProvider.overrideWithValue(store),
        biometricAuthenticatorProvider.overrideWithValue(biometrics),
        hostSessionGatewayProvider.overrideWithValue(gateway),
      ],
    );
    addTearDown(container.dispose);
    await container.read(hostListProvider.future);
    final controller = container.read(hostListProvider.notifier);

    await Future.wait([
      controller.saveHost(profile: host, credential: credential),
      controller.saveHost(profile: secondHost, credential: credential),
    ]);
    final hosts = container.read(hostListProvider).value!;
    expect(hosts.map((h) => h.id).toSet(), <String>{'host-1', 'host-2'});
    expect(hosts.every((h) => h.credentialRef != null), isTrue);

    final current = hosts.firstWhere((h) => h.id == host.id);
    await Future.wait([
      controller.trustFingerprint(host.id, 'SHA256:concurrent'),
      controller.saveHost(
        profile: current.copyWith(name: '并发重命名'),
        credential: null,
      ),
    ]);
    final updated = container
        .read(hostListProvider)
        .value!
        .firstWhere((h) => h.id == host.id);
    expect(updated.name, '并发重命名');
    expect(updated.knownFingerprint, 'SHA256:concurrent');
    expect(updated.credentialRef, current.credentialRef);
  });

  test(
    'delete removes host first and retries failed credential cleanup',
    () async {
      final store = _FaultyStore();
      final biometrics = FakeBiometricAuthenticator();
      final gateway = FakeHostSessionGateway();
      final container = ProviderContainer(
        overrides: [
          secureKeyValueStoreProvider.overrideWithValue(store),
          biometricAuthenticatorProvider.overrideWithValue(biometrics),
          hostSessionGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(container.dispose);
      await container.read(hostListProvider.future);
      final controller = container.read(hostListProvider.notifier);
      await controller.saveHost(profile: host, credential: credential);
      expect(
        store.snapshot().keys.any((k) => k.startsWith('latch.credential.v2.')),
        isTrue,
      );

      store.failDeletePrefixes.add('latch.credential.v2.');
      await controller.deleteHost(host.id);
      expect(container.read(hostListProvider).value, isEmpty);
      expect(await HostRepository(store).loadHosts(), isEmpty);
      expect(
        store.snapshot().containsKey('latch.credential.cleanup.v1'),
        isTrue,
      );

      store.failDeletePrefixes.clear();
      await container.read(credentialVaultProvider).retryPendingDeletions();
      expect(
        store.snapshot().keys.where(
          (k) => k.startsWith('latch.credential.v2.'),
        ),
        isEmpty,
      );
      expect(
        store.snapshot().containsKey('latch.credential.cleanup.v1'),
        isFalse,
      );
    },
  );

  test('legacy credential migrates with backup and still connects', () async {
    final store = InMemorySecureKeyValueStore();
    final biometrics = FakeBiometricAuthenticator();
    final gateway = FakeHostSessionGateway();
    await HostRepository(store).saveHosts(<HostProfile>[host]);
    await CredentialVault(
      store,
      biometrics,
    ).saveCredential(host.id, credential);
    final originalRaw = store.snapshot()['latch.hosts.v1'];

    final container = ProviderContainer(
      overrides: [
        secureKeyValueStoreProvider.overrideWithValue(store),
        biometricAuthenticatorProvider.overrideWithValue(biometrics),
        hostSessionGatewayProvider.overrideWithValue(gateway),
      ],
    );
    addTearDown(container.dispose);
    final hosts = await container.read(hostListProvider.future);
    final migrated = hosts.single;
    expect(migrated.credentialRef, isNotNull);
    expect(store.snapshot()[HostRepository.migrationBackupKey], originalRaw);
    expect(
      store.snapshot().containsKey('latch.credential.v1.${host.id}'),
      isFalse,
    );
    final loaded = await container
        .read(credentialVaultProvider)
        .readCredential(host.id, reference: migrated.credentialRef);
    expect(loaded?.secret, 'super-secret');

    final result = await container
        .read(hostConnectionProvider.notifier)
        .connect(host, confirmHostKey: acceptHostKey);
    expect(result.isConnected, isTrue);
    expect(gateway.connectCalls, ['host-1']);
    expect(biometrics.authenticateCalls, 2);
  });

  test('deleteHost also removes persisted Agent last-viewed pointer', () async {
    final store = InMemorySecureKeyValueStore();
    final biometrics = FakeBiometricAuthenticator();
    await HostRepository(store).saveHosts(<HostProfile>[host]);
    await store.write(
      'latch.agent.last_viewed.v1.${host.id}',
      '{"source":"opencode","sessionId":"ses_1"}',
    );

    final container = ProviderContainer(
      overrides: [
        secureKeyValueStoreProvider.overrideWithValue(store),
        biometricAuthenticatorProvider.overrideWithValue(biometrics),
      ],
    );
    addTearDown(container.dispose);
    await container.read(hostListProvider.future);
    await container.read(hostListProvider.notifier).deleteHost(host.id);

    expect(
      store.snapshot().containsKey('latch.agent.last_viewed.v1.${host.id}'),
      isFalse,
    );
  });
}
