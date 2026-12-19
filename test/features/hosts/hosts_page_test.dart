import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/app.dart';
import 'package:latch/core/app_info.dart';
import 'package:latch/core/gateway/gateway_providers.dart';
import 'package:latch/core/gateway/host_console_gateway.dart';
import 'package:latch/core/security/credential_vault.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/core/settings/app_settings.dart';
import 'package:latch/core/theme/app_tokens.dart';
import 'package:latch/core/update/app_update.dart';
import 'package:latch/features/hosts/data/host_geo_lookup.dart';
import 'package:latch/features/hosts/data/host_repository.dart';
import 'package:latch/features/hosts/models/host_connection.dart';
import 'package:latch/features/hosts/models/host_profile.dart';
import 'package:latch/features/hosts/state/host_controllers.dart';
import 'package:latch/features/settings/presentation/appearance_page.dart';
import 'package:latch/features/settings/presentation/settings_page.dart';
import 'package:latch/features/workspace/presentation/host_workspace_page.dart';
import 'package:latch/widgets/pill_badge.dart';
import 'package:latch/widgets/surface_card.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/console_fakes.dart';
import '../../support/fakes.dart';

class _FakeHostGeoLookup implements HostGeoLookup {
  final Map<String, HostGeoInfo?> results = <String, HostGeoInfo?>{};
  final List<String> requestedHosts = <String>[];

  @override
  Future<HostGeoInfo?> lookup(String host) async {
    requestedHosts.add(host);
    return results[host];
  }

  @override
  Future<void> close() async {}
}

class _FakeAppUpdateService implements AppUpdateService {
  AppRelease? latest;
  Object? fetchError;
  String downloadPath = '/cache/latch-update.apk';
  UpdateInstallStatus installStatus = UpdateInstallStatus.started;
  final List<String> openedUrls = <String>[];
  final List<String> installedPaths = <String>[];
  String? installedSha256;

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
    onProgress?.call(0.5);
    onProgress?.call(1);
    return downloadPath;
  }

  @override
  Future<UpdateInstallStatus> installApk(String path, {String? sha256}) async {
    installedPaths.add(path);
    installedSha256 = sha256;
    return installStatus;
  }

  @override
  Future<void> openUrl(String url) async {
    openedUrls.add(url);
  }
}

SystemMetricsView _healthMetrics({
  required DateTime timestamp,
  double cpu = 20,
  double memoryPercent = 50,
  double disk = 40,
}) {
  const totalMb = 2048;
  return SystemMetricsView(
    timestamp: timestamp,
    cpuUsagePercent: cpu,
    loadAvg1m: 0.4,
    memUsedMb: (totalMb * memoryPercent / 100).round(),
    memTotalMb: totalMb,
    swapUsedMb: 0,
    diskRootPercent: disk,
    netRxKbps: 1,
    netTxKbps: 1,
  );
}

