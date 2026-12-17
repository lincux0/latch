import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/update/app_update.dart';

void main() {
  test('compares version segments numerically', () {
    expect(compareVersions('1.2.3', '1.2.3'), 0);
    expect(compareVersions('1.2.4', '1.2.3'), greaterThan(0));
    expect(compareVersions('1.10.0', '1.9.9'), greaterThan(0));
    expect(compareVersions('1.2', '1.2.0'), 0);
    expect(compareVersions('1.2.3', '1.2.4'), lessThan(0));
    const release = AppRelease(
      version: '1.3.0',
      apkUrl: 'https://dl.latchapp.top/downloads/app-release.apk',
    );
    expect(release.isNewerThan('1.2.3'), isTrue);
    expect(release.isNewerThan('1.3.0'), isFalse);
  });

  test('validates release manifest fields, HTTPS URL and SHA-256', () {
    const validSha =
        'ddc92d00662ac174f3b779d6d6e5d8a07bd614f781514242cfe005bc69501e94';
    final release = AppRelease.fromJson(<String, dynamic>{
      'version': '1.2.3',
      'versionCode': 1034,
      'apkUrl': 'https://dl.latchapp.top/downloads/app-release.apk',
      'sha256': validSha.toUpperCase(),
      'notes': '更新说明',
    });
    expect(release.versionCode, 1034);
    expect(release.sha256, validSha);
    expect(release.notes, '更新说明');
    expect(
      () => AppRelease.fromJson(<String, dynamic>{'version': '', 'apkUrl': ''}),
      throwsFormatException,
    );
    expect(
      () => AppRelease.fromJson(<String, dynamic>{
        'version': '1.2.3',
        'apkUrl': 'http://example.com/app.apk',
        'sha256': validSha,
      }),
      throwsFormatException,
    );
    expect(
      () => AppRelease.fromJson(<String, dynamic>{
        'version': '1.2.3',
        'apkUrl': 'https://dl.latchapp.top/downloads/app-release.apk',
      }),
      throwsFormatException,
    );
    expect(
      () => AppRelease.fromJson(<String, dynamic>{
        'version': '1.2.3',
        'apkUrl': 'https://dl.latchapp.top/downloads/app-release.apk',
        'sha256': 'not-a-valid-sha256',
      }),
      throwsFormatException,
    );
  });
}
