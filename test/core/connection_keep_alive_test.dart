import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/lifecycle/connection_keep_alive_scope.dart';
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
        ],
        child: const MaterialApp(
          home: ConnectionKeepAliveScope(child: SizedBox.shrink()),
        ),
      ),
    );
    await tester.pump();
    expect(calls, isEmpty);

    final controller = ProviderScope.containerOf(
      tester.element(find.byType(ConnectionKeepAliveScope)),
    ).read(hostConnectionProvider.notifier) as _TestHostConnectionController;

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

    controller.setPhase('h1', HostConnectionPhase.disconnected);
    await tester.pump();
    await tester.pump();
    expect(calls, hasLength(2));
    expect(calls.last.method, 'setActive');
    expect(calls.last.arguments, isFalse);
  });

  test('Android manifest registers the connection keep-alive service', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(manifest, contains('FOREGROUND_SERVICE'));
    expect(manifest, contains('FOREGROUND_SERVICE_DATA_SYNC'));
    expect(manifest, contains('WAKE_LOCK'));
    expect(manifest, contains('ConnectionKeepAliveService'));
    expect(manifest, contains('foregroundServiceType="dataSync"'));
    expect(
      File(
        'android/app/src/main/kotlin/com/latch/latch/ConnectionKeepAliveService.kt',
      ).readAsStringSync(),
      contains('startForeground'),
    );
    expect(
      File('android/app/src/main/kotlin/com/latch/latch/MainActivity.kt')
          .readAsStringSync(),
      contains('com.latch.latch/keep_alive'),
    );
  });
}