void main() {
  late InMemorySecureKeyValueStore store;
  late FakeBiometricAuthenticator biometrics;
  late FakeHostSessionGateway gateway;
  late _FakeHostGeoLookup geoLookup;
  late _FakeAppUpdateService updateService;
  late FakeHostConsoleGateway consoleGateway;

  const host = HostProfile(
    id: 'h1',
    name: '东京生产',
    host: '203.0.113.10',
    port: 22,
    username: 'deploy',
    osTag: 'Ubuntu 24.04',
  );
  const credential = HostCredential(
    authMethod: HostAuthMethod.password,
    secret: 'super-secret',
  );

  setUp(() {
    store = InMemorySecureKeyValueStore();
    biometrics = FakeBiometricAuthenticator();
    gateway = FakeHostSessionGateway();
    geoLookup = _FakeHostGeoLookup();
    updateService = _FakeAppUpdateService();
    consoleGateway = FakeHostConsoleGateway();
  });

  tearDown(() {
    consoleGateway.dispose();
  });

  Finder onlineStatus(String hostId) => find.byWidgetPredicate(
    (widget) =>
        widget is Text &&
        widget.key == ValueKey<String>('host-status-$hostId') &&
        widget.data == '在线',
  );

  void configurePhoneView(WidgetTester tester) {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> pumpLatchApp(WidgetTester tester) async {
    configurePhoneView(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secureKeyValueStoreProvider.overrideWithValue(store),
          biometricAuthenticatorProvider.overrideWithValue(biometrics),
          hostSessionGatewayProvider.overrideWithValue(gateway),
          hostGeoLookupProvider.overrideWithValue(geoLookup),
          appUpdateServiceProvider.overrideWithValue(updateService),
          hostConsoleGatewayProvider.overrideWithValue(consoleGateway),
        ],
        child: const LatchApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> seedHost({String? knownFingerprint}) async {
    await HostRepository(store)
        .saveHosts([host.copyWith(knownFingerprint: knownFingerprint)]);
    await CredentialVault(
      store,
      biometrics,
    ).saveCredential(host.id, credential);
  }

  Future<void> pumpUntilFound(
    WidgetTester tester,
    Finder finder, {
    int attempts = 40,
  }) async {
    for (var i = 0; i < attempts; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (finder.evaluate().isNotEmpty) {
        return;
      }
    }
    fail('Timed out waiting for $finder');
  }

  testWidgets('settings button opens settings page', (tester) async {
    await pumpLatchApp(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('home-app-icon')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey<String>('home-app-icon'))),
      const Size(42, 42),
    );
    expect(find.text('Latch'), findsNothing);
    expect(find.text('主机 · VPS 运维与 CLI Agent 控制台'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('connect-all-hosts-button')),
      findsOneWidget,
    );
    final settingsIcon = tester.widget<Icon>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('settings-button')),
        matching: find.byType(Icon),
      ),
    );
    final connectIcon = tester.widget<Icon>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('connect-all-hosts-button')),
        matching: find.byType(Icon),
      ),
    );
    expect(settingsIcon.size, 24);
    expect(connectIcon.size, 24);
    expect(settingsIcon.icon, Icons.settings_outlined);
    expect(connectIcon.icon, Icons.link_rounded);
    expect(
      find.byKey(const ValueKey<String>('theme-toggle-button')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey<String>('settings-button')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('theme-toggle-button')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('settings-add-host-tile')),
      findsOneWidget,
    );
    expect(find.text('设备状态采样间隔'), findsOneWidget);
    expect(find.text('回车键发送命令'), findsOneWidget);
    expect(find.text('快捷动作'), findsOneWidget);
    expect(find.text('变更命令无需确认'), findsOneWidget);

    final appearanceTile = find.byKey(
      const ValueKey<String>('settings-appearance-tile'),
    );
    await tester.scrollUntilVisible(
      appearanceTile,
      120,
      scrollable: find
          .descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(appearanceTile);
    await tester.pumpAndSettle();
    await tester.tap(appearanceTile);
    await tester.pumpAndSettle();
    expect(find.byType(AppearancePage), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('theme-toggle-button')),
      findsOneWidget,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('settings-about-tile')),
      120,
      scrollable: find
          .descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.byKey(const ValueKey<String>('settings-about-tile')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('about-app-icon')),
      findsOneWidget,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey<String>('about-app-icon'))),
      const Size(76, 76),
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('about-version')))
          .data,
      AppInfo.version,
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('about-developer')))
          .data,
      'zavier',
    );
    expect(find.byKey(const ValueKey<String>('about-github')), findsOneWidget);
    expect(find.text(AppInfo.githubUrl), findsNothing);
    final githubButton = find.byKey(
      const ValueKey<String>('about-github-button'),
    );
    expect(githubButton, findsOneWidget);
    await tester.ensureVisible(githubButton);
    await tester.pump();
    await tester.tap(githubButton);
    await tester.pump();
    expect(updateService.openedUrls, <String>[AppInfo.githubUrl]);
  });

  testWidgets(
    'connected host card opens workspace by tapping and disconnects from menu',
    (tester) async {
      geoLookup.results['203.0.113.10'] = const HostGeoInfo(
        countryCode: 'JP',
        country: '日本',
      );
      await seedHost(knownFingerprint: 'SHA256:known');
      await pumpLatchApp(tester);
      await tester.pumpAndSettle();

      // Host region lookup stays off by default to avoid third-party requests.
      expect(geoLookup.requestedHosts, isEmpty);
      expect(
        find.byKey(const ValueKey<String>('host-region-h1')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('host-flag-h1')),
        findsNothing,
      );
      expect(find.byIcon(Icons.dns_rounded), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byIcon(Icons.dns_rounded),
          matching: find.byType(Container),
        ),
        findsNothing,
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(LatchApp)),
      );
      await container.read(appSettingsProvider.notifier).setShowHostRegion(true);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('host-connect-h1')));
      await pumpUntilFound(tester, onlineStatus('h1'));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const ValueKey<String>('host-open-h1')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('host-disconnect-h1')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('host-flag-h1')),
        findsOneWidget,
      );
      expect(find.text('🇯🇵'), findsOneWidget);
      expect(find.text('🇯🇵 日本'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('host-region-h1')),
        findsNothing,
      );
      expect(find.byIcon(Icons.dns_rounded), findsNothing);
      final card = find.byKey(const ValueKey<String>('host-card-h1'));
      expect(tester.widget<SurfaceCard>(card), isA<SurfaceCard>());
      expect(
        find.descendant(of: card, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
      expect(find.text('42 ms'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('add-host-button')),
        findsNothing,
      );
      expect(find.byType(FloatingActionButton), findsNothing);

      final menuButton = tester.widget<PopupMenuButton<String>>(
        find.byKey(const ValueKey<String>('host-menu-h1')),
      );
      expect(menuButton.elevation, 0);
      expect(menuButton.shadowColor, Colors.transparent);
      expect(menuButton.surfaceTintColor, Colors.transparent);
      expect(
        menuButton.style?.backgroundColor?.resolve(<WidgetState>{}),
        Colors.transparent,
      );
      final settingsButton = tester.widget<IconButton>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('settings-button')),
          matching: find.byType(IconButton),
        ),
      );
      expect(
        settingsButton.style?.backgroundColor?.resolve(<WidgetState>{}),
        isNull,
      );

      await tester.tap(card);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(HostWorkspacePage), findsOneWidget);
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.byKey(const ValueKey<String>('host-menu-h1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final disconnect = find.byKey(
        const ValueKey<String>('host-menu-disconnect-h1'),
      );
      expect(disconnect, findsOneWidget);
      await tester.tap(disconnect);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(gateway.disconnectCalls, <String>['h1']);
      await pumpUntilFound(
        tester,
        find.byKey(const ValueKey<String>('host-connect-h1')),
      );
    },
  );

  testWidgets('empty state adds a host through the bottom sheet form', (
    tester,
  ) async {
    await pumpLatchApp(tester);
    await tester.pumpAndSettle();

    expect(find.text('还没有主机'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('add-host-button')), findsNothing);
    await tester.tap(find.byKey(const ValueKey<String>('empty-add-host')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('host-name-field')),
      '东京生产',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('host-address-field')),
      '203.0.113.10',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('host-port-field')),
      '2222',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('host-username-field')),
      'deploy',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('host-os-tag-field')),
      'Ubuntu 24.04',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('host-secret-field')),
      'super-secret',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('save-host-button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('save-host-button')));
    await tester.pumpAndSettle();

    expect(find.text('东京生产'), findsOneWidget);
    expect(find.text('deploy@203.0.113.10:2222'), findsNothing);
    expect(find.text('Ubuntu 24.04'), findsOneWidget);
    expect(find.text('快捷连接'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('add-host-button')), findsNothing);

    final hosts = await HostRepository(store).loadHosts();
    expect(hosts, hasLength(1));
    expect(hosts.single.port, 2222);
    final saved = await CredentialVault(
      store,
      biometrics,
    ).readCredential(hosts.single.id, reference: hosts.single.credentialRef);
    expect(saved?.secret, 'super-secret');
  });

  testWidgets('add host action lives in settings and saves a new host', (
    tester,
  ) async {
    await seedHost(knownFingerprint: 'SHA256:known');
    await pumpLatchApp(tester);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('add-host-button')), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
    await tester.tap(find.byKey(const ValueKey<String>('settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('settings-add-host-tile')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('host-name-field')),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('host-name-field')),
      '伦敦节点',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('host-address-field')),
      '203.0.113.30',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('host-username-field')),
      'deploy',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('host-secret-field')),
      'super-secret',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('save-host-button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('save-host-button')));
    await tester.pumpAndSettle();

    expect(find.text('主机已添加'), findsOneWidget);
    final hosts = await HostRepository(store).loadHosts();
    expect(hosts.map((host) => host.name), contains('伦敦节点'));
  });

  testWidgets(
    'first connection shows TOFU sheet and persists trusted fingerprint',
    (tester) async {
      await seedHost();
      gateway.fingerprintValue = 'SHA256:tofu-demo';
      await pumpLatchApp(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('host-connect-h1')));
      await pumpUntilFound(tester, find.text('首次连接信任确认'));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('SHA256:tofu-demo'), findsOneWidget);
      expect(gateway.connectCalls, isEmpty);
      expect(biometrics.authenticateCalls, 0);

      await tester.tap(find.byKey(const ValueKey<String>('tofu-trust-button')));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('首次连接信任确认').evaluate().isEmpty) {
          break;
        }
      }
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('首次连接信任确认'), findsNothing);
      expect(find.text('指纹已固定'), findsNothing);
      expect(find.text('deploy@203.0.113.10:22'), findsNothing);
      final hosts = await HostRepository(store).loadHosts();
      expect(hosts.single.knownFingerprint, 'SHA256:tofu-demo');
      final rawHosts = jsonDecode(store.snapshot()['latch.hosts.v1']!) as List;
      expect((rawHosts.single as Map)['knownFingerprint'], 'SHA256:tofu-demo');
    },
  );

  testWidgets(
    'editing connected host keeps session for rename and disconnects on endpoint change',
    (tester) async {
      await seedHost(knownFingerprint: 'SHA256:known');
      await pumpLatchApp(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('host-connect-h1')));
      await pumpUntilFound(tester, onlineStatus('h1'));

      Future<void> settleUi() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump(const Duration(milliseconds: 150));
      }

      Future<void> openEdit() async {
        await tester.tap(find.byKey(const ValueKey<String>('host-menu-h1')));
        await settleUi();
        await tester.tap(find.text('编辑主机'));
        await settleUi();
      }

      await openEdit();
      await tester.enterText(
        find.byKey(const ValueKey<String>('host-name-field')),
        '东京生产二号',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('save-host-button')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('save-host-button')));
      await settleUi();

      expect(gateway.disconnectCalls, isEmpty);
      expect(onlineStatus('h1'), findsOneWidget);
      expect(find.text('东京生产二号'), findsOneWidget);

      await openEdit();
      await tester.enterText(
        find.byKey(const ValueKey<String>('host-address-field')),
        '203.0.113.20',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('save-host-button')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('save-host-button')));
      await pumpUntilFound(
        tester,
        find.byKey(const ValueKey<String>('host-connect-h1')),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(gateway.disconnectCalls, ['h1']);
      expect(
        find.byKey(const ValueKey<String>('host-connect-h1')),
        findsOneWidget,
      );
      final hosts = await HostRepository(store).loadHosts();
      expect(hosts.single.host, '203.0.113.20');
      expect(hosts.single.knownFingerprint, isNull);
    },
  );

  testWidgets('host card hides fingerprint badge and endpoint info', (
    tester,
  ) async {
    geoLookup.results['203.0.113.10'] = const HostGeoInfo(
      countryCode: 'US',
      country: '美国',
    );
    await store.write('latch.settings.v1', '{"showHostRegion":true}');
    await seedHost(knownFingerprint: 'SHA256:known');
    await pumpLatchApp(tester);
    await tester.pumpAndSettle();

    expect(find.text('东京生产'), findsOneWidget);
    expect(find.text('Ubuntu 24.04'), findsOneWidget);
    expect(find.text('🇺🇸'), findsOneWidget);
    expect(find.text('🇺🇸 美国'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('host-flag-h1')),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.dns_rounded), findsNothing);
    expect(find.text('指纹已固定'), findsNothing);
    expect(find.text('deploy@203.0.113.10:22'), findsNothing);
    final card = find.byKey(const ValueKey<String>('host-card-h1'));
    expect(
      find.descendant(of: card, matching: find.byType(BackdropFilter)),
      findsNothing,
    );
  });

  testWidgets('host card updates handshake latency and colors thresholds', (
    tester,
  ) async {
    await seedHost(knownFingerprint: 'SHA256:known');
    await pumpLatchApp(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('host-connect-h1')));
    await pumpUntilFound(tester, onlineStatus('h1'));
    await tester.pump(const Duration(milliseconds: 50));

    final latencyFinder = find.byKey(
      const ValueKey<String>('host-latency-h1'),
    );
    final colors = tester.element(latencyFinder).latchColors;
    final container = ProviderScope.containerOf(tester.element(latencyFinder));
    PillBadge pill() => tester.widget<PillBadge>(latencyFinder);
    Future<void> refreshLatency(int ms) async {
      gateway.handshakeLatencyValue = ms;
      await container
          .read(hostConnectionProvider.notifier)
          .refreshHandshakeLatency('h1');
      await tester.pump();
    }

    expect(find.text('42 ms'), findsOneWidget);
    expect(pill().color, colors.success);

    // P2-01: home page no longer polls static handshake latency every 2 seconds.
    gateway.handshakeLatencyValue = 3000;
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('42 ms'), findsOneWidget);

    await refreshLatency(3000);
    expect(find.text('3000 ms'), findsOneWidget);
    expect(pill().color, colors.textSecondary);

    await refreshLatency(6000);
    expect(find.text('6000 ms'), findsOneWidget);
    expect(pill().color, colors.warning);

    await refreshLatency(2000);
    expect(find.text('2000 ms'), findsOneWidget);
    expect(pill().color, colors.success);

    await refreshLatency(2500);
    expect(find.text('2500 ms'), findsOneWidget);
    expect(pill().color, colors.success);

    await refreshLatency(2501);
    expect(find.text('2501 ms'), findsOneWidget);
    expect(pill().color, colors.textSecondary);

    await refreshLatency(5000);
    expect(find.text('5000 ms'), findsOneWidget);
    expect(pill().color, colors.textSecondary);
  });

  testWidgets('host card health badge reflects cpu/memory/disk metrics', (
    tester,
  ) async {
    await seedHost(knownFingerprint: 'SHA256:known');
    await pumpLatchApp(tester);
    await tester.pumpAndSettle();
    expect(find.text('状态未知'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('host-connect-h1')));
    await pumpUntilFound(tester, onlineStatus('h1'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('检测中'), findsOneWidget);

    consoleGateway.emitMetrics(
      _healthMetrics(timestamp: DateTime.now()),
    );
    await tester.pump();
    final healthFinder = find.byKey(
      const ValueKey<String>('host-health-h1'),
    );
    expect(find.text('运行正常'), findsOneWidget);
    expect(
      tester.widget<PillBadge>(healthFinder).color,
      tester.element(healthFinder).latchColors.success,
    );

    consoleGateway.emitMetrics(
      _healthMetrics(timestamp: DateTime.now(), cpu: 96),
    );
    await tester.pump();
    expect(find.text('状态异常'), findsOneWidget);
    expect(find.text('运行正常'), findsNothing);
    expect(
      tester.widget<PillBadge>(healthFinder).color,
      tester.element(healthFinder).latchColors.danger,
    );
  });

  testWidgets('hosts can be reordered by long press drag list', (tester) async {
    const secondHost = HostProfile(
      id: 'h2',
      name: '欧洲节点',
      host: '203.0.113.20',
      port: 22,
      username: 'deploy',
      osTag: 'Debian 12',
    );
    await HostRepository(store).saveHosts(<HostProfile>[host, secondHost]);
    await pumpLatchApp(tester);
    await tester.pumpAndSettle();

    expect(find.byType(ReorderableListView), findsOneWidget);
    expect(find.byType(ReorderableDelayedDragStartListener), findsNWidgets(2));
    final list = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    expect(list.buildDefaultDragHandles, isFalse);
    expect(list.onReorderItem, isNotNull);
    list.onReorderItem!(0, 1);
    await tester.pumpAndSettle();
    expect(
      (await HostRepository(store).loadHosts())
          .map((item) => item.id)
          .toList(),
      <String>['h2', 'h1'],
    );
  });

  testWidgets(
    'connect all button connects every host with one biometric check',
    (tester) async {
      const secondHost = HostProfile(
        id: 'h2',
        name: '欧洲节点',
        host: '203.0.113.20',
        port: 22,
        username: 'deploy',
        osTag: 'Debian 12',
      );
      await HostRepository(store).saveHosts(<HostProfile>[
        host.copyWith(knownFingerprint: 'SHA256:known-1'),
        secondHost.copyWith(knownFingerprint: 'SHA256:known-2'),
      ]);
      final vault = CredentialVault(store, biometrics);
      await vault.saveCredential(host.id, credential);
      await vault.saveCredential(secondHost.id, credential);
      await pumpLatchApp(tester);
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('connect-all-hosts-button')),
      );
      await pumpUntilFound(tester, onlineStatus('h1'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(onlineStatus('h2'), findsOneWidget);
      expect(biometrics.authenticateCalls, 1);
      expect(gateway.connectCalls.toSet(), <String>{'h1', 'h2'});
      await pumpUntilFound(tester, find.text('已连接 2 台'));
    },
  );

  testWidgets('auto-connect setting connects hosts on app launch', (
    tester,
  ) async {
    await seedHost(knownFingerprint: 'SHA256:known');
    await store.write(
      'latch.settings.v1',
      jsonEncode(<String, Object>{'autoConnect': true}),
    );
    await pumpLatchApp(tester);
    await pumpUntilFound(tester, onlineStatus('h1'));
    await tester.pump(const Duration(milliseconds: 50));

    expect(gateway.connectCalls, ['h1']);
    expect(biometrics.authenticateCalls, 1);
    await pumpUntilFound(tester, find.text('已连接 1 台'));
  });

  testWidgets(
    'rejecting TOFU terminates without auth and does not persist fingerprint',
    (tester) async {
      await seedHost();
      gateway.fingerprintValue = 'SHA256:untrusted';
      await pumpLatchApp(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('host-connect-h1')));
      await pumpUntilFound(tester, find.text('首次连接信任确认'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(gateway.connectCalls, isEmpty);
      expect(biometrics.authenticateCalls, 0);

      await tester.tap(
        find.byKey(const ValueKey<String>('tofu-reject-button')),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();

      expect(gateway.probeCalls.map((entry) => entry.hostId), contains('h1'));
      expect(gateway.connectCalls, isEmpty);
      expect(biometrics.authenticateCalls, 0);
      final hosts = await HostRepository(store).loadHosts();
      expect(hosts.single.knownFingerprint, isNull);
      expect(find.text('指纹已固定'), findsNothing);
    },
  );

  testWidgets(
    'connect all gates untrusted host behind TOFU before authentication',
    (tester) async {
      await seedHost();
      await pumpLatchApp(tester);
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('connect-all-hosts-button')),
      );
      await pumpUntilFound(tester, find.text('首次连接信任确认'));
      await tester.pump(const Duration(milliseconds: 400));

      expect(gateway.connectCalls, isEmpty);
      expect(biometrics.authenticateCalls, 0);
      expect(find.text('SHA256:test-fingerprint'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('tofu-trust-button')));
      await pumpUntilFound(tester, onlineStatus('h1'));
      await pumpUntilFound(tester, find.text('已连接 1 台'));

      expect(gateway.probeCalls.map((entry) => entry.hostId), ['h1']);
      expect(gateway.connectCalls, ['h1']);
      expect(biometrics.authenticateCalls, 1);
      final hosts = await HostRepository(store).loadHosts();
      expect(hosts.single.knownFingerprint, 'SHA256:test-fingerprint');
    },
  );

  testWidgets(
    'resume lifecycle probes active hosts and shows non-blocking banner',
    (tester) async {
      await seedHost(knownFingerprint: 'SHA256:known');
      await pumpLatchApp(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('host-connect-h1')));
      await pumpUntilFound(tester, onlineStatus('h1'));
      expect(find.text('在线'), findsOneWidget);

      gateway.reconnectCompleter = Completer<HostConnectionStatus>();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(gateway.reconnectCalls, ['h1']);
      expect(find.text('在线'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('reconnect-banner')),
        findsNothing,
      );

      gateway.emit('h1', const HostConnectionStatus.reconnecting(attempt: 1));
      await tester.pump();
      await pumpUntilFound(
        tester,
        find.byKey(const ValueKey<String>('reconnect-banner')),
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('reconnect-banner')),
          matching: find.textContaining('正在恢复连接'),
        ),
        findsOneWidget,
      );
      final bannerRect = tester.getRect(
        find.byKey(const ValueKey<String>('reconnect-banner')),
      );
      final firstCardRect = tester.getRect(
        find.byKey(const ValueKey<String>('host-card-h1')),
      );
      expect(bannerRect.bottom, lessThanOrEqualTo(firstCardRect.top));

      gateway.reconnectCompleter!.complete(
        const HostConnectionStatus.connected(),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.byKey(const ValueKey<String>('reconnect-banner')),
        findsNothing,
      );
      expect(find.text('在线'), findsOneWidget);
    },
  );

  testWidgets('deleting a host removes saved data and native session', (
    tester,
  ) async {
    await seedHost(knownFingerprint: 'SHA256:known');
    await pumpLatchApp(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('host-menu-h1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除主机'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('confirm-delete-host')));
    await tester.pumpAndSettle();

    expect(gateway.removedHosts, ['h1']);
    expect(find.text('东京生产'), findsNothing);
    expect(await HostRepository(store).loadHosts(), isEmpty);
    expect(
      await CredentialVault(store, biometrics).readCredential(host.id),
      isNull,
    );
  });

  testWidgets('theme follows dark system brightness by default', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await pumpLatchApp(tester);
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(Scaffold))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('theme defaults to system brightness and toggles in settings', (
    tester,
  ) async {
    await pumpLatchApp(tester);
    await tester.pumpAndSettle();

    expect(
      Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
      Brightness.light,
    );
    await tester.tap(find.byKey(const ValueKey<String>('settings-button')));
    await tester.pumpAndSettle();
    final appearanceTile = find.byKey(
      const ValueKey<String>('settings-appearance-tile'),
    );
    await tester.scrollUntilVisible(
      appearanceTile,
      120,
      scrollable: find
          .descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(appearanceTile);
    await tester.pumpAndSettle();
    await tester.tap(appearanceTile);
    await tester.pumpAndSettle();
    final settingsFinder = find.byType(AppearancePage);
    expect(
      Theme.of(tester.element(settingsFinder)).brightness,
      Brightness.light,
    );
    await tester.tap(find.byKey(const ValueKey<String>('theme-toggle-button')));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(settingsFinder)).brightness,
      Brightness.dark,
    );
    await tester.tap(find.byKey(const ValueKey<String>('theme-toggle-button')));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(settingsFinder)).brightness,
      Brightness.light,
    );
  });
}
