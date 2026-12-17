import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'F-Droid metadata, recipe, fastlane files, and toolchain pins stay in sync',
    () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final versionMatch = RegExp(
        r'^version:\s*([^+\s]+)\+(\d+)\s*$',
        multiLine: true,
      ).firstMatch(pubspec);
      expect(versionMatch, isNotNull);
      final versionName = versionMatch!.group(1)!;
      final versionCode = versionMatch.group(2)!;

      for (final locale in ['en-US', 'zh-CN']) {
        final base = 'fastlane/metadata/android/$locale';
        for (final path in [
          '$base/title.txt',
          '$base/short_description.txt',
          '$base/full_description.txt',
          '$base/changelogs/$versionCode.txt',
          '$base/images/icon.png',
        ]) {
          expect(File(path).existsSync(), isTrue, reason: 'Missing $path');
        }
        final title = File('$base/title.txt').readAsStringSync().trim();
        expect(title, isNotEmpty);
        expect(title.length, lessThanOrEqualTo(50));
        final short = File('$base/short_description.txt')
            .readAsStringSync()
            .trim();
        expect(short, isNotEmpty);
        expect(short.length, lessThanOrEqualTo(80));
        expect(short.endsWith('.'), isFalse);
        final full = File('$base/full_description.txt').readAsStringSync();
        expect(full.length, lessThanOrEqualTo(4000));
        final changelog = File('$base/changelogs/$versionCode.txt')
            .readAsStringSync();
        expect(changelog, isNotEmpty);
        expect(changelog.length, lessThanOrEqualTo(500));
      }
      final screenshots =
          Directory('fastlane/metadata/android/en-US/images/phoneScreenshots')
              .listSync()
              .whereType<File>()
              .where(
                (file) => RegExp(r'[/\\]\d+\.(png|jpe?g)$').hasMatch(file.path),
              )
              .toList();
      expect(screenshots.length, greaterThanOrEqualTo(2));

      final recipe = File('tool/fdroid/com.latch.latch.yml').readAsStringSync();
      expect(recipe, contains("versionName: '$versionName'"));
      expect(recipe, contains('versionCode: $versionCode'));
      expect(recipe, isNot(contains('commit: v$versionName')));
      expect(
        RegExp(
          r'^\s+commit: [0-9a-f]{40,64}\s*$',
          multiLine: true,
        ).hasMatch(recipe),
        isTrue,
        reason: 'Builds.commit must be the full commit hash, not a tag',
      );
      expect(
        recipe,
        contains(
          'AllowedAPKSigningKeys: '
          '3471c226841e610c986d2d7d1c6df82c0cf7c4249aab7ce0b649fcbd605e001c',
        ),
      );
      expect(
        recipe,
        contains(
          'Binaries: https://github.com/lincux0/latch/releases/download/v%v/'
          'app-release.apk',
        ),
      );
      expect(recipe, contains('ndk: 28.2.13676358'));
      expect(recipe, contains('java-17-openjdk-amd64'));

      final rustToolchain = File('rust-toolchain.toml').readAsStringSync();
      final rustMatch = RegExp(
        r'^channel = "([^"]+)"',
        multiLine: true,
      ).firstMatch(rustToolchain);
      expect(rustMatch, isNotNull);
      final rustVersion = rustMatch!.group(1)!;
      final workflow = File('.github/workflows/build_android.yml')
          .readAsStringSync();
      expect(workflow, contains('LATCH_RUST_TOOLCHAIN: "$rustVersion"'));
      expect(workflow, contains('uses: dtolnay/rust-toolchain@$rustVersion'));
      expect(workflow, contains('flutter-version: 3.50.3'));
      expect(
        workflow,
        contains(r'echo "code=$VERSION_CODE" >> "$GITHUB_OUTPUT"'),
      );
      expect(workflow, isNot(contains(r'$((1000 + GITHUB_RUN_NUMBER))')));
    },
  );
}
