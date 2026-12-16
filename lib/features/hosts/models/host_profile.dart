const Object _unset = Object();

class HostProfile {
  const HostProfile({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.username,
    this.osTag = 'Linux',
    this.knownFingerprint,
    this.credentialRef,
  });

  final String id;
  final String name;
  final String host;
  final int port;
  final String username;
  final String osTag;
  final String? knownFingerprint;
  final String? credentialRef;

  String get endpoint => '$host:$port';

  HostProfile copyWith({
    String? name,
    String? host,
    int? port,
    String? username,
    String? osTag,
    Object? knownFingerprint = _unset,
    Object? credentialRef = _unset,
  }) {
    return HostProfile(
      id: id,
      name: name ?? this.name,
      host: host ?? this.host,
      port: port ?? this.port,
      username: username ?? this.username,
      osTag: osTag ?? this.osTag,
      knownFingerprint: identical(knownFingerprint, _unset)
          ? this.knownFingerprint
          : knownFingerprint as String?,
      credentialRef: identical(credentialRef, _unset)
          ? this.credentialRef
          : credentialRef as String?,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'host': host,
    'port': port,
    'username': username,
    'osTag': osTag,
    'knownFingerprint': knownFingerprint,
    'credentialRef': credentialRef,
  };

  factory HostProfile.fromJson(Map<String, dynamic> json) {
    return HostProfile(
      id: json['id'] as String,
      name: json['name'] as String,
      host: json['host'] as String,
      port: (json['port'] as num).toInt(),
      username: json['username'] as String,
      osTag: json['osTag'] as String? ?? 'Linux',
      knownFingerprint: json['knownFingerprint'] as String?,
      credentialRef: json['credentialRef'] as String?,
    );
  }
}
