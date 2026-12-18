import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/app_info.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/core/update/app_update.dart';
import 'package:latch/features/settings/presentation/settings_page.dart';
import 'package:latch/widgets/compact_switch_list_tile.dart';
import 'package:latch/widgets/surface_card.dart';
import 'package:material_ui/material_ui.dart';

class _FakeAppUpdateService implements AppUpdateService {
  AppRelease? latest;
  Object? fetchError;
  Object? installError;
  String downloadPath = '/cache/latch-update.apk';
  UpdateInstallStatus installStatus = UpdateInstallStatus.started;
  final List<String> openedUrls = <String>[];
  final List<String> installedPaths = <String>[];
  String? installedSha256;
  int downloadCalls = 0;

  @override
  Future<AppRelease?> fetchLatest() async {
    final error = fetchError;
    if (error != null) {
      throw error;
    }
    return latest;
  }

  @override
  Future<String> downloadApk(
    AppRelease release, {
    void Function(double progress)? onProgress,
  }) async {
    downloadCalls++;
    onProgress?.call(0.5);
    onProgress?.call(1);
    return downloadPath;
  }

  @override
  Future<UpdateInstallStatus> installApk(String path, {String? sha256}) async {
    installedPaths.add(path);
    installedSha256 = sha256;
    final error = installError;
    if (error != null) {
      throw error;
    }
    return installStatus;
  }

  @override
  Future<void> openUrl(String url) async {
    openedUrls.add(url);
  }
}

