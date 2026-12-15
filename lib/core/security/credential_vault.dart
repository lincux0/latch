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

  static const String _keyPrefix = 'latch.credential.v1.';

  final SecureKeyValueStore _storage;
  final BiometricAuthenticator _biometrics;
  final bool requireBiometric;

  String _key(String hostId) => '$_keyPrefix$hostId';

  Future<void> saveCredential(String hostId, HostCredential credential) {
    return _storage.write(_key(hostId), jsonEncode(credential.toJson()));
  }

  Future<HostCredential?> readCredential(
    String hostId, {
    String reason = '验证身份以读取主机凭证',
  }) async {
    final raw = await _storage.read(_key(hostId));
    if (raw == null) {
      return null;
    }
    if (requireBiometric && !await _biometrics.authenticate(reason)) {
      throw const CredentialAccessDeniedException('生物识别或锁屏密码验证未通过，已拒绝读取凭证');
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
  }) async {
    final rawByHost = <String, String>{};
    for (final hostId in hostIds) {
      final raw = await _storage.read(_key(hostId));
      if (raw != null) {
        rawByHost[hostId] = raw;
      }
    }
    if (rawByHost.isEmpty) {
      return const <String, HostCredential>{};
    }
    if (requireBiometric && !await _biometrics.authenticate(reason)) {
      throw const CredentialAccessDeniedException('生物识别或锁屏密码验证未通过，已拒绝读取凭证');
    }
    final credentials = <String, HostCredential>{};
    for (final entry in rawByHost.entries) {
      try {
        final decoded = jsonDecode(entry.value);
        if (decoded is Map<String, dynamic>) {
          credentials[entry.key] = HostCredential.fromJson(decoded);
        }
      } catch (_) {
        // Skip corrupt credential entries; other hosts can still connect.
      }
    }
    return credentials;
  }

  Future<void> deleteCredential(String hostId) => _storage.delete(_key(hostId));

  Future<bool> biometricsAvailable() => _biometrics.isAvailable();
}
