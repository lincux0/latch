import 'dart:async';

import 'package:latch/core/security/biometric_authenticator.dart';
import 'package:latch/core/security/credential_vault.dart';
import 'package:latch/features/hosts/data/host_session_gateway.dart';
import 'package:latch/features/hosts/models/host_connection.dart';
import 'package:latch/features/hosts/models/host_profile.dart';

class FakeBiometricAuthenticator implements BiometricAuthenticator {
  FakeBiometricAuthenticator({this.allowed = true});

  bool allowed;
  int authenticateCalls = 0;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<bool> authenticate(String reason) async {
    authenticateCalls++;
    return allowed;
  }
}

class FakeHostSessionGateway implements HostSessionGateway {
  List<HostConnectionStatus> connectStates = <HostConnectionStatus>[
    const HostConnectionStatus.connecting(),
    const HostConnectionStatus.connected(),
  ];
  String? fingerprintValue = 'SHA256:test-fingerprint';
  String? probeFingerprintValue;
  String? probeHostValue;
  int? probePortValue;
  Object? probeError;
  int? handshakeLatencyValue = 42;
  bool autoEmitConnectStates = true;
  HostConnectionStatus reconnectStatus = const HostConnectionStatus.connected();
  Completer<HostConnectionStatus>? reconnectCompleter;
  final Map<String, Completer<HostConnectionStatus>> reconnectCompleters =
      <String, Completer<HostConnectionStatus>>{};

  final List<String> connectCalls = <String>[];
  final List<String?> connectFingerprints = <String?>[];
  final List<({String hostId, String host, int port})> probeCalls =
      <({String hostId, String host, int port})>[];
  final List<String> disconnectCalls = <String>[];
  final List<String> removedHosts = <String>[];
  final List<String> reconnectCalls = <String>[];
  final List<String> fingerprintCalls = <String>[];
  final List<String> handshakeLatencyCalls = <String>[];
  final Map<String, StreamController<HostConnectionStatus>> _controllers =
      <String, StreamController<HostConnectionStatus>>{};

  @override
  Future<HostKeyProbe> probeHostKey(HostProfile host) async {
    probeCalls.add((hostId: host.id, host: host.host, port: host.port));
    final error = probeError;
    if (error != null) {
      throw error;
    }
    return HostKeyProbe(
      host: probeHostValue ?? host.host,
      port: probePortValue ?? host.port,
      fingerprint: probeFingerprintValue ?? fingerprintValue ?? '',
    );
  }

  @override
  Stream<HostConnectionStatus> connect({
    required HostProfile host,
    required HostCredential credential,
  }) {
    connectCalls.add(host.id);
    connectFingerprints.add(host.knownFingerprint);
    final controller = StreamController<HostConnectionStatus>.broadcast();
    _controllers[host.id] = controller;
    scheduleMicrotask(() {
      if (controller.isClosed || !autoEmitConnectStates) {
        return;
      }
      for (final state in connectStates) {
        controller.add(state);
      }
    });
    return controller.stream;
  }

  void emit(String hostId, HostConnectionStatus status) {
    final controller = _controllers[hostId];
    if (controller != null && !controller.isClosed) {
      controller.add(status);
    }
  }

  @override
  Future<void> disconnect(String hostId) async {
    disconnectCalls.add(hostId);
    final controller = _controllers.remove(hostId);
    if (controller != null && !controller.isClosed) {
      controller.add(const HostConnectionStatus.disconnected());
      unawaited(controller.close());
    }
  }

  @override
  Future<void> removeHost(String hostId) async {
    removedHosts.add(hostId);
    final controller = _controllers.remove(hostId);
    if (controller != null && !controller.isClosed) {
      await controller.close();
    }
  }

  @override
  Future<String?> hostFingerprint(String hostId) async {
    fingerprintCalls.add(hostId);
    return fingerprintValue;
  }

  @override
  Future<int?> handshakeLatency(String hostId) async {
    handshakeLatencyCalls.add(hostId);
    return handshakeLatencyValue;
  }

  @override
  Future<HostConnectionStatus> reconnect(String hostId) async {
    reconnectCalls.add(hostId);
    final hostCompleter = reconnectCompleters[hostId];
    if (hostCompleter != null) {
      return hostCompleter.future;
    }
    final completer = reconnectCompleter;
    if (completer != null) {
      return completer.future;
    }
    return reconnectStatus;
  }
}
