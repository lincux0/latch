import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/key_value_store.dart';
import '../../../core/security/security_providers.dart';

class AgentLastViewed {
  const AgentLastViewed({required this.source, this.sessionId});

  final String source;
  final String? sessionId;
}

class AgentLastViewedStore {
  const AgentLastViewedStore(this._storage);

  final SecureKeyValueStore _storage;

  static String _key(String hostId) => 'latch.agent.last_viewed.v1.$hostId';

  Future<AgentLastViewed?> load(String hostId) async {
    final raw = await _storage.read(_key(hostId));
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      final source = decoded['source'];
      if (source is! String || source.isEmpty) {
        return null;
      }
      final sessionId = decoded['sessionId'];
      return AgentLastViewed(
        source: source,
        sessionId: sessionId is String && sessionId.isNotEmpty
            ? sessionId
            : null,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String hostId, AgentLastViewed value) {
    return _storage.write(
      _key(hostId),
      jsonEncode(<String, Object?>{
        'source': value.source,
        'sessionId': value.sessionId,
      }),
    );
  }

  Future<void> delete(String hostId) {
    return _storage.delete(_key(hostId));
  }
}

final agentLastViewedStoreProvider = Provider<AgentLastViewedStore>(
  (ref) => AgentLastViewedStore(ref.watch(secureKeyValueStoreProvider)),
);
