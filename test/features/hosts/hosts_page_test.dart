import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/app.dart';
import 'package:latch/core/app_info.dart';
import 'package:latch/core/security/credential_vault.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/features/hosts/data/host_repository.dart';
import 'package:latch/features/hosts/models/host_connection.dart';
import 'package:latch/features/hosts/models/host_profile.dart';
import 'package:latch/features/hosts/state/host_controllers.dart';
import 'package:latch/features/settings/presentation/appearance_page.dart';
import 'package:latch/features/settings/presentation/settings_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fakes.dart';

void main() {
  late InMemorySecureKeyValueStore store;
  late FakeBiometricAuthenticator biometrics;
  late FakeHostSessionGateway gateway;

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
  });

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
      const Size(34, 34),
    );
    expect(find.text('Latch'), findsNothing);
    expect(find.text('主机 · VPS 运维与 CLI Agent 控制台'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('connect-all-hosts-button')),
      findsOneWidget,
    );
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

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('settings-appearance-tile')),
      120,
      scrollable: find
          .descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('settings-appearance-tile')),
    );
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
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('about-github-url')))
          .data,
      'https://github.com/lincux0/latch',
    );
  });

  testWidgets('connected host card uses symmetric horizontal margins', (
    tester,
  ) async {
    await seedHost(knownFingerprint: 'SHA256:known');
    await pumpLatchApp(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('host-connect-h1')));
    await pumpUntilFound(
      tester,
      find.byKey(const ValueKey<String>('host-disconnect-h1')),
    );
    await tester.pump(const Duration(milliseconds: 50));

    final card = tester.getRect(
      find.byKey(const ValueKey<String>('host-card-h1')),
    );
    final open = tester.getRect(
      find.byKey(const ValueKey<String>('host-open-h1')),
    );
    final disconnect = tester.getRect(
      find.byKey(const ValueKey<String>('host-disconnect-h1')),
    );
    final menu = tester.getRect(
      find.byKey(const ValueKey<String>('host-menu-h1')),
    );
    final leftGap = open.left - card.left;
    final rightGap = card.right - disconnect.right;
    expect(leftGap, closeTo(rightGap, 0.5));
    expect(card.right - menu.right, closeTo(rightGap, 0.5));
    expect(find.text('42 ms'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('add-host-button')), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);

    final menuButton = tester.widget<PopupMenuButton<String>>(
      find.byKey(const ValueKey<String>('host-menu-h1')),
    );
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
  });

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
      await pumpUntilFound(
        tester,
        find.byKey(const ValueKey<String>('host-disconnect-h1')),
      );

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
      expect(
        find.byKey(const ValueKey<String>('host-disconnect-h1')),
        findsOneWidget,
      );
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
    await seedHost(knownFingerprint: 'SHA256:known');
    await pumpLatchApp(tester);
    await tester.pumpAndSettle();

    expect(find.text('东京生产'), findsOneWidget);
    expect(find.text('Ubuntu 24.04'), findsOneWidget);
    expect(find.text('指纹已固定'), findsNothing);
    expect(find.text('deploy@203.0.113.10:22'), findsNothing);
    final card = find.byKey(const ValueKey<String>('host-card-h1'));
    expect(
      find.descendant(of: card, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );
  });

  testWidgets('liquid glass setting disables host card blur', (tester) async {
    await store.write(
      'latch.settings.v1',
      jsonEncode(<String, Object>{'liquidGlass': false}),
    );
    await seedHost(knownFingerprint: 'SHA256:known');
    await pumpLatchApp(tester);
    await tester.pumpAndSettle();

    final card = find.byKey(const ValueKey<String>('host-card-h1'));
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.byType(BackdropFilter)),
      findsNothing,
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
      await pumpUntilFound(
        tester,
        find.byKey(const ValueKey<String>('host-disconnect-h1')),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.byKey(const ValueKey<String>('host-disconnect-h2')),
        findsOneWidget,
      );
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
    await pumpUntilFound(
      tester,
      find.byKey(const ValueKey<String>('host-disconnect-h1')),
    );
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
      await pumpUntilFound(
        tester,
        find.byKey(const ValueKey<String>('host-disconnect-h1')),
      );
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
      await pumpUntilFound(
        tester,
        find.byKey(const ValueKey<String>('host-disconnect-h1')),
      );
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
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('settings-appearance-tile')),
      120,
      scrollable: find
          .descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('settings-appearance-tile')),
    );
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
