import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('brand icon is propagated to Flutter, Android and iOS assets', () {
    expect(File('assets/branding/app_icon.svg').existsSync(), isTrue);
    expect(File('assets/branding/app_icon.png').lengthSync(), greaterThan(0));
    for (final density in const <String>[
      'mdpi',
      'hdpi',
      'xhdpi',
      'xxhdpi',
      'xxxhdpi',
    ]) {
      final base = 'android/app/src/main/res/mipmap-$density';
      expect(File('$base/ic_launcher.png').lengthSync(), greaterThan(0));
      expect(
        File('$base/ic_launcher_foreground.png').lengthSync(),
        greaterThan(0),
      );
      expect(
        File('$base/ic_launcher_background.png').lengthSync(),
        greaterThan(0),
      );
    }
    final adaptive = File(
      'android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml',
    ).readAsStringSync();
    expect(adaptive, contains('@mipmap/ic_launcher_background'));
    expect(adaptive, contains('@mipmap/ic_launcher_foreground'));
    expect(
      File('android/app/src/main/res/drawable-xxxhdpi/launch_logo.png')
          .lengthSync(),
      greaterThan(0),
    );
    expect(
      File('ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json')
          .readAsStringSync(),
      contains('Icon-App-1024x1024@1x.png'),
    );
    expect(
      File(
        'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png',
      ).lengthSync(),
      greaterThan(0),
    );
    expect(
      File('ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage.png')
          .lengthSync(),
      greaterThan(0),
    );
  });
}
