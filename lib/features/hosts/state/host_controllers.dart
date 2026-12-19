import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/credential_vault.dart';
import '../../../core/security/security_providers.dart';
import '../../agent_console/data/agent_last_viewed_store.dart';
import '../data/host_repository.dart';
import '../data/host_session_gateway.dart';
import '../models/host_connection.dart';
import '../models/host_profile.dart';

final hostRepositoryProvider = Provider<HostRepository>(
  (ref) => HostRepository(ref.watch(secureKeyValueStoreProvider)),
);

final hostSessionGatewayProvider = Provider<HostSessionGateway>(
  (ref) => RustHostSessionGateway(),
);

final hostListProvider =
    AsyncNotifierProvider<HostListController, List<HostProfile>>(
      HostListController.new,
    );

class HostListController extends AsyncNotifier<List<HostProfile>> {
  Future<void> _mutationTail = Future<void>.value();

  @override
  Future<List<HostProfile>> build() async {
    final vault = ref.read(credentialVaultProvider);
    try {
      await vault.retryPendingDeletions();
    } catch (_) {
      // Cleanup is best-effort; credential access remains keyed by profile ref.
    }
    final hosts = await ref.read(hostRepositoryProvider).loadHosts();
    return _migrateLegacyCredentials(hosts);
  }

  Future<List<HostProfile>> _migrateLegacyCredentials(
    List<HostProfile> hosts,
  ) async {
    final vault = ref.read(credentialVaultProvider);
    final legacyIds = <String>[];
    for (final host in hosts) {
      if (host.credentialRef != null) {
        continue;
      }
      try {
        if (await vault.hasLegacyCredential(host.id)) {
          legacyIds.add(host.id);
        }
      } catch (_) {
        return hosts;
      }
    }
    if (legacyIds.isEmpty) {
      return hosts;
    }
    final repository = ref.read(hostRepositoryProvider);
    final updated = [...hosts];
    final prepared = <({String hostId, String reference})>[];
    try {
      await repository.backupCurrentHostsForMigration();
      for (final hostId in legacyIds) {
        final reference = vault.newReference();
        if (!await vault.copyLegacyCredentialToReference(hostId, reference)) {
          continue;
        }
        prepared.add((hostId: hostId, reference: reference));
        final index = updated.indexWhere((host) => host.id == hostId);
        if (index >= 0) {
          updated[index] = updated[index].copyWith(credentialRef: reference);
        }
      }
      if (prepared.isEmpty) {
        return hosts;
      }
      await repository.saveHosts(updated);
    } catch (_) {
      for (final item in prepared) {
        try {
          await vault.deleteCredential(item.hostId, reference: item.reference);
        } catch (_) {}
      }
      return hosts;
    }
    for (final item in prepared) {
      try {
        await vault.deleteLegacyCredential(item.hostId);
      } catch (_) {}
    }
    return updated;
  }

