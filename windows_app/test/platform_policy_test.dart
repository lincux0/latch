import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/core/update/app_update.dart';
import 'package:latch/features/settings/presentation/about_page.dart';
import 'package:latch/features/settings/presentation/settings_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:latch_windows/platform/windows_provider_overrides.dart';

class _FakeUpdateService implements AppUpdateService {
  int fetchCalls = 0;
  int downloadCalls = 0;
  final List<String> installedPaths = <String>[];
  final List<String> openedUrls = <String>[];

  @override
  Future<AppRelease?> fetchLatest() async {
    fetchCalls++;
    return null;
  }

  @override
  Future<String> downloadApk(
    AppRelease release, {
    void Function(double progress)? onProgress,
  }) async {
    downloadCalls++;
    onProgress?.call(1);
    return r'C:\Users\tester\AppData\Local\Latch\updates\latch-setup.exe';
  }

  @override
  Future<UpdateInstallStatus> installApk(String path, {String? sha256}) async {
    installedPaths.add(path);
    return UpdateInstallStatus.started;
  }

  @override
  Future<void> openUrl(String url) async {
    openedUrls.add(url);
  }
}

Future<void> _pump(
  WidgetTester tester,
  Widget page,
  AppUpdateService service, {
  Map<String, String>? stored,
}) async {
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    buildWindowsProviderScope(
      secureStore: InMemorySecureKeyValueStore(stored),
      updateService: service,
      child: MaterialApp(theme: LatchTheme.dark(), home: page),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('Windows settings hide Android background keep-alive switch', (
    tester,
  ) async {
    await _pump(tester, const SettingsPage(), _FakeUpdateService());

    expect(
      find.byKey(const ValueKey<String>('settings-auto-connect-switch')),
      findsOneWidget,
    );
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pump();
    expect(
      find.byKey(
        const ValueKey<String>('settings-background-keep-alive-switch'),
      ),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('settings-host-region-switch')),
      findsOneWidget,
    );
    expect(find.textContaining('Android'), findsNothing);
  });

  testWidgets('Windows skip-confirmation copy uses Windows Hello wording', (
    tester,
  ) async {
    await _pump(
      tester,
      const SettingsPage(),
      _FakeUpdateService(),
      stored: <String, String>{
        'latch.settings.v1': jsonEncode(<String, Object>{
          'skipMutatingConfirmation': true,
        }),
      },
    );
    final scrollable = find
        .descendant(
          of: find.byType(SettingsPage),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.byKey(
        const ValueKey<String>('settings-skip-mutating-confirm-switch'),
      ),
      120,
      scrollable: scrollable,
    );
    await tester.pump();
    expect(find.textContaining('Windows Hello'), findsOneWidget);
    expect(find.textContaining('生物识别'), findsNothing);
  });

  testWidgets('Windows About page hides manual update check button', (
    tester,
  ) async {
    final service = _FakeUpdateService();
    await _pump(tester, const AboutPage(), service);

    expect(
      find.byKey(const ValueKey<String>('about-check-update-tile')),
      findsNothing,
    );
    expect(find.text('检查更新'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('about-store-update-tile')),
      findsNothing,
    );
    expect(service.fetchCalls, 0);
  });
}
