import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/credential_vault.dart';
import '../../../core/security/security_providers.dart';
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
  @override
  Future<List<HostProfile>> build() {
    return ref.read(hostRepositoryProvider).loadHosts();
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
  }) async {
    final loadedHosts = _loadedHosts();
    final repository = ref.read(hostRepositoryProvider);
    if (credential != null) {
      await ref
          .read(credentialVaultProvider)
          .saveCredential(profile.id, credential);
    }
    final hosts = [...loadedHosts];
    final index = hosts.indexWhere((host) => host.id == profile.id);
    if (index >= 0) {
      hosts[index] = profile;
    } else {
      hosts.add(profile);
    }
    await repository.saveHosts(hosts);
    if (ref.mounted) {
      state = AsyncData(hosts);
    }
  }

  Future<void> deleteHost(String hostId) async {
    final loadedHosts = _loadedHosts();
    await ref.read(credentialVaultProvider).deleteCredential(hostId);
    final hosts = loadedHosts
        .where((host) => host.id != hostId)
        .toList(growable: false);
    await ref.read(hostRepositoryProvider).saveHosts(hosts);
    if (ref.mounted) {
      state = AsyncData(hosts);
    }
  }

  Future<void> trustFingerprint(String hostId, String fingerprint) async {
    final hosts = [..._loadedHosts()];
    final index = hosts.indexWhere((host) => host.id == hostId);
    if (index < 0) {
      return;
    }
    hosts[index] = hosts[index].copyWith(knownFingerprint: fingerprint);
    await ref.read(hostRepositoryProvider).saveHosts(hosts);
    if (ref.mounted) {
      state = AsyncData(hosts);
    }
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
  Future<void>? _reconnectTask;

  @override
  Map<String, HostRuntime> build() {
    ref.onDispose(() {
      for (final subscription in _subscriptions.values) {
        subscription.cancel();
      }
      _subscriptions.clear();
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
  ) async {
    final known = _normalizedFingerprint(host.knownFingerprint);
    if (known != null) {
      return (host.copyWith(knownFingerprint: known), null);
    }

    final HostKeyProbe probe;
    try {
      probe = await ref.read(hostSessionGatewayProvider).probeHostKey(host);
    } catch (error) {
      final reason = '主机指纹探测失败：$error';
      return (
        null,
        HostConnectionResult(
          status: HostConnectionStatus.failed(reason: reason),
          error: reason,
        ),
      );
    }
    if (!ref.mounted) {
      const reason = '连接已取消';
      return (
        null,
        const HostConnectionResult(
          status: HostConnectionStatus.failed(reason: reason),
          error: reason,
        ),
      );
    }

    final fingerprint = probe.fingerprint.trim();
    if (probe.host.trim() != host.host.trim() ||
        probe.port != host.port ||
        fingerprint.isEmpty) {
      const reason = '主机指纹信息不完整或与目标端点不匹配';
      return (
        null,
        const HostConnectionResult(
          status: HostConnectionStatus.failed(reason: reason),
          error: reason,
        ),
      );
    }

    var trusted = false;
    if (confirmHostKey != null) {
      try {
        trusted = await confirmHostKey(host, fingerprint);
      } catch (_) {
        trusted = false;
      }
    }
    if (!trusted || !ref.mounted) {
      const reason = '已取消主机指纹确认';
      return (
        null,
        const HostConnectionResult(
          status: HostConnectionStatus.failed(reason: reason),
          error: reason,
        ),
      );
    }
    return (host.copyWith(knownFingerprint: fingerprint), null);
  }

  Future<HostConnectionResult> connect(
    HostProfile host, {
    HostKeyConfirmation? confirmHostKey,
  }) async {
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

    _setRuntime(
      host.id,
      existing.copyWith(status: const HostConnectionStatus.connecting()),
    );

    final (trustedHost, trustFailure) = await _ensureTrustedHost(
      host,
      confirmHostKey,
    );
    if (trustedHost == null) {
      final result = trustFailure!;
      if (ref.mounted) {
        _setRuntime(host.id, existing.copyWith(status: result.status));
      }
      return result;
    }
    if (!ref.mounted) {
      const status = HostConnectionStatus.failed(reason: '连接已取消');
      return const HostConnectionResult(status: status, error: '连接已取消');
    }

    final HostCredential? credential;
    try {
      credential = await ref
          .read(credentialVaultProvider)
          .readCredential(host.id, reason: '验证身份以连接 ${host.name}');
    } catch (error) {
      if (!ref.mounted) {
        const status = HostConnectionStatus.failed(reason: '连接已取消');
        return const HostConnectionResult(status: status, error: '连接已取消');
      }
      final status = HostConnectionStatus.failed(reason: error.toString());
      _setRuntime(host.id, existing.copyWith(status: status));
      return HostConnectionResult(status: status, error: error.toString());
    }
    if (!ref.mounted) {
      const status = HostConnectionStatus.failed(reason: '连接已取消');
      return const HostConnectionResult(status: status, error: '连接已取消');
    }
    if (credential == null) {
      const message = '未找到该主机的凭证，请重新编辑主机并保存凭证';
      const status = HostConnectionStatus.failed(reason: message);
      _setRuntime(host.id, existing.copyWith(status: status));
      return const HostConnectionResult(status: status, error: message);
    }
    return _connectWithCredential(trustedHost, credential);
  }

  Future<HostBulkConnectResult> connectAll(
    List<HostProfile> hosts, {
    HostKeyConfirmation? confirmHostKey,
  }) async {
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
    final prepared = <HostProfile>[];
    for (final host in pending) {
      if (!ref.mounted) {
        return HostBulkConnectResult(
          attempts: rejectedAttempts,
          alreadyConnected: alreadyConnected,
          error: '连接已取消',
        );
      }
      final current = runtimeFor(host.id);
      _setRuntime(
        host.id,
        current.copyWith(status: const HostConnectionStatus.connecting()),
      );
      final (trustedHost, trustFailure) = await _ensureTrustedHost(
        host,
        confirmHostKey,
      );
      if (trustedHost == null) {
        final result = trustFailure!;
        if (ref.mounted) {
          _setRuntime(
            host.id,
            runtimeFor(host.id).copyWith(status: result.status),
          );
        }
        rejectedAttempts.add(HostConnectAttempt(host: host, result: result));
        continue;
      }
      prepared.add(trustedHost);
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
            prepared.map((host) => host.id),
            reason: '验证身份以连接全部 VPS',
          );
    } catch (error) {
      for (final host in prepared) {
        final latest = runtimeFor(host.id);
        _setRuntime(
          host.id,
          latest.copyWith(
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
    for (final host in prepared) {
      final credential = credentials[host.id];
      if (credential == null) {
        const message = '未找到该主机的凭证，请重新编辑主机并保存凭证';
        const status = HostConnectionStatus.failed(reason: message);
        final current = runtimeFor(host.id);
        _setRuntime(host.id, current.copyWith(status: status));
        futures.add(
          Future<HostConnectAttempt>.value(
            HostConnectAttempt(
              host: host,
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
          host,
          credential,
        ).then((result) => HostConnectAttempt(host: host, result: result)),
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
  ) async {
    await _subscriptions.remove(host.id)?.cancel();
    final gateway = ref.read(hostSessionGatewayProvider);
    final completer = Completer<HostConnectionResult>();
    var connectedSeen = false;

    final subscription = gateway
        .connect(host: host, credential: credential)
        .listen(
          (status) {
            if (!ref.mounted) {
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
                ),
              );
            } else if (status.phase == HostConnectionPhase.failed &&
                !completer.isCompleted) {
              completer.complete(
                HostConnectionResult(status: status, error: status.reason),
              );
            }
          },
          onError: (Object error) {
            if (!ref.mounted) {
              return;
            }
            final latest = runtimeFor(host.id);
            final status = HostConnectionStatus.failed(
              reason: error.toString(),
            );
            _setRuntime(host.id, latest.copyWith(status: status));
            if (!completer.isCompleted) {
              completer.complete(
                HostConnectionResult(status: status, error: error.toString()),
              );
            }
          },
          onDone: () {
            if (!ref.mounted) {
              return;
            }
            if (!completer.isCompleted && !connectedSeen) {
              const status = HostConnectionStatus.failed(reason: '连接意外中断');
              final latest = runtimeFor(host.id);
              _setRuntime(host.id, latest.copyWith(status: status));
              completer.complete(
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
    if (!ref.mounted) {
      return;
    }
    final latest = runtimeFor(hostId);
    _setRuntime(
      hostId,
      latest.copyWith(fingerprint: fingerprint, latencyMs: latency),
    );
    if (!completer.isCompleted) {
      completer.complete(
        HostConnectionResult(status: latest.status, fingerprint: fingerprint),
      );
    }
  }

  Future<void> disconnect(String hostId) async {
    try {
      await ref.read(hostSessionGatewayProvider).disconnect(hostId);
    } catch (_) {
      // Local state still has to reflect a disconnected host.
    }
    await _subscriptions.remove(hostId)?.cancel();
    if (!ref.mounted) {
      return;
    }
    final current = runtimeFor(hostId);
    _setRuntime(
      hostId,
      current.copyWith(status: const HostConnectionStatus.disconnected()),
    );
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
    final activeIds = state.entries
        .where(
          (entry) =>
              entry.value.status.phase == HostConnectionPhase.connected ||
              entry.value.status.phase == HostConnectionPhase.connecting ||
              entry.value.status.phase == HostConnectionPhase.reconnecting,
        )
        .map((entry) => entry.key)
        .toList(growable: false);

    for (final hostId in activeIds) {
      if (!ref.mounted) {
        return;
      }
      final current = runtimeFor(hostId);
      final attempt = current.status.attempt > 0 ? current.status.attempt : 1;
      _setRuntime(
        hostId,
        current.copyWith(
          status: HostConnectionStatus.reconnecting(attempt: attempt),
        ),
      );
      try {
        final status = await gateway.reconnect(hostId);
        if (!ref.mounted) {
          return;
        }
        final latest = runtimeFor(hostId);
        var latency = latest.latencyMs;
        if (status.phase == HostConnectionPhase.connected) {
          try {
            final value = await gateway.handshakeLatency(hostId);
            if (value != null) {
              latency = value;
            }
          } catch (_) {}
          if (!ref.mounted) {
            return;
          }
        }
        _setRuntime(
          hostId,
          runtimeFor(hostId).copyWith(status: status, latencyMs: latency),
        );
      } catch (error) {
        if (!ref.mounted) {
          return;
        }
        final latest = runtimeFor(hostId);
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