  Future<T> _enqueue<T>(Future<T> Function() operation) {
    final completer = Completer<T>();
    _mutationTail = _mutationTail.then((_) async {
      try {
        completer.complete(await operation());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  List<HostProfile> _loadedHosts() {
    final current = state;
    if (current is AsyncData<List<HostProfile>>) {
      return current.value;
    }
    throw StateError('主机列表尚未成功加载，已阻止覆盖写入');
  }

  Future<void> saveHost({
    required HostProfile profile,
    HostCredential? credential,
  }) {
    return _enqueue(() async {
      if (!ref.mounted) {
        throw StateError('主机控制器已释放');
      }
      final hosts = [..._loadedHosts()];
      final repository = ref.read(hostRepositoryProvider);
      final vault = ref.read(credentialVaultProvider);
      final index = hosts.indexWhere((host) => host.id == profile.id);
      final existing = index >= 0 ? hosts[index] : null;
      var nextProfile = profile;
      if (existing != null) {
        final endpointChanged =
            existing.host != profile.host || existing.port != profile.port;
        if (!endpointChanged &&
            profile.knownFingerprint == null &&
            existing.knownFingerprint != null) {
          nextProfile = nextProfile.copyWith(
            knownFingerprint: existing.knownFingerprint,
          );
        } else if (endpointChanged &&
            profile.knownFingerprint == existing.knownFingerprint) {
          nextProfile = nextProfile.copyWith(knownFingerprint: null);
        }
      }
      String? newReference;
      if (credential != null) {
        newReference = vault.newReference();
        await vault.saveCredential(
          profile.id,
          credential,
          reference: newReference,
        );
        nextProfile = nextProfile.copyWith(credentialRef: newReference);
      } else if (existing != null) {
        nextProfile = nextProfile.copyWith(
          credentialRef: existing.credentialRef,
        );
      }
      if (index >= 0) {
        hosts[index] = nextProfile;
      } else {
        hosts.add(nextProfile);
      }
      try {
        await repository.saveHosts(hosts);
      } catch (error) {
        if (newReference != null) {
          try {
            await vault.deleteCredential(profile.id, reference: newReference);
          } catch (_) {
            try {
              await vault.deleteCredentialBestEffort(
                profile.id,
                reference: newReference,
              );
            } catch (_) {}
          }
        }
        rethrow;
      }
      if (ref.mounted) {
        state = AsyncData(hosts);
      }
      if (newReference != null && existing != null) {
        try {
          await vault.deleteCredentialBestEffort(
            profile.id,
            reference: existing.credentialRef,
          );
        } catch (_) {
          // The new host list is already committed; orphan cleanup can retry later.
        }
      }
    });
  }

  Future<void> deleteHost(String hostId) {
    return _enqueue(() async {
      if (!ref.mounted) {
        throw StateError('主机控制器已释放');
      }
      final loadedHosts = _loadedHosts();
      final existing = loadedHosts.cast<HostProfile?>().firstWhere(
        (host) => host?.id == hostId,
        orElse: () => null,
      );
      if (existing == null) {
        return;
      }
      final hosts = loadedHosts
          .where((host) => host.id != hostId)
          .toList(growable: false);
      await ref.read(hostRepositoryProvider).saveHosts(hosts);
      if (ref.mounted) {
        state = AsyncData(hosts);
      }
      final vault = ref.read(credentialVaultProvider);
      try {
        await vault.deleteCredentialBestEffort(
          hostId,
          reference: existing.credentialRef,
        );
        if (existing.credentialRef != null) {
          await vault.deleteCredentialBestEffort(hostId);
        }
      } catch (_) {
        // Host removal is already committed; queued cleanup retries next load.
      }
      try {
        await ref.read(agentLastViewedStoreProvider).delete(hostId);
      } catch (_) {
        // Best-effort cleanup of non-sensitive last-viewed pointer.
      }
    });
  }

  Future<void> reorderHosts(int oldIndex, int newIndex) {
    final snapshot = state is AsyncData<List<HostProfile>>
        ? (state as AsyncData<List<HostProfile>>).value
        : null;
    final movedId =
        snapshot != null && oldIndex >= 0 && oldIndex < snapshot.length
            ? snapshot[oldIndex].id
            : null;
    return _enqueue(() async {
      if (!ref.mounted) {
        throw StateError('主机控制器已释放');
      }
      final current = _loadedHosts();
      final resolvedOld = movedId == null
          ? oldIndex
          : current.indexWhere((host) => host.id == movedId);
      if (resolvedOld < 0 || resolvedOld >= current.length) {
        return;
      }
      final target = newIndex < 0
          ? 0
          : (newIndex >= current.length ? current.length - 1 : newIndex);
      if (target == resolvedOld) {
        return;
      }
      final reordered = [...current];
      final moved = reordered.removeAt(resolvedOld);
      reordered.insert(target, moved);
      await ref.read(hostRepositoryProvider).saveHosts(reordered);
      if (ref.mounted) {
        state = AsyncData(reordered);
      }
    });
  }

  Future<bool> trustFingerprint(
    String hostId,
    String fingerprint, {
    String? expectedEndpoint,
  }) {
    return _enqueue(() async {
      if (!ref.mounted) {
        return false;
      }
      final hosts = [..._loadedHosts()];
      final index = hosts.indexWhere((host) => host.id == hostId);
      if (index < 0) {
        return false;
      }
      if (expectedEndpoint != null &&
          hosts[index].endpoint != expectedEndpoint) {
        return false;
      }
      hosts[index] = hosts[index].copyWith(knownFingerprint: fingerprint);
      await ref.read(hostRepositoryProvider).saveHosts(hosts);
      if (ref.mounted) {
        state = AsyncData(hosts);
      }
      return true;
    });
  }
}

class HostConnectAttempt {
  const HostConnectAttempt({required this.host, required this.result});

  final HostProfile host;
  final HostConnectionResult result;
}

class HostBulkConnectResult {
  const HostBulkConnectResult({
    required this.attempts,
    required this.alreadyConnected,
    this.error,
  });

  final List<HostConnectAttempt> attempts;
  final int alreadyConnected;
  final String? error;

  int get connectedCount =>
      attempts.where((attempt) => attempt.result.isConnected).length;

  int get failedCount => attempts.length - connectedCount;
}

final hostConnectionProvider =
    NotifierProvider<HostConnectionController, Map<String, HostRuntime>>(
      HostConnectionController.new,
    );

typedef HostKeyConfirmation = Future<bool> Function(
  HostProfile host,
  String fingerprint,
);

class HostConnectionController extends Notifier<Map<String, HostRuntime>> {
  final Map<String, StreamSubscription<HostConnectionStatus>> _subscriptions =
      <String, StreamSubscription<HostConnectionStatus>>{};
  final Map<String, int> _generations = <String, int>{};
  final Map<String, Completer<HostConnectionResult>> _pendingConnects =
      <String, Completer<HostConnectionResult>>{};
  Future<void>? _reconnectTask;

  @override
  Map<String, HostRuntime> build() {
    ref.onDispose(() {
      for (final subscription in _subscriptions.values) {
        subscription.cancel();
      }
      _subscriptions.clear();
      for (final completer in _pendingConnects.values) {
        if (!completer.isCompleted) {
          completer.complete(_cancelledResult());
        }
      }
      _pendingConnects.clear();
      _generations.clear();
    });
    return const <String, HostRuntime>{};
  }

  HostRuntime runtimeFor(String hostId) {
    return state[hostId] ?? const HostRuntime();
  }

  void _setRuntime(String hostId, HostRuntime runtime) {
    if (!ref.mounted) {
      return;
    }
    state = <String, HostRuntime>{...state, hostId: runtime};
  }

  int _generationOf(String hostId) => _generations[hostId] ?? 0;

  int _bumpGeneration(String hostId) {
    final next = _generationOf(hostId) + 1;
    _generations[hostId] = next;
    return next;
  }

  bool _isCurrent(String hostId, int generation) =>
      ref.mounted && _generationOf(hostId) == generation;

  HostConnectionResult _failedResult(String reason) => HostConnectionResult(
    status: HostConnectionStatus.failed(reason: reason),
    error: reason,
  );

  HostConnectionResult _cancelledResult([String reason = '连接已取消']) =>
      _failedResult(reason);

  void _completeConnect(
    String hostId,
    Completer<HostConnectionResult> completer,
    HostConnectionResult result,
  ) {
    if (!completer.isCompleted) {
      completer.complete(result);
    }
    if (identical(_pendingConnects[hostId], completer)) {
      _pendingConnects.remove(hostId);
    }
  }

  void _cancelPendingConnect(String hostId, {String reason = '连接已取消'}) {
    final completer = _pendingConnects.remove(hostId);
    if (completer != null && !completer.isCompleted) {
      completer.complete(_cancelledResult(reason));
    }
  }

  static String? _normalizedFingerprint(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    return trimmed;
  }

  Future<(HostProfile?, HostConnectionResult?)> _ensureTrustedHost(
    HostProfile host,
    HostKeyConfirmation? confirmHostKey,
    int generation,
  ) async {
    if (!_isCurrent(host.id, generation)) {
      return (null, _cancelledResult());
    }
    final known = _normalizedFingerprint(host.knownFingerprint);
    if (known != null) {
      return (host.copyWith(knownFingerprint: known), null);
    }

    final HostKeyProbe probe;
    try {
      probe = await ref.read(hostSessionGatewayProvider).probeHostKey(host);
    } catch (error) {
      if (!_isCurrent(host.id, generation)) {
        return (null, _cancelledResult());
      }
      return (null, _failedResult('主机指纹探测失败：$error'));
    }
    if (!_isCurrent(host.id, generation)) {
      return (null, _cancelledResult());
    }

    final fingerprint = probe.fingerprint.trim();
    if (probe.host.trim() != host.host.trim() ||
        probe.port != host.port ||
        fingerprint.isEmpty) {
      return (null, _failedResult('主机指纹信息不完整或与目标端点不匹配'));
    }

    var trusted = false;
    if (confirmHostKey != null) {
      try {
        trusted = await confirmHostKey(host, fingerprint);
      } catch (_) {
        trusted = false;
      }
    }
    if (!_isCurrent(host.id, generation)) {
      return (null, _cancelledResult());
    }
    if (!trusted) {
      return (null, _failedResult('已取消主机指纹确认'));
    }

    final bool persisted;
    try {
      persisted = await ref
          .read(hostListProvider.notifier)
          .trustFingerprint(
            host.id,
            fingerprint,
            expectedEndpoint: host.endpoint,
          );
    } catch (error) {
      if (!_isCurrent(host.id, generation)) {
        return (null, _cancelledResult());
      }
      return (null, _failedResult('保存主机指纹失败：$error'));
    }
    if (!_isCurrent(host.id, generation)) {
      return (null, _cancelledResult());
    }
    if (!persisted) {
      return (null, _failedResult('保存主机指纹失败：主机不存在或端点已变化'));
    }
    return (host.copyWith(knownFingerprint: fingerprint), null);
  }

  HostProfile _resolveStoredHost(HostProfile host) {
    final stored = ref.read(hostListProvider).value;
    if (stored != null) {
      for (final candidate in stored) {
        if (candidate.id == host.id) {
          return candidate;
        }
      }
    }
    return host;
  }

  Future<HostConnectionResult> connect(
    HostProfile hostProfile, {
    HostKeyConfirmation? confirmHostKey,
  }) async {
    final host = _resolveStoredHost(hostProfile);
    final existing = runtimeFor(host.id);
    if (existing.status.phase == HostConnectionPhase.connecting ||
        existing.status.phase == HostConnectionPhase.reconnecting) {
      return HostConnectionResult(
        status: existing.status,
        fingerprint: existing.fingerprint,
      );
    }
    if (existing.status.phase == HostConnectionPhase.connected) {
      return HostConnectionResult(
        status: existing.status,
        fingerprint: existing.fingerprint,
      );
    }

    final generation = _bumpGeneration(host.id);
    _setRuntime(
      host.id,
      existing.copyWith(status: const HostConnectionStatus.connecting()),
    );

    final (trustedHost, trustFailure) = await _ensureTrustedHost(
      host,
      confirmHostKey,
      generation,
    );
    if (!_isCurrent(host.id, generation)) {
      return _cancelledResult();
    }
    if (trustedHost == null) {
      final result = trustFailure!;
      _setRuntime(host.id, runtimeFor(host.id).copyWith(status: result.status));
      return result;
    }

    final HostCredential? credential;
    try {
      credential = await ref
          .read(credentialVaultProvider)
          .readCredential(
            host.id,
            reason: '验证身份以连接 ${host.name}',
            reference: host.credentialRef,
          );
    } catch (error) {
      if (!_isCurrent(host.id, generation)) {
        return _cancelledResult();
      }
      final result = _failedResult(error.toString());
      _setRuntime(host.id, runtimeFor(host.id).copyWith(status: result.status));
      return result;
    }
    if (!_isCurrent(host.id, generation)) {
      return _cancelledResult();
    }
    if (credential == null) {
      const message = '未找到该主机的凭证，请重新编辑主机并保存凭证';
      const status = HostConnectionStatus.failed(reason: message);
      _setRuntime(host.id, runtimeFor(host.id).copyWith(status: status));
      return const HostConnectionResult(status: status, error: message);
    }
    return _connectWithCredential(trustedHost, credential, generation);
  }

  Future<HostBulkConnectResult> connectAll(
    List<HostProfile> hostProfiles, {
    HostKeyConfirmation? confirmHostKey,
  }) async {
    final hosts = hostProfiles.map(_resolveStoredHost).toList(growable: false);
    final pending = <HostProfile>[];
    var alreadyConnected = 0;
    for (final host in hosts) {
      final phase = runtimeFor(host.id).status.phase;
      if (phase == HostConnectionPhase.connected) {
        alreadyConnected++;
      } else if (phase == HostConnectionPhase.connecting ||
          phase == HostConnectionPhase.reconnecting) {
        continue;
      } else {
        pending.add(host);
      }
    }
    if (pending.isEmpty) {
      return HostBulkConnectResult(
        attempts: const <HostConnectAttempt>[],
        alreadyConnected: alreadyConnected,
      );
    }

    final rejectedAttempts = <HostConnectAttempt>[];
    final prepared = <({HostProfile host, int generation})>[];
    for (final host in pending) {
      if (!ref.mounted) {
        return HostBulkConnectResult(
          attempts: rejectedAttempts,
          alreadyConnected: alreadyConnected,
          error: '连接已取消',
        );
      }
      final generation = _bumpGeneration(host.id);
      _setRuntime(
        host.id,
        runtimeFor(host.id)
            .copyWith(status: const HostConnectionStatus.connecting()),
      );
      final (trustedHost, trustFailure) = await _ensureTrustedHost(
        host,
        confirmHostKey,
        generation,
      );
      if (!_isCurrent(host.id, generation)) {
        rejectedAttempts.add(
          HostConnectAttempt(host: host, result: _cancelledResult()),
        );
        continue;
      }
      if (trustedHost == null) {
        final result = trustFailure!;
        _setRuntime(
          host.id,
          runtimeFor(host.id).copyWith(status: result.status),
        );
        rejectedAttempts.add(HostConnectAttempt(host: host, result: result));
        continue;
      }
      prepared.add((host: trustedHost, generation: generation));
    }
    if (prepared.isEmpty) {
      return HostBulkConnectResult(
        attempts: rejectedAttempts,
        alreadyConnected: alreadyConnected,
      );
    }

    final Map<String, HostCredential> credentials;
    try {
      credentials = await ref
          .read(credentialVaultProvider)
          .readCredentials(
            prepared.map((item) => item.host.id),
            reason: '验证身份以连接全部 VPS',
            references: <String, String?>{
              for (final item in prepared)
                item.host.id: item.host.credentialRef,
            },
          );
    } catch (error) {
      for (final item in prepared) {
        if (!_isCurrent(item.host.id, item.generation)) {
          continue;
        }
        _setRuntime(
          item.host.id,
          runtimeFor(item.host.id).copyWith(
            status: HostConnectionStatus.failed(reason: error.toString()),
          ),
        );
      }
      return HostBulkConnectResult(
        attempts: rejectedAttempts,
        alreadyConnected: alreadyConnected,
        error: error.toString(),
      );
    }
    if (!ref.mounted) {
      return HostBulkConnectResult(
        attempts: rejectedAttempts,
        alreadyConnected: alreadyConnected,
      );
    }

    final futures = <Future<HostConnectAttempt>>[];
    for (final item in prepared) {
      if (!_isCurrent(item.host.id, item.generation)) {
        futures.add(
          Future<HostConnectAttempt>.value(
            HostConnectAttempt(host: item.host, result: _cancelledResult()),
          ),
        );
        continue;
      }
      final credential = credentials[item.host.id];
      if (credential == null) {
        const message = '未找到该主机的凭证，请重新编辑主机并保存凭证';
        const status = HostConnectionStatus.failed(reason: message);
        _setRuntime(
          item.host.id,
          runtimeFor(item.host.id).copyWith(status: status),
        );
        futures.add(
          Future<HostConnectAttempt>.value(
            HostConnectAttempt(
              host: item.host,
              result: const HostConnectionResult(
                status: status,
                error: message,
              ),
            ),
          ),
        );
        continue;
      }
      futures.add(
        _connectWithCredential(
          item.host,
          credential,
          item.generation,
        ).then((result) => HostConnectAttempt(host: item.host, result: result)),
      );
    }
    final connectedAttempts = await Future.wait(futures);
    return HostBulkConnectResult(
      attempts: <HostConnectAttempt>[...rejectedAttempts, ...connectedAttempts],
      alreadyConnected: alreadyConnected,
    );
  }

  Future<HostConnectionResult> _connectWithCredential(
    HostProfile host,
    HostCredential credential,
    int generation,
  ) async {
    final previousSubscription = _subscriptions.remove(host.id);
    if (previousSubscription != null) {
      unawaited(previousSubscription.cancel());
    }
    if (!_isCurrent(host.id, generation)) {
      return _cancelledResult();
    }
    final gateway = ref.read(hostSessionGatewayProvider);
    final completer = Completer<HostConnectionResult>();
    _pendingConnects[host.id] = completer;
    var connectedSeen = false;

    final subscription = gateway
        .connect(host: host, credential: credential)
        .listen(
          (status) {
            if (!_isCurrent(host.id, generation)) {
              return;
            }
            final current = runtimeFor(host.id);
            _setRuntime(host.id, current.copyWith(status: status));
            if (status.phase == HostConnectionPhase.connected) {
              connectedSeen = true;
              unawaited(
                _resolveConnectedMetadata(
                  host.id,
                  host.knownFingerprint,
                  current,
                  completer,
                  generation,
                ),
              );
            } else if (status.phase == HostConnectionPhase.failed &&
                !completer.isCompleted) {
              _completeConnect(
                host.id,
                completer,
                HostConnectionResult(status: status, error: status.reason),
              );
            }
          },
          onError: (Object error) {
            if (!_isCurrent(host.id, generation)) {
              return;
            }
            final status = HostConnectionStatus.failed(
              reason: error.toString(),
            );
            _setRuntime(host.id, runtimeFor(host.id).copyWith(status: status));
            _completeConnect(
              host.id,
              completer,
              HostConnectionResult(status: status, error: error.toString()),
            );
          },
          onDone: () {
            if (!_isCurrent(host.id, generation)) {
              return;
            }
            if (!completer.isCompleted && !connectedSeen) {
              const status = HostConnectionStatus.failed(reason: '连接意外中断');
              _setRuntime(
                host.id,
                runtimeFor(host.id).copyWith(status: status),
              );
              _completeConnect(
                host.id,
                completer,
                const HostConnectionResult(status: status, error: '连接意外中断'),
              );
            }
          },
        );
    _subscriptions[host.id] = subscription;
    return completer.future;
  }

  Future<void> _resolveConnectedMetadata(
    String hostId,
    String? trustedFingerprint,
    HostRuntime fallback,
    Completer<HostConnectionResult> completer,
    int generation,
  ) async {
    final gateway = ref.read(hostSessionGatewayProvider);
    var fingerprint =
        _normalizedFingerprint(trustedFingerprint) ??
        _normalizedFingerprint(fallback.fingerprint);
    var latency = fallback.latencyMs;
    try {
      final observed = _normalizedFingerprint(
        await gateway.hostFingerprint(hostId),
      );
      if (fingerprint == null || observed == fingerprint) {
        fingerprint = observed;
      }
    } catch (_) {}
    try {
      final value = await gateway.handshakeLatency(hostId);
      if (value != null) {
        latency = value;
      }
    } catch (_) {}
    if (!_isCurrent(hostId, generation)) {
      return;
    }
    final latest = runtimeFor(hostId);
    _setRuntime(
      hostId,
      latest.copyWith(fingerprint: fingerprint, latencyMs: latency),
    );
    _completeConnect(
      hostId,
      completer,
      HostConnectionResult(status: latest.status, fingerprint: fingerprint),
    );
  }

  Future<void> disconnect(String hostId, {bool requireClosed = false}) async {
    final generation = _bumpGeneration(hostId);
    Object? failure;
    try {
      await ref.read(hostSessionGatewayProvider).disconnect(hostId);
    } catch (error) {
      failure = error;
    }
    final subscription = _subscriptions.remove(hostId);
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
    _cancelPendingConnect(hostId);
    if (_isCurrent(hostId, generation)) {
      _setRuntime(
        hostId,
        runtimeFor(hostId)
            .copyWith(status: const HostConnectionStatus.disconnected()),
      );
    }
    if (requireClosed && failure != null) {
      throw failure;
    }
  }

  Future<void> removeHost(String hostId) async {
    _bumpGeneration(hostId);
    final subscription = _subscriptions.remove(hostId);
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
    _cancelPendingConnect(hostId, reason: '主机已删除');
    Object? failure;
    try {
      await ref.read(hostSessionGatewayProvider).removeHost(hostId);
    } catch (error) {
      failure = error;
    }
    if (ref.mounted) {
      state = <String, HostRuntime>{...state}..remove(hostId);
    }
    if (failure != null) {
      throw failure;
    }
  }

  Future<void> refreshHandshakeLatency(String hostId) async {
    final current = runtimeFor(hostId);
    if (current.status.phase != HostConnectionPhase.connected) {
      return;
    }
    final generation = _generationOf(hostId);
    try {
      final value = await ref
          .read(hostSessionGatewayProvider)
          .handshakeLatency(hostId);
      if (value == null || !_isCurrent(hostId, generation)) {
        return;
      }
      final latest = runtimeFor(hostId);
      if (latest.status.phase != HostConnectionPhase.connected) {
        return;
      }
      if (latest.latencyMs != value) {
        _setRuntime(hostId, latest.copyWith(latencyMs: value));
      }
    } catch (_) {}
  }

  /// Foreground resume hook: probe and reconnect every active host immediately.
  Future<void> reconnectActiveHosts() {
    final existing = _reconnectTask;
    if (existing != null) {
      return existing;
    }
    late final Future<void> wrapped;
    wrapped = _reconnectActiveHosts().whenComplete(() {
      if (identical(_reconnectTask, wrapped)) {
        _reconnectTask = null;
      }
    });
    _reconnectTask = wrapped;
    return wrapped;
  }

  Future<void> _reconnectActiveHosts() async {
    final gateway = ref.read(hostSessionGatewayProvider);
    final active = <String, ({int generation, HostConnectionPhase phase})>{};
    for (final entry in state.entries) {
      final phase = entry.value.status.phase;
      if (phase == HostConnectionPhase.connected ||
          phase == HostConnectionPhase.connecting ||
          phase == HostConnectionPhase.reconnecting) {
        active[entry.key] = (
          generation: _generationOf(entry.key),
          phase: phase,
        );
      }
    }

    for (final entry in active.entries) {
      final hostId = entry.key;
      final generation = entry.value.generation;
      final startingPhase = entry.value.phase;
      if (!_isCurrent(hostId, generation)) {
        continue;
      }
      final current = runtimeFor(hostId);
      final phase = current.status.phase;
      if (phase != HostConnectionPhase.connected &&
          phase != HostConnectionPhase.connecting &&
          phase != HostConnectionPhase.reconnecting) {
        continue;
      }
      final attempt = current.status.attempt > 0 ? current.status.attempt : 1;
      if (startingPhase != HostConnectionPhase.connected &&
          phase != HostConnectionPhase.reconnecting) {
        _setRuntime(
          hostId,
          current.copyWith(
            status: HostConnectionStatus.reconnecting(attempt: attempt),
          ),
        );
      }
      try {
        final status = await gateway.reconnect(hostId);
        if (!_isCurrent(hostId, generation)) {
          continue;
        }
        final latest = runtimeFor(hostId);
        if (status.phase == HostConnectionPhase.connected) {
          var latency = latest.latencyMs;
          try {
            final value = await gateway.handshakeLatency(hostId);
            if (value != null) {
              latency = value;
            }
          } catch (_) {}
          if (!_isCurrent(hostId, generation)) {
            continue;
          }
          _setRuntime(
            hostId,
            runtimeFor(hostId).copyWith(status: status, latencyMs: latency),
          );
        } else {
          final latestPhase = latest.status.phase;
          if (latestPhase == startingPhase ||
              latestPhase == HostConnectionPhase.reconnecting) {
            _setRuntime(hostId, latest.copyWith(status: status));
          }
        }
      } catch (error) {
        if (!_isCurrent(hostId, generation)) {
          continue;
        }
        final latest = runtimeFor(hostId);
        if (latest.status.phase == HostConnectionPhase.connected ||
            latest.status.phase == HostConnectionPhase.connecting ||
            latest.status.phase == HostConnectionPhase.reconnecting) {
          _setRuntime(
            hostId,
            latest.copyWith(
              status: HostConnectionStatus.failed(reason: error.toString()),
            ),
          );
        }
      }
    }
  }
}
