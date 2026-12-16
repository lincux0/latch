import '../../../bridge/api/session.dart' as frb_session;
import '../../../bridge/api/types.dart' as frb_types;
import '../../../core/security/credential_vault.dart';
import '../models/host_connection.dart';
import '../models/host_profile.dart';

abstract interface class HostSessionGateway {
  Future<HostKeyProbe> probeHostKey(HostProfile host);

  Stream<HostConnectionStatus> connect({
    required HostProfile host,
    required HostCredential credential,
  });

  Future<void> disconnect(String hostId);

  Future<void> removeHost(String hostId);

  Future<HostConnectionStatus> reconnect(String hostId);

  Future<String?> hostFingerprint(String hostId);

  Future<int?> handshakeLatency(String hostId);
}

class RustHostSessionGateway implements HostSessionGateway {
  @override
  Future<HostKeyProbe> probeHostKey(HostProfile host) async {
    final probe = await frb_session.probeHostKey(
      host: host.host,
      port: host.port,
    );
    return HostKeyProbe(
      host: probe.host,
      port: probe.port,
      fingerprint: probe.fingerprint,
    );
  }

  @override
  Stream<HostConnectionStatus> connect({
    required HostProfile host,
    required HostCredential credential,
  }) {
    try {
      final config = frb_types.HostConfig(
        host: host.host,
        port: host.port,
        username: host.username,
        knownHostFingerprint: host.knownFingerprint,
      );
      final auth = frb_types.AuthPayload(
        password: credential.authMethod == HostAuthMethod.password
            ? credential.secret
            : null,
        privateKeyPem: credential.authMethod == HostAuthMethod.privateKey
            ? credential.secret
            : null,
        passphrase: credential.authMethod == HostAuthMethod.privateKey
            ? credential.passphrase
            : null,
      );
      return frb_session
          .connectHost(hostId: host.id, config: config, auth: auth)
          .map(mapBridgeConnectionState);
    } catch (error) {
      return Stream<HostConnectionStatus>.error(error);
    }
  }

  @override
  Future<void> disconnect(String hostId) =>
      frb_session.disconnectHost(hostId: hostId);

  @override
  Future<void> removeHost(String hostId) =>
      frb_session.removeHostSession(hostId: hostId);

  @override
  Future<HostConnectionStatus> reconnect(String hostId) async {
    final state = await frb_session.probeOrReconnect(hostId: hostId);
    return mapBridgeConnectionState(state);
  }

  @override
  Future<String?> hostFingerprint(String hostId) =>
      frb_session.hostFingerprint(hostId: hostId);

  @override
  Future<int?> handshakeLatency(String hostId) async {
    final latency = await frb_session.hostHandshakeLatencyMs(hostId: hostId);
    return latency?.toInt();
  }
}

HostConnectionStatus mapBridgeConnectionState(frb_types.ConnectionState state) {
  return switch (state) {
    frb_types.ConnectionState_Disconnected() =>
      const HostConnectionStatus.disconnected(),
    frb_types.ConnectionState_Connecting() =>
      const HostConnectionStatus.connecting(),
    frb_types.ConnectionState_Connected() =>
      const HostConnectionStatus.connected(),
    frb_types.ConnectionState_Reconnecting(:final attempt) =>
      HostConnectionStatus.reconnecting(attempt: attempt),
    frb_types.ConnectionState_Failed(:final reason) =>
      HostConnectionStatus.failed(reason: reason),
  };
}