void main() {
  Future<void> pumpSettingsPage(
    WidgetTester tester,
    InMemorySecureKeyValueStore store,
    AppUpdateService updateService,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secureKeyValueStoreProvider.overrideWithValue(store),
          appUpdateServiceProvider.overrideWithValue(updateService),
        ],
        child: MaterialApp(
          theme: LatchTheme.dark(),
          home: const SettingsPage(),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> tapSetting(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey<String>(key));
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        120,
        scrollable: find
            .descendant(
              of: find.byType(SettingsPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
    }
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pump();
  }


  Future<void> openAboutAndCheckUpdate(WidgetTester tester) async {
    await tapSetting(tester, 'settings-about-tile');
    await tester.pump(const Duration(milliseconds: 350));
    final tile = find.byKey(
      const ValueKey<String>('about-check-update-tile'),
    );
    await tester.ensureVisible(tile);
    await tester.pump();
    await tester.tap(tile);
    await tester.pump();
  }

  testWidgets('adjusts sample interval and grouped command toggles', (
    tester,
  ) async {
    final store = InMemorySecureKeyValueStore();
    await pumpSettingsPage(tester, store, _FakeAppUpdateService());

    final valueFinder = find.byKey(
      const ValueKey<String>('settings-interval-value'),
    );
    expect(tester.widget<Text>(valueFinder).data, '3.0 秒');
    final slider = tester.widget<Slider>(
      find.byKey(const ValueKey<String>('settings-interval-slider')),
    );
    slider.onChanged!(1.0);
    await tester.pump();
    expect(tester.widget<Text>(valueFinder).data, '1.0 秒');

    final sendCard = find.ancestor(
      of: find.byKey(const ValueKey<String>('settings-send-on-enter-switch')),
      matching: find.byType(SurfaceCard),
    );
    final skipCard = find.ancestor(
      of: find.byKey(
        const ValueKey<String>('settings-skip-mutating-confirm-switch'),
      ),
      matching: find.byType(SurfaceCard),
    );
    expect(sendCard, findsOneWidget);
    expect(skipCard, findsOneWidget);
    expect(tester.element(sendCard), same(tester.element(skipCard)));
    final sendY = tester
        .getRect(
          find.byKey(const ValueKey<String>('settings-send-on-enter-switch')),
        )
        .top;
    final skipY = tester
        .getRect(
          find.byKey(
            const ValueKey<String>('settings-skip-mutating-confirm-switch'),
          ),
        )
        .top;
    expect(skipY, greaterThan(sendY));

    await tapSetting(tester, 'settings-send-on-enter-switch');
    await tapSetting(tester, 'settings-quick-actions-switch');
    await tapSetting(tester, 'settings-skip-mutating-confirm-switch');
    await tapSetting(tester, 'settings-auto-connect-switch');
    await tapSetting(tester, 'settings-background-keep-alive-switch');
    await tapSetting(tester, 'settings-host-region-switch');
    await tapSetting(tester, 'settings-agent-work-collapse-switch');
    await tapSetting(tester, 'settings-agent-work-process-switch');
    expect(
      find.byKey(const ValueKey<String>('settings-appearance-tile')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('theme-toggle-button')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('settings-liquid-glass-switch')),
      findsNothing,
    );

    final saved = jsonDecode(
      store.snapshot()['latch.settings.v1']!,
    ) as Map<String, dynamic>;
    expect(saved['sampleIntervalMs'], 1000);
    expect(saved['sendCommandOnEnter'], false);
    expect(saved['showQuickActions'], false);
    expect(saved['skipMutatingConfirmation'], true);
    expect(saved['autoConnect'], true);
    expect(saved['backgroundKeepAlive'], false);
    expect(saved['showHostRegion'], true);
    expect(saved['showAgentWorkProcess'], false);
    expect(saved['collapseAgentWorkProcess'], false);
    expect(saved['liquidGlass'], true);
    expect(saved['palette'], 'teal');
    expect(saved['paletteDepth'], 0.5);
  });

  testWidgets('check update tile reports when current version is latest', (
    tester,
  ) async {
    final store = InMemorySecureKeyValueStore();
    final updateService = _FakeAppUpdateService()
      ..latest = AppRelease(
        version: AppInfo.version,
        apkUrl: 'https://dl.latchapp.top/downloads/app-release.apk',
      );
    await pumpSettingsPage(tester, store, updateService);

    await openAboutAndCheckUpdate(tester);
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      find.text('当前已是最新版本（v${AppInfo.version}）'),
      findsWidgets,
    );
    expect(updateService.downloadCalls, 0);
  });


  testWidgets('check update entry lives in about page instead of settings', (
    tester,
  ) async {
    final store = InMemorySecureKeyValueStore();
    final updateService = _FakeAppUpdateService();
    await pumpSettingsPage(tester, store, updateService);

    expect(
      find.byKey(const ValueKey<String>('settings-check-update-tile')),
      findsNothing,
    );
    await tapSetting(tester, 'settings-about-tile');
    await tester.pump(const Duration(milliseconds: 350));
    expect(
      find.byKey(const ValueKey<String>('about-check-update-tile')),
      findsOneWidget,
    );
    expect(find.text('检查更新'), findsOneWidget);
    expect(find.text('当前版本 v${AppInfo.version}'), findsNothing);
  });

  testWidgets(
    'update prompt explains bypass and can be declined without download',
    (tester) async {
      final store = InMemorySecureKeyValueStore();
      final updateService = _FakeAppUpdateService()
        ..latest = const AppRelease(
          version: '9.9.9',
          apkUrl: 'https://dl.latchapp.top/downloads/app-release.apk',
          sha256: 'deadbeef',
        );
      await pumpSettingsPage(tester, store, updateService);

      await openAboutAndCheckUpdate(tester);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.byKey(const ValueKey<String>('update-fdroid-notice')),
        findsOneWidget,
      );
      expect(find.textContaining('绕过 F-Droid 的更新检查'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('update-cancel-button')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const ValueKey<String>('update-dialog')), findsNothing);
      expect(updateService.downloadCalls, 0);
      expect(updateService.installedPaths, isEmpty);
    },
  );

  testWidgets('check update downloads new release and launches installer', (
    tester,
  ) async {
    final store = InMemorySecureKeyValueStore();
    final updateService = _FakeAppUpdateService()
      ..latest = const AppRelease(
        version: '9.9.9',
        apkUrl: 'https://dl.latchapp.top/downloads/app-release.apk',
        sha256: 'deadbeef',
        notes: '- 新版本更新说明',
      );
    await pumpSettingsPage(tester, store, updateService);

    await openAboutAndCheckUpdate(tester);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey<String>('update-dialog')), findsOneWidget);
    expect(find.text('发现新版本 v9.9.9'), findsOneWidget);
    expect(find.text('- 新版本更新说明'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('update-fdroid-notice')),
      findsOneWidget,
    );
    expect(find.textContaining('绕过 F-Droid 的更新检查'), findsOneWidget);
    expect(find.text('暂不更新'), findsOneWidget);
    expect(find.text('仍从官网更新'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('update-install-button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 250));
    expect(updateService.downloadCalls, 1);
    expect(updateService.installedPaths, <String>['/cache/latch-update.apk']);
    expect(updateService.installedSha256, 'deadbeef');
    expect(find.byKey(const ValueKey<String>('update-dialog')), findsNothing);
    expect(find.text('已调起系统安装器'), findsOneWidget);
  });

  testWidgets('update install resumes automatically after permission grant', (
    tester,
  ) async {
    final store = InMemorySecureKeyValueStore();
    final updateService = _FakeAppUpdateService()
      ..latest = const AppRelease(
        version: '9.9.9',
        apkUrl: 'https://dl.latchapp.top/downloads/app-release.apk',
        sha256: 'deadbeef',
      )
      ..installStatus = UpdateInstallStatus.permissionRequired;
    await pumpSettingsPage(tester, store, updateService);

    await openAboutAndCheckUpdate(tester);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(
      find.byKey(const ValueKey<String>('update-install-button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 150));
    expect(updateService.installedPaths, hasLength(1));
    expect(find.textContaining('允许 Latch 安装应用'), findsOneWidget);
    expect(find.text('继续安装'), findsOneWidget);

    updateService.installStatus = UpdateInstallStatus.started;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
    expect(updateService.installedPaths, hasLength(2));
    expect(find.byKey(const ValueKey<String>('update-dialog')), findsNothing);
    expect(find.text('已调起系统安装器'), findsOneWidget);
  });

  testWidgets('retry redownloads APK after install checksum failure', (
    tester,
  ) async {
    const validSha =
        'ddc92d00662ac174f3b779d6d6e5d8a07bd614f781514242cfe005bc69501e94';
    final store = InMemorySecureKeyValueStore();
    final updateService = _FakeAppUpdateService()
      ..latest = const AppRelease(
        version: '9.9.9',
        apkUrl: 'https://dl.latchapp.top/downloads/app-release.apk',
        sha256: validSha,
      )
      ..installError = StateError('APK SHA-256 mismatch');
    await pumpSettingsPage(tester, store, updateService);

    await openAboutAndCheckUpdate(tester);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(
      find.byKey(const ValueKey<String>('update-install-button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(updateService.downloadCalls, 1);
    expect(updateService.installedPaths, hasLength(1));
    expect(find.byKey(const ValueKey<String>('update-error')), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);

    updateService.installError = null;
    await tester.tap(
      find.byKey(const ValueKey<String>('update-install-button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 250));
    expect(updateService.downloadCalls, 2);
    expect(updateService.installedPaths, hasLength(2));
    expect(find.byKey(const ValueKey<String>('update-dialog')), findsNothing);
    expect(find.text('已调起系统安装器'), findsOneWidget);
  });
  testWidgets('settings switches use compact vertical scale', (tester) async {
    final store = InMemorySecureKeyValueStore();
    await pumpSettingsPage(tester, store, _FakeAppUpdateService());
    final tile = tester.widget<SwitchListTile>(
      find.byKey(const ValueKey<String>('settings-send-on-enter-switch')),
    );
    expect(tile, isA<CompactSwitchListTile>());
    final transformFinder = find.descendant(
      of: find.byKey(
        const ValueKey<String>('settings-send-on-enter-switch'),
      ),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Transform &&
            (widget.transform.storage[5] - 0.8).abs() < 0.001,
      ),
    );
    expect(transformFinder, findsOneWidget);
  });

}
