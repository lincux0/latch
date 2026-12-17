import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

class HostGeoInfo {
  const HostGeoInfo({required this.countryCode, required this.country});

  final String countryCode;
  final String country;

  String get flagEmoji {
    final code = countryCode.toUpperCase();
    if (code.length != 2) {
      return '';
    }
    for (final unit in code.codeUnits) {
      if (unit < 0x41 || unit > 0x5A) {
        return '';
      }
    }
    return String.fromCharCodes(<int>[
      0x1F1E6 + code.codeUnitAt(0) - 0x41,
      0x1F1E6 + code.codeUnitAt(1) - 0x41,
    ]);
  }

  String get label => '$flagEmoji $country'.trim();
}

abstract interface class HostGeoLookup {
  Future<HostGeoInfo?> lookup(String host);

  Future<void> close();
}

bool isPublicInternetAddress(InternetAddress address) {
  final raw = address.rawAddress;
  if (address.type == InternetAddressType.IPv4 && raw.length == 4) {
    return _isPublicIpv4(raw[0], raw[1], raw[2], raw[3]);
  }
  if (address.type == InternetAddressType.IPv6 && raw.length == 16) {
    final isAllZero = raw.every((byte) => byte == 0);
    if (isAllZero) {
      return false;
    }
    final isLoopback =
        raw.sublist(0, 15).every((byte) => byte == 0) && raw[15] == 1;
    if (isLoopback) {
      return false;
    }
    final isIpv4Mapped =
        raw.sublist(0, 10).every((byte) => byte == 0) &&
        raw[10] == 0xFF &&
        raw[11] == 0xFF;
    if (isIpv4Mapped) {
      return _isPublicIpv4(raw[12], raw[13], raw[14], raw[15]);
    }
    // fc00::/7 (ULA), fe80::/10 (link-local), ff00::/8 (multicast).
    if ((raw[0] & 0xFE) == 0xFC ||
        (raw[0] == 0xFE && (raw[1] & 0xC0) == 0x80) ||
        raw[0] == 0xFF) {
      return false;
    }
    // 2001:db8::/32 (documentation) and 100::/64 (discard-only).
    if (raw[0] == 0x20 &&
        raw[1] == 0x01 &&
        raw[2] == 0x0D &&
        raw[3] == 0xB8) {
      return false;
    }
    if (raw[0] == 0x01 &&
        raw[1] == 0x00 &&
        raw.sublist(2, 8).every((byte) => byte == 0)) {
      return false;
    }
    return true;
  }
  return false;
}

bool _isPublicIpv4(int b0, int b1, int b2, int b3) {
  if (b0 == 0 || b0 == 10 || b0 == 127 || b0 >= 224) {
    return false;
  }
  if (b0 == 100 && (b1 & 0xC0) == 64) {
    return false; // 100.64.0.0/10 CGNAT / Tailscale
  }
  if (b0 == 169 && b1 == 254) {
    return false; // 169.254.0.0/16 link-local
  }
  if (b0 == 172 && b1 >= 16 && b1 <= 31) {
    return false; // 172.16.0.0/12 RFC1918
  }
  if (b0 == 192 && b1 == 168) {
    return false; // 192.168.0.0/16 RFC1918
  }
  if (b0 == 192 && b1 == 0 && (b2 == 0 || b2 == 2)) {
    return false; // 192.0.0.0/24 IETF, 192.0.2.0/24 TEST-NET-1
  }
  if (b0 == 198 && (b1 == 18 || b1 == 19)) {
    return false; // 198.18.0.0/15 benchmark
  }
  if (b0 == 198 && b1 == 51 && b2 == 100) {
    return false; // 198.51.100.0/24 TEST-NET-2
  }
  if (b0 == 203 && b1 == 0 && b2 == 113) {
    return false; // 203.0.113.0/24 TEST-NET-3
  }
  return true;
}

