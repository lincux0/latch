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

class HttpHostGeoLookup implements HostGeoLookup {
  HttpClient? _client;

  HttpClient _httpClient() {
    return _client ??= HttpClient()
      ..connectionTimeout = const Duration(seconds: 4);
  }

  @override
  Future<HostGeoInfo?> lookup(String host) async {
    try {
      final address = await _resolve(host);
      if (address == null) {
        return null;
      }
      final uri = Uri.https('ipwho.is', '/$address', <String, String>{
        'lang': 'zh-CN',
        'fields': 'success,country_code,country',
      });
      final request = await _httpClient()
          .getUrl(uri)
          .timeout(const Duration(seconds: 5));
      final response = await request.close().timeout(
        const Duration(seconds: 5),
      );
      if (response.statusCode != 200) {
        return null;
      }
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 4));
      return parseHostGeoJson(body);
    } catch (_) {
      return null;
    }
  }

  Future<String?> _resolve(String host) async {
    final trimmed = host.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final literal = InternetAddress.tryParse(trimmed);
    if (literal != null) {
      return literal.address;
    }
    final resolved = await InternetAddress.lookup(trimmed)
        .timeout(const Duration(seconds: 3));
    return resolved.isEmpty ? null : resolved.first.address;
  }

  @override
  Future<void> close() async {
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
