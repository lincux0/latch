import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/core/update/app_update.dart';
import 'package:latch/features/settings/presentation/about_page.dart';
import 'package:latch_windows/platform/windows_platform_bridge.dart';
import 'package:latch_windows/platform/windows_platform_policy.dart';
import 'package:latch_windows/platform/windows_provider_overrides.dart';
import 'package:latch_windows/platform/windows_store_update_service.dart';
import 'package:material_ui/material_ui.dart';

class _FakeBridge extends WindowsPlatformBridge {
  _FakeBridge({this.opened = true});

  final bool opened;
  final List<String> openedUrls = <String>[];

  @override
  Future<bool> openUrl(String url) async {
    openedUrls.add(url);
    return opened;
  }
}

void main() {
  test('Windows Store policy enables Store-managed update UI', () {
    expect(windowsPlatformPolicy.storeManagedUpdates, isFalse);
    expect(windowsStorePlatformPolicy.storeManagedUpdates, isTrue);
    expect(windowsPlatformPolicy.showManualUpdateCheck, isFalse);
    expect(windowsStorePlatformPolicy.showManualUpdateCheck, isFalse);
    expect(windowsPlatformPolicy.fontFamily, 'Segoe UI');
    expect(
      windowsPlatformPolicy.fontFamilyFallback,
      contains('Microsoft YaHei UI'),
    );
    expect(kWindowsStoreBuild, isFalse);
  });

  test(
    'Store managed update service disables manifest and installer flows',
    () async {
      final bridge = _FakeBridge(opened: false);
      final service = WindowsStoreManagedUpdateService(bridge);
      expect(await service.fetchLatest(), isNull);
      await expectLater(
        service.downloadApk(
          const AppRelease(
            version: '1.2.9.2',
            apkUrl: 'https://example.com/setup.exe',
            sha256: 'a1b2c3d4e5f60718293a4b5c6d7e8f901234567890abcdefabcdef0123456789',
          ),
        ),
        throwsA(isA<UnsupportedError>()),
      );
      await expectLater(
        service.installApk('setup.exe'),
        throwsA(isA<UnsupportedError>()),
      );
      await expectLater(
        service.openUrl('file:///c:/windows/system32/calc.exe'),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        service.openUrl('https://latchapp.top'),
        throwsA(isA<StateError>()),
      );
      expect(bridge.openedUrls, <String>['https://latchapp.top']);
    },
  );

  testWidgets(
    'Store build About page hides manual updater and shows Store row',
    (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        buildWindowsProviderScope(
          storeManagedUpdates: true,
          secureStore: InMemorySecureKeyValueStore(),
          child: MaterialApp(theme: LatchTheme.dark(), home: const AboutPage()),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('about-store-update-tile')),
        findsOneWidget,
      );
      expect(find.text('由 Microsoft Store 自动提供更新'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('about-check-update-tile')),
        findsNothing,
      );
      expect(find.textContaining('F-Droid'), findsNothing);
      expect(find.textContaining('APK'), findsNothing);
    },
  );
}
