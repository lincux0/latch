import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/security/credential_vault.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/features/hosts/models/host_connection.dart';
import 'package:latch/features/hosts/models/host_profile.dart';
import 'package:latch/features/hosts/state/host_controllers.dart';

import '../../support/fakes.dart';

void main() {
  late InMemorySecureKeyValueStore store;
  late FakeBiometricAuthenticator biometrics;
  late FakeHostSessionGateway gateway;
  late ProviderContainer container;

  const host = HostProfile(
    id: 'host-1',
    name: '东京生产',
    host: '203.0.113.10',
    port: 22,
    username: 'deploy',
    osTag: 'Ubuntu 24.04',
  );
  const credential = HostCredential(
    authMethod: HostAuthMethod.password,
    secret: 'super-secret',
  );

  setUp(() {
    store = InMemorySecureKeyValueStore();
    biometrics = FakeBiometricAuthenticator();
    gateway = FakeHostSessionGateway();
    container = ProviderContainer(
      overrides: [
        secureKeyValueStoreProvider.overrideWithValue(store),
        biometricAuthenticatorProvider.overrideWithValue(biometrics),
        hostSessionGatewayProvider.overrideWithValue(gateway),
      ],
    );
  });

  tearDown(() {
    container.dispose();
  });

  Future<void> seedHost() async {
    await container.read(hostListProvider.future);
    await container
        .read(hostListProvider.notifier)
        .saveHost(profile: host, credential: credential);
  }

  test(
    'host CRUD persists profile, credential and trusted fingerprint',
    () async {
      await container.read(hostListProvider.future);
      final controller = container.read(hostListProvider.notifier);

      await controller.saveHost(profile: host, credential: credential);
      expect(container.read(hostListProvider).value!.single.name, '东京生产');

      final savedCredential = await container
          .read(credentialVaultProvider)
          .readCredential(host.id);
      expect(savedCredential?.secret, 'super-secret');
      expect(biometrics.authenticateCalls, 1);

      await controller.trustFingerprint(host.id, 'SHA256:trusted');
      final trusted = container.read(hostListProvider).value!.single;
      expect(trusted.knownFingerprint, 'SHA256:trusted');

      await controller.saveHost(
        profile: trusted.copyWith(osTag: 'Debian 12'),
        credential: null,
      );
      final updated = container.read(hostListProvider).value!.single;
      expect(updated.osTag, 'Debian 12');
      expect(updated.knownFingerprint, 'SHA256:trusted');

      await controller.deleteHost(host.id);
      expect(container.read(hostListProvider).value, isEmpty);
      expect(
        await container.read(credentialVaultProvider).readCredential(host.id),
        isNull,
      );
    },
  );

  test(
    'connect updates runtime with latency and fingerprint, disconnect resets',
    () async {
      await seedHost();
      final connection = container.read(hostConnectionProvider.notifier);
      final result = await connection.connect(host);

      expect(result.isConnected, isTrue);
      expect(result.fingerprint, 'SHA256:test-fingerprint');
      expect(gateway.connectCalls, ['host-1']);

      final runtime = container.read(hostConnectionProvider)['host-1']!;
      expect(runtime.status.phase, HostConnectionPhase.connected);
      expect(runtime.latencyMs, 42);
      expect(runtime.fingerprint, 'SHA256:test-fingerprint');
      expect(gateway.handshakeLatencyCalls, ['host-1']);

      await connection.disconnect('host-1');
      expect(gateway.disconnectCalls, ['host-1']);
      expect(
        container.read(hostConnectionProvider)['host-1']!.status.phase,
        HostConnectionPhase.disconnected,
      );
    },
  );

  test('reconnect updates latency from latest SSH handshake', () async {
    await seedHost();
    final connection = container.read(hostConnectionProvider.notifier);
    await connection.connect(host);
    expect(container.read(hostConnectionProvider)['host-1']!.latencyMs, 42);

    gateway.handshakeLatencyValue = 23;
    await connection.reconnectActiveHosts();
    final runtime = container.read(hostConnectionProvider)['host-1']!;
    expect(runtime.status.phase, HostConnectionPhase.connected);
    expect(runtime.latencyMs, 23);
    expect(gateway.handshakeLatencyCalls, ['host-1', 'host-1']);
  });

  test('connect failure surfaces backend reason in runtime state', () async {
    gateway.connectStates = <HostConnectionStatus>[
      const HostConnectionStatus.connecting(),
      const HostConnectionStatus.failed(reason: 'SSH authentication rejected'),
    ];
    await seedHost();
    final result = await container
        .read(hostConnectionProvider.notifier)
        .connect(host);

    expect(result.isConnected, isFalse);
    expect(result.error, 'SSH authentication rejected');
    final runtime = container.read(hostConnectionProvider)['host-1']!;
    expect(runtime.status.phase, HostConnectionPhase.failed);
    expect(runtime.status.reason, 'SSH authentication rejected');
  });

  test(
    'biometric denial blocks credential access before gateway connect',
    () async {
      await seedHost();
      biometrics.allowed = false;

      final result = await container
          .read(hostConnectionProvider.notifier)
          .connect(host);

      expect(result.isConnected, isFalse);
      expect(result.error, contains('生物识别'));
      expect(gateway.connectCalls, isEmpty);
      expect(
        container.read(hostConnectionProvider)['host-1']!.status.phase,
        HostConnectionPhase.failed,
      );
    },
  );

  test(
    'connectAll authenticates once and connects all pending hosts',
    () async {
      const secondHost = HostProfile(
        id: 'host-2',
        name: '欧洲节点',
        host: '203.0.113.20',
        port: 22,
        username: 'deploy',
        osTag: 'Debian 12',
      );
      await container.read(hostListProvider.future);
      final hostsController = container.read(hostListProvider.notifier);
      await hostsController.saveHost(profile: host, credential: credential);
      await hostsController.saveHost(
        profile: secondHost,
        credential: credential,
      );
      biometrics.authenticateCalls = 0;

      final result = await container
          .read(hostConnectionProvider.notifier)
          .connectAll(<HostProfile>[host, secondHost]);

      expect(result.error, isNull);
      expect(result.connectedCount, 2);
      expect(result.failedCount, 0);
      expect(biometrics.authenticateCalls, 1);
      expect(gateway.connectCalls.toSet(), <String>{'host-1', 'host-2'});
      final runtimes = container.read(hostConnectionProvider);
      expect(runtimes['host-1']!.status.phase, HostConnectionPhase.connected);
      expect(runtimes['host-2']!.status.phase, HostConnectionPhase.connected);
    },
  );

  test(
    'connectAll denies all hosts when single biometric check fails',
    () async {
      await container.read(hostListProvider.future);
      await container
          .read(hostListProvider.notifier)
          .saveHost(profile: host, credential: credential);
      biometrics.allowed = false;

      final result = await container
          .read(hostConnectionProvider.notifier)
          .connectAll(<HostProfile>[host]);

      expect(result.error, contains('生物识别'));
      expect(result.attempts, isEmpty);
      expect(gateway.connectCalls, isEmpty);
      expect(
        container.read(hostConnectionProvider)['host-1']?.status.phase,
        isNot(HostConnectionPhase.connected),
      );
    },
  );

  test(
    'foreground resume reconnects active hosts and coalesces concurrent calls',
    () async {
      await seedHost();
      final connection = container.read(hostConnectionProvider.notifier);
      await connection.connect(host);
      gateway.reconnectCompleter = Completer<HostConnectionStatus>();

      final first = connection.reconnectActiveHosts();
      final second = connection.reconnectActiveHosts();
      expect(identical(first, second), isTrue);

      expect(
        container.read(hostConnectionProvider)['host-1']!.status.phase,
        HostConnectionPhase.reconnecting,
      );
      expect(gateway.reconnectCalls, ['host-1']);

      gateway.reconnectCompleter!.complete(
        const HostConnectionStatus.connected(),
      );
      await first;
      expect(
        container.read(hostConnectionProvider)['host-1']!.status.phase,
        HostConnectionPhase.connected,
      );
    },
  );
}
