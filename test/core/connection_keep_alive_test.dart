import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/lifecycle/connection_keep_alive_scope.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/core/settings/app_settings.dart';
import 'package:latch/features/hosts/models/host_connection.dart';
import 'package:latch/features/hosts/state/host_controllers.dart';
import 'package:material_ui/material_ui.dart';

class _TestHostConnectionController extends HostConnectionController {
  void setPhase(String hostId, HostConnectionPhase phase) {
    final status = switch (phase) {
      HostConnectionPhase.disconnected =>
        const HostConnectionStatus.disconnected(),
      HostConnectionPhase.connecting => const HostConnectionStatus.connecting(),
      HostConnectionPhase.connected => const HostConnectionStatus.connected(),
      HostConnectionPhase.reconnecting =>
        const HostConnectionStatus.reconnecting(),
      HostConnectionPhase.failed => const HostConnectionStatus.failed(
        reason: 'failed',
      ),
    };
    state = <String, HostRuntime>{
      ...state,
      hostId: HostRuntime(status: status),
    };
  }
}

void main() {
  testWidgets('keeps Android foreground service synced with active hosts', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(ConnectionKeepAliveScope.channel, (
      call,
    ) async {
      calls.add(call);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        ConnectionKeepAliveScope.channel,
        null,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostConnectionProvider.overrideWith(
            _TestHostConnectionController.new,
          ),
          secureKeyValueStoreProvider.overrideWithValue(
            InMemorySecureKeyValueStore(),
          ),
        ],
        child: const MaterialApp(
          home: ConnectionKeepAliveScope(
            child: Scaffold(body: SizedBox.shrink()),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(calls, isEmpty);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ConnectionKeepAliveScope)),
    );
    final controller = container.read(
      hostConnectionProvider.notifier,
    ) as _TestHostConnectionController;

    controller.setPhase('h1', HostConnectionPhase.connecting);
    await tester.pump();
    await tester.pump();
    expect(calls, hasLength(1));
    expect(calls.single.method, 'setActive');
    expect(calls.single.arguments, isTrue);

    controller.setPhase('h1', HostConnectionPhase.connected);
    await tester.pump();
    await tester.pump();
    expect(calls, hasLength(1));

    controller.setPhase('h1', HostConnectionPhase.reconnecting);
    await tester.pump();
    await tester.pump();
    expect(calls, hasLength(1));

    await container
        .read(appSettingsProvider.notifier)
        .setBackgroundKeepAlive(false);
    await tester.pump();
    await tester.pump();
    expect(calls, hasLength(2));
    expect(calls.last.method, 'setActive');
    expect(calls.last.arguments, isFalse);

    await container
        .read(appSettingsProvider.notifier)
        .setBackgroundKeepAlive(true);
    await tester.pump();
    await tester.pump();
    expect(calls, hasLength(3));
    expect(calls.last.method, 'setActive');
    expect(calls.last.arguments, isTrue);

    controller.setPhase('h1', HostConnectionPhase.disconnected);
    await tester.pump();
    await tester.pump();
    expect(calls, hasLength(4));
    expect(calls.last.method, 'setActive');
    expect(calls.last.arguments, isFalse);
  });

  testWidgets('foreground resume reports timeout and restarts keep-alive', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    var timedOut = false;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(ConnectionKeepAliveScope.channel, (
      call,
    ) async {
      calls.add(call);
      if (call.method == 'getStatus') {
        return <String, Object>{'running': false, 'timedOut': timedOut};
      }
      if (call.method == 'clearTimeout') {
        timedOut = false;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        ConnectionKeepAliveScope.channel,
        null,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostConnectionProvider.overrideWith(
            _TestHostConnectionController.new,
          ),
          secureKeyValueStoreProvider.overrideWithValue(
            InMemorySecureKeyValueStore(),
          ),
        ],
        child: const MaterialApp(
          home: ConnectionKeepAliveScope(
            child: Scaffold(body: SizedBox.shrink()),
          ),
        ),
      ),
    );
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ConnectionKeepAliveScope)),
    );
    final controller = container.read(
      hostConnectionProvider.notifier,
    ) as _TestHostConnectionController;
    controller.setPhase('h1', HostConnectionPhase.connected);
    await tester.pump();
    await tester.pump();
    calls.clear();

    timedOut = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(calls.map((call) => call.method), contains('getStatus'));
    expect(calls.map((call) => call.method), contains('clearTimeout'));
    expect(
      calls.where(
        (call) => call.method == 'setActive' && call.arguments == true,
      ),
      hasLength(1),
    );
    expect(find.textContaining('后台保活已达到系统时限'), findsOneWidget);
  });

  testWidgets('failed native sync retries on next state change', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    var failStart = true;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(ConnectionKeepAliveScope.channel, (
      call,
    ) async {
      calls.add(call);
      if (call.method == 'setActive' && failStart) {
        throw PlatformException(code: 'keep_alive_failed', message: 'busy');
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        ConnectionKeepAliveScope.channel,
        null,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostConnectionProvider.overrideWith(
            _TestHostConnectionController.new,
          ),
          secureKeyValueStoreProvider.overrideWithValue(
            InMemorySecureKeyValueStore(),
          ),
        ],
        child: const MaterialApp(
          home: ConnectionKeepAliveScope(
            child: Scaffold(body: SizedBox.shrink()),
          ),
        ),
      ),
    );
    await tester.pump();
    final controller = ProviderScope.containerOf(
      tester.element(find.byType(ConnectionKeepAliveScope)),
    ).read(hostConnectionProvider.notifier) as _TestHostConnectionController;
    controller.setPhase('h1', HostConnectionPhase.connecting);
    await tester.pump();
    await tester.pump();
    expect(calls, hasLength(1));
    expect(find.textContaining('后台保活服务同步失败'), findsOneWidget);

    failStart = false;
    controller.setPhase('h1', HostConnectionPhase.disconnected);
    await tester.pump();
    await tester.pump();
    expect(calls, hasLength(1));
    controller.setPhase('h1', HostConnectionPhase.connecting);
    await tester.pump();
    await tester.pump();
    expect(calls, hasLength(2));
    expect(calls.last.method, 'setActive');
    expect(calls.last.arguments, isTrue);
  });

  test('Android manifest and service implement timeout and status sync', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(manifest, contains('FOREGROUND_SERVICE'));
    expect(manifest, contains('FOREGROUND_SERVICE_DATA_SYNC'));
    expect(manifest, contains('WAKE_LOCK'));
    expect(manifest, contains('ConnectionKeepAliveService'));
    expect(manifest, contains('foregroundServiceType="dataSync"'));
    final service = File(
      'android/app/src/main/kotlin/com/latch/latch/ConnectionKeepAliveService.kt',
    ).readAsStringSync();
    expect(service, contains('startForeground'));
    expect(
      service,
      contains('override fun onTimeout(startId: Int, fgsType: Int)'),
    );
    expect(service, contains('KEY_TIMED_OUT'));
    final activity = File(
      'android/app/src/main/kotlin/com/latch/latch/MainActivity.kt',
    ).readAsStringSync();
    expect(activity, contains('com.latch.latch/keep_alive'));
    expect(activity, contains('getStatus'));
    expect(activity, contains('clearTimeout'));
    expect(activity, contains('POST_NOTIFICATIONS'));
  });
}
