import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Windows app icon assets stay in sync with shared branding', () {
    final shared = File('../assets/branding/app_icon.png').readAsBytesSync();
    final windows = File('assets/branding/app_icon.png').readAsBytesSync();
    expect(windows, orderedEquals(shared));

    final ico = File('windows/runner/resources/app_icon.ico').readAsBytesSync();
    final data = ByteData.sublistView(ico);
    expect(ico.length, greaterThan(6));
    expect(data.getUint16(0, Endian.little), 0);
    expect(data.getUint16(2, Endian.little), 1);
    expect(data.getUint16(4, Endian.little), 7);

    final sizes = <int>{};
    for (var i = 0; i < 7; i++) {
      final entry = 6 + i * 16;
      final width = data.getUint8(entry) == 0 ? 256 : data.getUint8(entry);
      final height = data.getUint8(entry + 1) == 0
          ? 256
          : data.getUint8(entry + 1);
      expect(width, height);
      final bytes = data.getUint32(entry + 8, Endian.little);
      final offset = data.getUint32(entry + 12, Endian.little);
      expect(bytes, greaterThan(0));
      expect(offset + bytes, lessThanOrEqualTo(ico.length));
      sizes.add(width);
    }
    expect(sizes, <int>{16, 24, 32, 48, 64, 128, 256});
  });
}
