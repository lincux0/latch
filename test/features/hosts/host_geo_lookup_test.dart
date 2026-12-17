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
}
