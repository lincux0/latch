import 'dart:convert';

import '../../../core/security/key_value_store.dart';
import '../models/host_profile.dart';

class HostRepositoryCorruptedException implements Exception {
  const HostRepositoryCorruptedException(this.message);

  final String message;

  @override
  String toString() => message;
}

class HostRepository {
  HostRepository(this._storage);

  static const String _hostsKey = 'latch.hosts.v1';
  static const String recoveryKey = 'latch.hosts.v1.recovery';
  static const String migrationBackupKey = 'latch.hosts.v1.migration-backup';

  final SecureKeyValueStore _storage;

  Future<List<HostProfile>> loadHosts() async {
    final raw = await _storage.read(_hostsKey);
    if (raw == null || raw.isEmpty) {
      return const <HostProfile>[];
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      throw const HostRepositoryCorruptedException('主机列表数据已损坏，已保留原始数据');
    }
    if (decoded is! List<dynamic>) {
      throw const HostRepositoryCorruptedException('主机列表格式无效，已保留原始数据');
    }
    final hosts = <HostProfile>[];
    var hasCorruptEntry = false;
    for (final item in decoded) {
      if (item is! Map<String, dynamic>) {
        hasCorruptEntry = true;
        continue;
      }
      try {
        hosts.add(HostProfile.fromJson(item));
      } catch (_) {
        hasCorruptEntry = true;
      }
    }
    if (hasCorruptEntry) {
      try {
        await _storage.write(recoveryKey, raw);
      } catch (_) {}
      if (hosts.isEmpty) {
        throw const HostRepositoryCorruptedException('主机列表记录均已损坏，已保留原始数据');
      }
    }
    return hosts.toList(growable: false);
  }

  Future<void> saveHosts(List<HostProfile> hosts) {
    final encoded = jsonEncode(
      hosts.map((host) => host.toJson()).toList(growable: false),
    );
    return _storage.write(_hostsKey, encoded);
  }

  Future<void> backupCurrentHostsForMigration() async {
    final raw = await _storage.read(_hostsKey);
    if (raw != null) {
      await _storage.write(migrationBackupKey, raw);
    }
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
