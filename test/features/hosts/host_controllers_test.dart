import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/security/credential_vault.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/features/hosts/data/host_repository.dart';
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

  Future<bool> acceptHostKey(HostProfile candidate, String fingerprint) async {
    return true;
  }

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

      final savedHost = container.read(hostListProvider).value!.single;
      final savedCredential = await container
          .read(credentialVaultProvider)
          .readCredential(host.id, reference: savedHost.credentialRef);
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

  test('corrupt host storage surfaces error and blocks overwrite', () async {
    const raw = '{"not":"a-list"}';
    await store.write('latch.hosts.v1', raw);

    await expectLater(
      HostRepository(store).loadHosts(),
      throwsA(isA<HostRepositoryCorruptedException>()),
    );
    final subscription = container.listen(hostListProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    final state = container.read(hostListProvider);
    expect(state.hasError, isTrue);
    expect(state.error, isA<HostRepositoryCorruptedException>());
    expect(store.snapshot()['latch.hosts.v1'], raw);
    await expectLater(
      container
          .read(hostListProvider.notifier)
          .saveHost(profile: host, credential: null),
      throwsA(isA<StateError>()),
    );
    expect(store.snapshot()['latch.hosts.v1'], raw);
    subscription.close();
  });

  test(
    'partially corrupt host list keeps valid hosts and raw backup',
    () async {
      final raw = jsonEncode(<Object?>[
        host.toJson(),
        <String, Object?>{'id': 123, 'name': 'broken'},
      ]);
      await store.write('latch.hosts.v1', raw);

      final hosts = await HostRepository(store).loadHosts();

      expect(hosts.single.id, host.id);
      expect(store.snapshot()[HostRepository.recoveryKey], raw);
      expect(store.snapshot()['latch.hosts.v1'], raw);
    },
  );

  test('saveHost is blocked while host list is still loading', () async {
    final notifier = container.read(hostListProvider.notifier);

    await expectLater(
      notifier.saveHost(profile: host, credential: null),
      throwsA(isA<StateError>()),
    );
    expect(store.snapshot()['latch.hosts.v1'], isNull);
  });

  test(
    'connect updates runtime with latency and fingerprint, disconnect resets',
    () async {
      await seedHost();
      final connection = container.read(hostConnectionProvider.notifier);
      final result = await connection.connect(
        host,
        confirmHostKey: acceptHostKey,
      );

      expect(result.isConnected, isTrue);
      expect(result.fingerprint, 'SHA256:test-fingerprint');
      expect(gateway.connectCalls, ['host-1']);
      expect(gateway.probeCalls.single.hostId, 'host-1');
      expect(gateway.connectFingerprints.single, 'SHA256:test-fingerprint');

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

  test('removeHost clears runtime and cancels pending reconnect', () async {
    await seedHost();
    final connection = container.read(hostConnectionProvider.notifier);
    await connection.connect(host, confirmHostKey: acceptHostKey);
    final reconnectResult = Completer<HostConnectionStatus>();
    gateway.reconnectCompleter = reconnectResult;

    final resumeFuture = connection.reconnectActiveHosts();
    await Future<void>.delayed(Duration.zero);
    expect(gateway.reconnectCalls, ['host-1']);

    await connection.removeHost(host.id);
    expect(gateway.removedHosts, ['host-1']);
    expect(
      container.read(hostConnectionProvider).containsKey('host-1'),
      isFalse,
    );

    gateway.reconnectCompleter = null;
    reconnectResult.complete(const HostConnectionStatus.connected());
    await resumeFuture;
    expect(
      container.read(hostConnectionProvider).containsKey('host-1'),
      isFalse,
    );
  });

  test('refreshHandshakeLatency updates runtime from latest handshake value', () async {
    await seedHost();
    final connection = container.read(hostConnectionProvider.notifier);
    await connection.connect(host, confirmHostKey: acceptHostKey);
    expect(container.read(hostConnectionProvider)['host-1']!.latencyMs, 42);

    gateway.handshakeLatencyValue = 6000;
    await connection.refreshHandshakeLatency('host-1');
    expect(container.read(hostConnectionProvider)['host-1']!.latencyMs, 6000);
    expect(gateway.handshakeLatencyCalls, ['host-1', 'host-1']);
  });

  test('reconnect updates latency from latest SSH handshake', () async {
    await seedHost();
    final connection = container.read(hostConnectionProvider.notifier);
    await connection.connect(host, confirmHostKey: acceptHostKey);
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
        .connect(host, confirmHostKey: acceptHostKey);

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
          .connect(host, confirmHostKey: acceptHostKey);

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
          .connectAll(<HostProfile>[
            host,
            secondHost,
          ], confirmHostKey: acceptHostKey);

      expect(result.error, isNull);
      expect(result.connectedCount, 2);
      expect(result.failedCount, 0);
      expect(biometrics.authenticateCalls, 1);
      expect(gateway.connectCalls.toSet(), <String>{'host-1', 'host-2'});
      expect(gateway.probeCalls.map((entry) => entry.hostId).toSet(), <String>{
        'host-1',
        'host-2',
      });
      expect(gateway.connectFingerprints.toSet(), <String?>{
        'SHA256:test-fingerprint',
      });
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
          .connectAll(<HostProfile>[host], confirmHostKey: acceptHostKey);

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
    'rejecting an untrusted host key skips credentials and gateway auth',
    () async {
      await seedHost();
      biometrics.authenticateCalls = 0;
      String? promptedFingerprint;

      final result = await container
          .read(hostConnectionProvider.notifier)
          .connect(
            host,
            confirmHostKey: (candidate, fingerprint) async {
              expect(candidate.id, host.id);
              promptedFingerprint = fingerprint;
              return false;
            },
          );

      expect(promptedFingerprint, 'SHA256:test-fingerprint');
      expect(gateway.probeCalls.map((entry) => entry.hostId), ['host-1']);
      expect(gateway.connectCalls, isEmpty);
      expect(gateway.connectFingerprints, isEmpty);
      expect(biometrics.authenticateCalls, 0);
      expect(result.isConnected, isFalse);
      expect(result.error, contains('取消'));
      expect(
        container.read(hostConnectionProvider)['host-1']!.status.phase,
        HostConnectionPhase.failed,
      );
    },
  );

  test(
    'probe failure terminates before credential access or gateway auth',
    () async {
      await seedHost();
      biometrics.authenticateCalls = 0;
      gateway.probeError = StateError('handshake failed');

      final result = await container
          .read(hostConnectionProvider.notifier)
          .connect(host, confirmHostKey: acceptHostKey);

      expect(result.isConnected, isFalse);
      expect(result.error, contains('探测失败'));
      expect(gateway.probeCalls.single.hostId, 'host-1');
      expect(gateway.connectCalls, isEmpty);
      expect(biometrics.authenticateCalls, 0);
    },
  );

  test(
    'probe endpoint or fingerprint mismatch fails closed before confirmation',
    () async {
      await seedHost();
      biometrics.authenticateCalls = 0;
      gateway.probeHostValue = '203.0.113.99';
      var prompted = false;

      final mismatch = await container
          .read(hostConnectionProvider.notifier)
          .connect(
            host,
            confirmHostKey: (candidate, fingerprint) async {
              prompted = true;
              return true;
            },
          );

      expect(prompted, isFalse);
      expect(mismatch.isConnected, isFalse);
      expect(mismatch.error, contains('不匹配'));
      expect(gateway.connectCalls, isEmpty);
      expect(biometrics.authenticateCalls, 0);

      gateway.probeHostValue = null;
      gateway.probePortValue = null;
      gateway.probeFingerprintValue = '';
      final missing = await container
          .read(hostConnectionProvider.notifier)
          .connect(host, confirmHostKey: acceptHostKey);

      expect(missing.isConnected, isFalse);
      expect(missing.error, contains('不完整'));
      expect(gateway.connectCalls, isEmpty);
      expect(biometrics.authenticateCalls, 0);
    },
  );

  test(
    'connectAll confirms each untrusted host before one biometric auth',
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
      final confirmed = <String>[];

      final result = await container
          .read(hostConnectionProvider.notifier)
          .connectAll(
            <HostProfile>[host, secondHost],
            confirmHostKey: (candidate, fingerprint) async {
              expect(gateway.connectCalls, isEmpty);
              expect(biometrics.authenticateCalls, 0);
              confirmed.add('${candidate.id}:$fingerprint');
              return true;
            },
          );

      expect(confirmed, <String>[
        'host-1:SHA256:test-fingerprint',
        'host-2:SHA256:test-fingerprint',
      ]);
      expect(gateway.probeCalls.length, 2);
      expect(biometrics.authenticateCalls, 1);
      expect(gateway.connectCalls.toSet(), <String>{'host-1', 'host-2'});
      expect(gateway.connectFingerprints.toSet(), <String?>{
        'SHA256:test-fingerprint',
      });
      expect(result.connectedCount, 2);
      expect(result.failedCount, 0);
    },
  );

  test(
    'connectAll rejection terminates without gateway auth or credentials',
    () async {
      await container.read(hostListProvider.future);
      await container
          .read(hostListProvider.notifier)
          .saveHost(profile: host, credential: credential);
      biometrics.authenticateCalls = 0;

      final result = await container
          .read(hostConnectionProvider.notifier)
          .connectAll(<HostProfile>[
            host,
          ], confirmHostKey: (candidate, fingerprint) async => false);

      expect(gateway.probeCalls.map((entry) => entry.hostId), ['host-1']);
      expect(gateway.connectCalls, isEmpty);
      expect(biometrics.authenticateCalls, 0);
      expect(result.connectedCount, 0);
      expect(result.failedCount, 1);
      expect(result.error, isNull);
      expect(
        container.read(hostConnectionProvider)['host-1']!.status.phase,
        HostConnectionPhase.failed,
      );
    },
  );

  test('retry after failed connect succeeds with fresh generation', () async {
    await seedHost();
    final connection = container.read(hostConnectionProvider.notifier);
    gateway.connectStates = <HostConnectionStatus>[
      const HostConnectionStatus.connecting(),
      const HostConnectionStatus.failed(reason: 'temporary failure'),
    ];
    final first = await connection.connect(host, confirmHostKey: acceptHostKey);
    expect(first.isConnected, isFalse);
    expect(first.error, 'temporary failure');

    gateway.connectStates = <HostConnectionStatus>[
      const HostConnectionStatus.connecting(),
      const HostConnectionStatus.connected(),
    ];
    final second = await connection.connect(
      host,
      confirmHostKey: acceptHostKey,
    );
    expect(second.isConnected, isTrue);
    expect(second.fingerprint, 'SHA256:test-fingerprint');
    expect(gateway.connectCalls, ['host-1', 'host-1']);
    expect(
      container.read(hostConnectionProvider)['host-1']!.status.phase,
      HostConnectionPhase.connected,
    );
    expect(container.read(hostConnectionProvider)['host-1']!.latencyMs, 42);
  });

  test(
    'disconnect cancels in-flight connect and ignores stale result',
    () async {
      await seedHost();
      gateway.connectStates = const <HostConnectionStatus>[];
      gateway.autoEmitConnectStates = false;
      final connection = container.read(hostConnectionProvider.notifier);

      final pending = connection.connect(host, confirmHostKey: acceptHostKey);
      for (var i = 0; i < 20 && gateway.connectCalls.isEmpty; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(gateway.connectCalls, ['host-1']);

      await connection.disconnect('host-1');
      final result = await pending;

      expect(result.isConnected, isFalse);
      expect(result.error, contains('取消'));
      expect(
        container.read(hostConnectionProvider)['host-1']!.status.phase,
        HostConnectionPhase.disconnected,
      );
      gateway.emit('host-1', const HostConnectionStatus.connected());
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(hostConnectionProvider)['host-1']!.status.phase,
        HostConnectionPhase.disconnected,
      );
    },
  );

  test(
    'disconnect during TOFU confirmation prevents auth and persistence',
    () async {
      await seedHost();
      final connection = container.read(hostConnectionProvider.notifier);
      final confirmation = Completer<bool>();
      var prompted = false;

      final pending = connection.connect(
        host,
        confirmHostKey: (candidate, fingerprint) {
          prompted = true;
          return confirmation.future;
        },
      );
      for (var i = 0; i < 20 && !prompted; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(prompted, isTrue);

      await connection.disconnect(host.id);
      confirmation.complete(true);
      final result = await pending;

      expect(result.isConnected, isFalse);
      expect(result.error, contains('取消'));
      expect(gateway.connectCalls, isEmpty);
      expect(biometrics.authenticateCalls, 0);
      final saved = await HostRepository(store).loadHosts();
      expect(saved.single.knownFingerprint, isNull);
      expect(
        container.read(hostConnectionProvider)['host-1']!.status.phase,
        HostConnectionPhase.disconnected,
      );
    },
  );

  test('trustFingerprint rejects a changed endpoint', () async {
    await seedHost();
    final hostsController = container.read(hostListProvider.notifier);
    await hostsController.saveHost(
      profile: host.copyWith(host: '203.0.113.99'),
      credential: null,
    );

    final saved = await hostsController.trustFingerprint(
      host.id,
      'SHA256:late',
      expectedEndpoint: host.endpoint,
    );

    expect(saved, isFalse);
    final hosts = await HostRepository(store).loadHosts();
    expect(hosts.single.knownFingerprint, isNull);
  });

  test(
    'resume skips host disconnected while another host reconnect is pending',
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
      final connection = container.read(hostConnectionProvider.notifier);
      await connection.connect(host, confirmHostKey: acceptHostKey);
      await connection.connect(secondHost, confirmHostKey: acceptHostKey);

      final firstReconnect = Completer<HostConnectionStatus>();
      gateway.reconnectCompleters['host-1'] = firstReconnect;
      final resume = connection.reconnectActiveHosts();
      for (var i = 0; i < 20 && gateway.reconnectCalls.isEmpty; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(gateway.reconnectCalls, ['host-1']);

      await connection.disconnect('host-2');
      firstReconnect.complete(const HostConnectionStatus.connected());
      await resume;

      expect(gateway.reconnectCalls, ['host-1']);
      expect(
        container.read(hostConnectionProvider)['host-2']!.status.phase,
        HostConnectionPhase.disconnected,
      );
      expect(
        container.read(hostConnectionProvider)['host-1']!.status.phase,
        HostConnectionPhase.connected,
      );
    },
  );

  test('reorderHosts persists new host order', () async {
    await seedHost();
    const secondHost = HostProfile(
      id: 'host-2',
      name: '欧洲节点',
      host: '203.0.113.20',
      port: 22,
      username: 'deploy',
      osTag: 'Debian 12',
    );
    await container
        .read(hostListProvider.notifier)
        .saveHost(profile: secondHost, credential: credential);
    await container.read(hostListProvider.notifier).reorderHosts(0, 1);
    expect(
      container.read(hostListProvider).value!.map((item) => item.id).toList(),
      <String>['host-2', 'host-1'],
    );
    expect(
      (await HostRepository(store).loadHosts())
          .map((item) => item.id)
          .toList(),
      <String>['host-2', 'host-1'],
    );
  });

  test('reorderHosts preserves concurrent saveHost updates', () async {
    await seedHost();
    const secondHost = HostProfile(
      id: 'host-2',
      name: '欧洲节点',
      host: '203.0.113.20',
      port: 22,
      username: 'deploy',
      osTag: 'Debian 12',
    );
    const thirdHost = HostProfile(
      id: 'host-3',
      name: '新加坡节点',
      host: '203.0.113.30',
      port: 22,
      username: 'deploy',
      osTag: 'Ubuntu 24.04',
    );
    final controller = container.read(hostListProvider.notifier);
    await controller.saveHost(profile: secondHost, credential: credential);

    final saveFuture = controller.saveHost(
      profile: thirdHost,
      credential: credential,
    );
    final reorderFuture = controller.reorderHosts(0, 1);
    await Future.wait<void>(<Future<void>>[saveFuture, reorderFuture]);

    final persisted = await HostRepository(store).loadHosts();
    expect(
      persisted.map((item) => item.id).toList(),
      <String>['host-2', 'host-1', 'host-3'],
    );
  });

  test(
    'foreground resume reconnects active hosts and coalesces concurrent calls',
    () async {
      await seedHost();
      final connection = container.read(hostConnectionProvider.notifier);
      await connection.connect(host, confirmHostKey: acceptHostKey);
      gateway.reconnectCompleter = Completer<HostConnectionStatus>();

      final first = connection.reconnectActiveHosts();
      final second = connection.reconnectActiveHosts();
      expect(identical(first, second), isTrue);

      expect(
        container.read(hostConnectionProvider)['host-1']!.status.phase,
        HostConnectionPhase.connected,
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

  test(
    'foreground resume applies unhealthy reconnect status from gateway',
    () async {
      await seedHost();
      final connection = container.read(hostConnectionProvider.notifier);
      await connection.connect(host, confirmHostKey: acceptHostKey);
      gateway.reconnectCompleter = Completer<HostConnectionStatus>();

      final resume = connection.reconnectActiveHosts();
      gateway.reconnectCompleter!.complete(
        const HostConnectionStatus.reconnecting(attempt: 2),
      );
      await resume;
      final runtime = container.read(hostConnectionProvider)['host-1']!;
      expect(runtime.status.phase, HostConnectionPhase.reconnecting);
      expect(runtime.status.attempt, 2);
    },
  );
}
