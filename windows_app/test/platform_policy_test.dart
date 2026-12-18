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
  _FakeUpdateService({this.latest});

  AppRelease? latest;
  int fetchCalls = 0;
  int downloadCalls = 0;
  final List<String> installedPaths = <String>[];
  final List<String> openedUrls = <String>[];

  @override
  Future<AppRelease?> fetchLatest() async {
    fetchCalls++;
    return latest;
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

const _release = AppRelease(
  version: '1.2.10.1',
  apkUrl: 'https://dl.latchapp.top/downloads/Latch-Setup-x64.exe',
  sha256: 'a1b2c3d4e5f60718293a4b5c6d7e8f901234567890abcdefabcdef0123456789',
  notes: 'Windows 更新说明',
);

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

  testWidgets('Windows update dialog uses installer wording without F-Droid', (
    tester,
  ) async {
    final service = _FakeUpdateService(latest: _release);
    await _pump(tester, const AboutPage(), service);

    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('about-check-update-tile')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('about-check-update-tile')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const ValueKey<String>('update-dialog')), findsOneWidget);
    expect(find.textContaining('Windows 安装包'), findsOneWidget);
    expect(find.textContaining('F-Droid'), findsNothing);
    expect(find.textContaining('APK'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('update-install-button')),
        matching: find.text('下载并更新'),
      ),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('update-install-button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));

    expect(service.downloadCalls, 1);
    expect(service.installedPaths, hasLength(1));
    expect(find.text('已启动 Windows 安装程序'), findsOneWidget);
  });
}