class HttpHostGeoLookup implements HostGeoLookup {
  HttpHostGeoLookup({
    Future<List<InternetAddress>> Function(String host)? resolveHost,
    Future<String?> Function(Uri uri)? fetchJson,
  }) : _resolveHost = resolveHost ?? _defaultResolveHost,
       _customFetchJson = fetchJson;

  static Future<List<InternetAddress>> _defaultResolveHost(String host) =>
      InternetAddress.lookup(host).timeout(const Duration(seconds: 3));

  final Future<List<InternetAddress>> Function(String host) _resolveHost;
  final Future<String?> Function(Uri uri)? _customFetchJson;
  final Map<String, HostGeoInfo?> _cache = <String, HostGeoInfo?>{};
  final Map<String, Future<HostGeoInfo?>> _inFlight =
      <String, Future<HostGeoInfo?>>{};
  HttpClient? _client;

  HttpClient _httpClient() {
    return _client ??= HttpClient()
      ..connectionTimeout = const Duration(seconds: 4);
  }

  @override
  Future<HostGeoInfo?> lookup(String host) {
    final key = host.trim().toLowerCase();
    if (key.isEmpty) {
      return Future<HostGeoInfo?>.value(null);
    }
    if (_cache.containsKey(key)) {
      return Future<HostGeoInfo?>.value(_cache[key]);
    }
    final existing = _inFlight[key];
    if (existing != null) {
      return existing;
    }
    final future = _lookupUncached(key);
    _inFlight[key] = future;
    future.whenComplete(() {
      if (identical(_inFlight[key], future)) {
        _inFlight.remove(key);
      }
    });
    return future;
  }

  Future<HostGeoInfo?> _lookupUncached(String host) async {
    try {
      final address = await _resolvePublicAddress(host);
      if (address == null) {
        _cache[host] = null;
        return null;
      }
      final uri = Uri.https('ipwho.is', '/$address', <String, String>{
        'lang': 'zh-CN',
        'fields': 'success,country_code,country',
      });
      final body = _customFetchJson != null
          ? await _customFetchJson(uri)
          : await _fetchWithHttpClient(uri);
      if (body == null) {
        return null;
      }
      final info = parseHostGeoJson(body);
      _cache[host] = info;
      return info;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _fetchWithHttpClient(Uri uri) async {
    final request = await _httpClient()
        .getUrl(uri)
        .timeout(const Duration(seconds: 5));
    final response = await request.close().timeout(const Duration(seconds: 5));
    if (response.statusCode != 200) {
      await response.drain<void>().timeout(const Duration(seconds: 2));
      return null;
    }
    return response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 4));
  }

  Future<String?> _resolvePublicAddress(String host) async {
    final literal = InternetAddress.tryParse(host);
    if (literal != null) {
      return isPublicInternetAddress(literal) ? literal.address : null;
    }
    final resolved = await _resolveHost(host);
    for (final address in resolved) {
      if (isPublicInternetAddress(address)) {
        return address.address;
      }
    }
    return null;
  }

  @override
  Future<void> close() async {
    _cache.clear();
    _inFlight.clear();
    _client?.close(force: true);
    _client = null;
  }
}

HostGeoInfo? parseHostGeoJson(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      return null;
    }
    if (decoded['success'] == false) {
      return null;
    }
    final code = (decoded['country_code'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    final country = (decoded['country'] ?? '').toString().trim();
    if (code.length != 2 || country.isEmpty) {
      return null;
    }
    return HostGeoInfo(countryCode: code, country: country);
  } catch (_) {
    return null;
  }
}

final hostGeoLookupProvider = Provider<HostGeoLookup>((ref) {
  final lookup = HttpHostGeoLookup();
  ref.onDispose(lookup.close);
  return lookup;
});

final hostGeoProvider = FutureProvider.autoDispose.family<HostGeoInfo?, String>(
  (ref, address) => ref.watch(hostGeoLookupProvider).lookup(address),
);
