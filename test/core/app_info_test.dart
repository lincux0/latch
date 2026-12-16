import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/app_info.dart';

void main() {
  test('AppInfo version default matches pubspec version', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*([^+\s]+)',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull);
    expect(AppInfo.version, match!.group(1));
  });
}
