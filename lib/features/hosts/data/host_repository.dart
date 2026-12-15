import 'dart:convert';

import '../../../core/security/key_value_store.dart';
import '../models/host_profile.dart';

class HostRepository {
  HostRepository(this._storage);

  static const String _hostsKey = 'latch.hosts.v1';

  final SecureKeyValueStore _storage;

  Future<List<HostProfile>> loadHosts() async {
    final raw = await _storage.read(_hostsKey);
    if (raw == null || raw.isEmpty) {
      return const <HostProfile>[];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) {
        return const <HostProfile>[];
      }
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(HostProfile.fromJson)
          .toList(growable: false);
    } catch (_) {
      return const <HostProfile>[];
    }
  }

  Future<void> saveHosts(List<HostProfile> hosts) {
    final encoded = jsonEncode(
      hosts.map((host) => host.toJson()).toList(growable: false),
    );
    return _storage.write(_hostsKey, encoded);
  }

  Future<void> saveFingerprint(String hostId, String fingerprint) async {
    final hosts = [...await loadHosts()];
    final index = hosts.indexWhere((host) => host.id == hostId);
    if (index < 0) {
      return;
    }
    hosts[index] = hosts[index].copyWith(knownFingerprint: fingerprint);
    await saveHosts(hosts);
  }
}
