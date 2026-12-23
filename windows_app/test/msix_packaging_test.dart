import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

(int, int) _pngSize(String path) {
  final bytes = File(path).readAsBytesSync();
  expect(bytes.length, greaterThan(24), reason: '$path is too small');
  expect(
    bytes.sublist(0, 8),
    <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
    reason: '$path is not a PNG',
  );
  int readInt(int offset) =>
      (bytes[offset] << 24) |
      (bytes[offset + 1] << 16) |
      (bytes[offset + 2] << 8) |
      bytes[offset + 3];
  return (readInt(16), readInt(20));
}

void main() {
  test('MSIX manifest template binds Partner Center identity and desktop runtime', () {
    final template = File('msix/AppxManifest.template.xml').readAsStringSync();
    for (final expected in <String>[
      'Name="__IDENTITY_NAME__"',
      'Publisher="__PUBLISHER__"',
      'Version="__VERSION__"',
      'ProcessorArchitecture="x64"',
      '<DisplayName>__APP_DISPLAY_NAME__</DisplayName>',
      '<PublisherDisplayName>__PUBLISHER_DISPLAY_NAME__</PublisherDisplayName>',
      '<TargetDeviceFamily Name="Windows.Desktop"',
      'Name="__VCLIBS_NAME__"',
      'EntryPoint="Windows.FullTrustApplication"',
      'Name="internetClient"',
      'Name="runFullTrust"',
    ]) {
      expect(template, contains(expected));
    }

    final buildScript =
        File('tool/build_msix.ps1').readAsStringSync();
    for (final expected in <String>[
      "\$IdentityName = 'zavier.LatchVPS'",
      "\$Publisher = 'CN=880C5A09-57F8-4A18-8304-003AE41070AD'",
      "\$PublisherDisplayName = 'zavier'",
      "\$AppDisplayName = 'Latch VPS'",
      "\$Version = '1.2.10.0'",
      'Revision 0',
      'AppxManifest.template.xml',
      '.msixupload',
      'makepri.exe',
      'makeappx.exe',
    ]) {
      expect(buildScript, contains(expected));
    }
  });

  test('MSIX and Store listing assets exist with expected dimensions', () {
    final expectedPngSizes = <String, (int, int)>{
      'msix/Assets/StoreLogo.png': (50, 50),
      'msix/Assets/Square44x44Logo.png': (44, 44),
      'msix/Assets/Square150x150Logo.png': (150, 150),
      'msix/Assets/Square310x310Logo.png': (310, 310),
      'msix/Assets/Wide310x150Logo.png': (310, 150),
      'msix/Assets/SplashScreen.png': (620, 300),
      'msix/Assets/Square44x44Logo.targetsize-16_altform-unplated.png': (
        16,
        16,
      ),
      'msix/Assets/Square44x44Logo.targetsize-24_altform-unplated.png': (
        24,
        24,
      ),
      'msix/Assets/Square44x44Logo.targetsize-32_altform-unplated.png': (
        32,
        32,
      ),
      'msix/Assets/Square44x44Logo.targetsize-48_altform-unplated.png': (
        48,
        48,
      ),
      'msix/Assets/Square44x44Logo.targetsize-256_altform-unplated.png': (
        256,
        256,
      ),
      'msix/listing/StoreLogo300x300.png': (300, 300),
      for (var i = 1; i <= 5; i++)
        'msix/listing/DesktopScreenshot$i.png': (1920, 1080),
    };
    expectedPngSizes.forEach((path, expected) {
      final actual = _pngSize(path);
      expect(actual, expected, reason: path);
    });
  });

  test('filled Store listing CSV carries text without local image paths', () {
    final csv = File('msix/listing/listingData-9N8H6G669D70-filled.csv')
        .readAsStringSync(encoding: utf8);
    expect(
      csv.startsWith('Field,ID,Type (类型),default,zh,zh-hans,'),
      isTrue,
    );
    for (final expected in <String>[
      'Latch VPS is a local-first Windows console',
      'Latch VPS 是一款本地优先的 Windows VPS 运维',
      'Microsoft Store',
      '多台 VPS 在线状态与 SSH 握手延迟',
      'Remote CLI Agent conversations and work timeline',
      'CopyrightTrademarkInformation',
    ]) {
      expect(csv, contains(expected));
    }
    expect(csv, isNot(contains('DesktopScreenshot1.png')));
    expect(csv, isNot(contains('StoreLogo300x300.png')));
  });
}
