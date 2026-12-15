import 'package:flutter_test/flutter_test.dart';
import 'package:latch/bridge/api/types.dart' as bridge;
import 'package:latch/features/hosts/data/host_session_gateway.dart';
import 'package:latch/features/hosts/models/host_connection.dart';

void main() {
  test('maps all five rust connection states', () {
    expect(
      mapBridgeConnectionState(const bridge.ConnectionState.disconnected()).phase,
      HostConnectionPhase.disconnected,
    );
    expect(
      mapBridgeConnectionState(const bridge.ConnectionState.connecting()).phase,
      HostConnectionPhase.connecting,
    );
    expect(
      mapBridgeConnectionState(const bridge.ConnectionState.connected()).phase,
      HostConnectionPhase.connected,
    );
    final reconnecting = mapBridgeConnectionState(
      const bridge.ConnectionState.reconnecting(attempt: 4),
    );
    expect(reconnecting.phase, HostConnectionPhase.reconnecting);
    expect(reconnecting.attempt, 4);
    final failed = mapBridgeConnectionState(
      const bridge.ConnectionState.failed(reason: 'host key changed'),
    );
    expect(failed.phase, HostConnectionPhase.failed);
    expect(failed.reason, 'host key changed');
  });
}
