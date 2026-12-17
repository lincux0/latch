import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latch/features/hosts/data/host_geo_lookup.dart';

void main() {
  test('parses geo JSON and renders country flag emoji', () {
    final info = parseHostGeoJson(
      '{"success":true,"country_code":"jp","country":"日本"}',
    );
    expect(info, isNotNull);
    expect(info!.countryCode, 'JP');
    expect(info.flagEmoji, '🇯🇵');
    expect(info.label, '🇯🇵 日本');
    expect(parseHostGeoJson('{"success":false}'), isNull);
    expect(parseHostGeoJson('{"country_code":"JP"}'), isNull);
    expect(parseHostGeoJson('not-json'), isNull);
  });

  test('filters private, loopback, CGNAT, link-local, ULA and doc IPs', () {
    for (final nonPublic in <String>[
      '0.0.0.0',
      '10.0.0.1',
      '100.64.0.1',
      '100.127.255.254',
      '127.0.0.1',
      '169.254.1.1',
      '172.16.0.1',
      '172.31.255.254',
      '192.0.2.10',
      '192.168.1.10',
      '198.18.0.1',
      '198.51.100.5',
      '203.0.113.10',
      '224.0.0.1',
      '::',
      '::1',
      'fc00::1',
      'fd12:3456::1',
      'fe80::1',
      'ff02::1',
      '2001:db8::1',
      '::ffff:10.0.0.8',
      '::ffff:192.168.1.1',
    ]) {
      expect(
        isPublicInternetAddress(InternetAddress(nonPublic)),
        isFalse,
        reason: '$nonPublic must not be treated as public',
      );
    }

    for (final publicIp in <String>[
      '1.1.1.1',
      '8.8.8.8',
      '172.15.255.254',
      '172.32.0.1',
      '100.63.255.255',
      '100.128.0.1',
      '2606:4700:4700::1111',
      '::ffff:8.8.8.8',
    ]) {
      expect(
        isPublicInternetAddress(InternetAddress(publicIp)),
        isTrue,
        reason: '$publicIp should be treated as public',
      );
    }
  });

  test('skips HTTP request for private IPs and caches public lookups', () async {
    final requestedUris = <Uri>[];
    final lookup = HttpHostGeoLookup(
      resolveHost: (host) async {
        if (host == 'internal.lan') {
          return <InternetAddress>[InternetAddress('10.10.0.2')];
        }
        return <InternetAddress>[
          InternetAddress('192.168.1.5'),
          InternetAddress('1.1.1.1'),
        ];
      },
      fetchJson: (uri) async {
        requestedUris.add(uri);
        return '{"success":true,"country_code":"US","country":"美国"}';
      },
    );
    addTearDown(lookup.close);

    expect(await lookup.lookup('192.168.1.1'), isNull);
    expect(await lookup.lookup('100.64.10.2'), isNull);
    expect(await lookup.lookup('fd00::1'), isNull);
    expect(await lookup.lookup('internal.lan'), isNull);
    expect(requestedUris, isEmpty);

    final first = await lookup.lookup('vps.example.com');
    final second = await lookup.lookup('vps.example.com');
    expect(first?.countryCode, 'US');
    expect(second?.countryCode, 'US');
    expect(requestedUris, hasLength(1));
    expect(requestedUris.single.path, '/1.1.1.1');
  });
}
