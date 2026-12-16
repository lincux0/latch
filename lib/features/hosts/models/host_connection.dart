enum HostConnectionPhase {
  disconnected,
  connecting,
  connected,
  reconnecting,
  failed,
}

class HostConnectionStatus {
  const HostConnectionStatus({
    required this.phase,
    this.attempt = 0,
    this.reason,
  });

  const HostConnectionStatus.disconnected()
    : this(phase: HostConnectionPhase.disconnected);

  const HostConnectionStatus.connecting()
    : this(phase: HostConnectionPhase.connecting);

  const HostConnectionStatus.connected()
    : this(phase: HostConnectionPhase.connected);

  const HostConnectionStatus.reconnecting({int attempt = 1})
    : this(phase: HostConnectionPhase.reconnecting, attempt: attempt);

  const HostConnectionStatus.failed({required String reason})
    : this(phase: HostConnectionPhase.failed, reason: reason);

  final HostConnectionPhase phase;
  final int attempt;
  final String? reason;

  bool get isBusy =>
      phase == HostConnectionPhase.connecting ||
      phase == HostConnectionPhase.reconnecting;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HostConnectionStatus &&
          other.phase == phase &&
          other.attempt == attempt &&
          other.reason == reason;

  @override
  int get hashCode => Object.hash(phase, attempt, reason);

  @override
  String toString() =>
      'HostConnectionStatus($phase, attempt: $attempt, reason: $reason)';
}

const Object _unsetRuntime = Object();

class HostRuntime {
  const HostRuntime({
    this.status = const HostConnectionStatus.disconnected(),
    this.latencyMs,
    this.fingerprint,
  });

  final HostConnectionStatus status;
  final int? latencyMs;
  final String? fingerprint;

  HostRuntime copyWith({
    HostConnectionStatus? status,
    Object? latencyMs = _unsetRuntime,
    Object? fingerprint = _unsetRuntime,
  }) {
    return HostRuntime(
      status: status ?? this.status,
      latencyMs: identical(latencyMs, _unsetRuntime)
          ? this.latencyMs
          : latencyMs as int?,
      fingerprint: identical(fingerprint, _unsetRuntime)
          ? this.fingerprint
          : fingerprint as String?,
    );
  }
}

class HostKeyProbe {
  const HostKeyProbe({
    required this.host,
    required this.port,
    required this.fingerprint,
  });

  final String host;
  final int port;
  final String fingerprint;
}

class HostConnectionResult {
  const HostConnectionResult({
    required this.status,
    this.fingerprint,
    this.error,
  });

  final HostConnectionStatus status;
  final String? fingerprint;
  final String? error;

  bool get isConnected => status.phase == HostConnectionPhase.connected;
}
