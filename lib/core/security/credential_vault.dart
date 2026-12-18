import 'dart:async';
import 'dart:convert';

import 'biometric_authenticator.dart';
import 'key_value_store.dart';

enum HostAuthMethod { password, privateKey }

class HostCredential {
  const HostCredential({
    required this.authMethod,
    required this.secret,
    this.passphrase,
  });

  final HostAuthMethod authMethod;
  final String secret;
  final String? passphrase;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'authMethod': authMethod.name,
    'secret': secret,
    'passphrase': passphrase,
  };

  factory HostCredential.fromJson(Map<String, dynamic> json) {
    final method = HostAuthMethod.values.firstWhere(
      (value) => value.name == json['authMethod'],
      orElse: () => HostAuthMethod.password,
    );
    return HostCredential(
      authMethod: method,
      secret: json['secret'] as String? ?? '',
      passphrase: json['passphrase'] as String?,
    );
  }
}

class CredentialAccessDeniedException implements Exception {
  const CredentialAccessDeniedException(this.message);

  final String message;

  @override
  String toString() => message;
}

class CredentialVault {
  CredentialVault(
    this._storage,
    this._biometrics, {
    this.requireBiometric = true,
  });

  static const String _legacyKeyPrefix = 'latch.credential.v1.';
  static const String _versionedKeyPrefix = 'latch.credential.v2.';
  static const String _cleanupKey = 'latch.credential.cleanup.v1';

  final SecureKeyValueStore _storage;
  final BiometricAuthenticator _biometrics;
  final bool requireBiometric;

  static int _referenceSequence = 0;

  CredentialAccessDeniedException _deniedException() {
    final biometrics = _biometrics;
    final detail = biometrics is BiometricFailureMessage
        ? (biometrics as BiometricFailureMessage).lastFailureMessage?.trim()
        : null;
    if (detail != null && detail.isNotEmpty) {
      return CredentialAccessDeniedException(detail);
    }
    return const CredentialAccessDeniedException('生物识别或锁屏密码验证未通过，已拒绝读取凭证');
  }

  String newReference() {
    _referenceSequence++;
    return '${DateTime.now().microsecondsSinceEpoch}-$_referenceSequence';
  }

  String _key(String hostId, String? reference) {
    if (reference == null || reference.isEmpty) {
      return '$_legacyKeyPrefix$hostId';
    }
    return '$_versionedKeyPrefix$hostId.$reference';
  }

  Future<void> saveCredential(
    String hostId,
    HostCredential credential, {
    String? reference,
  }) {
    return _storage.write(
      _key(hostId, reference),
      jsonEncode(credential.toJson()),
    );
  }

  Future<bool> hasLegacyCredential(String hostId) {
    return _storage.containsKey('$_legacyKeyPrefix$hostId');
  }

  Future<bool> hasCredential(String hostId, {String? reference}) {
    return _storage.containsKey(_key(hostId, reference));
  }

  Future<bool> copyLegacyCredentialToReference(
    String hostId,
    String reference,
  ) async {
    final legacyKey = _key(hostId, null);
    final raw = await _storage.read(legacyKey);
    if (raw == null) {
      return false;
    }
    await _storage.write(_key(hostId, reference), raw);
    return true;
  }

  Future<void> deleteLegacyCredential(String hostId) {
    return _storage.delete(_key(hostId, null));
  }

  Future<HostCredential?> readCredential(
    String hostId, {
    String reason = '验证身份以读取主机凭证',
    String? reference,
  }) async {
    final key = _key(hostId, reference);
    if (!await _storage.containsKey(key)) {
      return null;
    }
    if (requireBiometric && !await _biometrics.authenticate(reason)) {
      throw _deniedException();
    }
    final raw = await _storage.read(key);
    if (raw == null) {
      return null;
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      return null;
    }
    return HostCredential.fromJson(decoded);
  }

  Future<Map<String, HostCredential>> readCredentials(
    Iterable<String> hostIds, {
    String reason = '验证身份以读取主机凭证',
    Map<String, String?>? references,
  }) async {
    final existingKeys = <String, String>{};
    for (final hostId in hostIds) {
      final key = _key(hostId, references?[hostId]);
      if (await _storage.containsKey(key)) {
        existingKeys[hostId] = key;
      }
    }
    if (existingKeys.isEmpty) {
      return const <String, HostCredential>{};
    }
    if (requireBiometric && !await _biometrics.authenticate(reason)) {
      throw _deniedException();
    }
    final credentials = <String, HostCredential>{};
    for (final entry in existingKeys.entries) {
      try {
        final raw = await _storage.read(entry.value);
        if (raw == null) {
          continue;
        }
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          credentials[entry.key] = HostCredential.fromJson(decoded);
        }
      } catch (_) {
        // Skip corrupt credential entries; other hosts can still connect.
      }
    }
    return credentials;
  }

  Future<void> deleteCredential(String hostId, {String? reference}) {
    return _storage.delete(_key(hostId, reference));
  }

  Future<void> deleteCredentialBestEffort(
    String hostId, {
    String? reference,
  }) async {
    final key = _key(hostId, reference);
    try {
      await _storage.delete(key);
    } catch (_) {
      await _queuePendingDeletion(key);
    }
  }

  Future<void> _queuePendingDeletion(String key) async {
    final pending = await _readPendingDeletions();
    if (!pending.contains(key)) {
      pending.add(key);
    }
    await _storage.write(_cleanupKey, jsonEncode(pending));
  }

  Future<List<String>> _readPendingDeletions() async {
    final raw = await _storage.read(_cleanupKey);
    if (raw == null || raw.isEmpty) {
      return <String>[];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List<dynamic>) {
        return decoded.whereType<String>().toList();
      }
    } catch (_) {}
    return <String>[];
  }

  Future<void> retryPendingDeletions() async {
    final pending = await _readPendingDeletions();
    if (pending.isEmpty) {
      return;
    }
    final remaining = <String>[];
    for (final key in pending) {
      try {
        await _storage.delete(key);
      } catch (_) {
        remaining.add(key);
      }
    }
    if (remaining.isEmpty) {
      await _storage.delete(_cleanupKey);
    } else {
      await _storage.write(_cleanupKey, jsonEncode(remaining));
    }
  }

  Future<bool> biometricsAvailable() => _biometrics.isAvailable();
}
