import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/gateway/gateway_providers.dart';
import 'package:latch/core/gateway/host_console_gateway.dart';
import 'package:latch/core/security/key_value_store.dart';
import 'package:latch/core/security/security_providers.dart';
import 'package:latch/core/settings/app_settings.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/features/hosts/models/host_connection.dart';
import 'package:latch/features/hosts/models/host_profile.dart';
import 'package:latch/features/hosts/state/host_controllers.dart';
import 'package:latch/features/monitor/presentation/monitor_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/console_fakes.dart';

final DateTime _fixedTime = DateTime(2026, 1, 1, 12, 34, 56);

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
  late FakeHostConsoleGateway gateway;

  const host = HostProfile(
    id: 'h1',
    name: '东京生产',
    host: '203.0.113.10',
    port: 22,
    username: 'deploy',
    osTag: 'Ubuntu 24.04',
  );

  SystemMetricsView metricsAt(DateTime time) => SystemMetricsView(
    timestamp: time,
    cpuUsagePercent: 25,
    loadAvg1m: 0.42,
    memUsedMb: 1024,
    memTotalMb: 2048,
    swapUsedMb: 256,
    diskRootPercent: 32,
    netRxKbps: 8.2,
    netTxKbps: 16.4,
  );

  final metrics = metricsAt(_fixedTime);

  setUp(() {
    gateway = FakeHostConsoleGateway();
  });

  tearDown(() {
    gateway.dispose();
  });

  Future<void> pumpMonitor(WidgetTester tester, {bool isActive = true}) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostConsoleGatewayProvider.overrideWithValue(gateway),
          hostConnectionProvider.overrideWith(
            _TestHostConnectionController.new,
          ),
          secureKeyValueStoreProvider.overrideWithValue(
            InMemorySecureKeyValueStore(),
          ),
        ],
        child: MaterialApp(
          theme: LatchTheme.dark(),
          home: Scaffold(
            body: MonitorPage(host: host, isActive: isActive),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  _TestHostConnectionController connectionOf(WidgetTester tester) {
    return ProviderScope.containerOf(tester.element(find.byType(MonitorPage)))
            .read(hostConnectionProvider.notifier)
        as _TestHostConnectionController;
  }

  testWidgets('renders bento metrics, uptime and service pills', (
    tester,
  ) async {
    await pumpMonitor(tester);
    connectionOf(tester).setPhase(host.id, HostConnectionPhase.connected);
    await tester.pump();
    gateway.emitMetrics(metrics);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('在线'), findsOneWidget);
    expect(find.text('最后采样 12:34:56'), findsOneWidget);
    expect(find.text('东京生产'), findsOneWidget);
    expect(find.text('deploy@203.0.113.10:22'), findsNothing);
    final nameRect = tester.getRect(find.text('东京生产'));
    final uptimeFinder = find.text('运行 1天 1小时');
    final lastSampleFinder = find.text('最后采样 12:34:56');
    final uptimeRect = tester.getRect(uptimeFinder);
    final lastSampleRect = tester.getRect(lastSampleFinder);
    expect(uptimeRect.top - nameRect.bottom, lessThan(10));
    expect((lastSampleRect.top - uptimeRect.top).abs(), lessThan(1));
    expect(uptimeRect.width, lessThan(lastSampleRect.width));
    expect(lastSampleRect.left - uptimeRect.right, lessThan(20));
    expect(find.text('运行 1天 1小时'), findsOneWidget);
    final uptimeText = tester.widget<Text>(uptimeFinder);
    final lastSampleText = tester.widget<Text>(lastSampleFinder);
    expect(uptimeText.maxLines, 1);
    expect(lastSampleText.maxLines, 1);
    expect(uptimeText.style?.fontFamily, lastSampleText.style?.fontFamily);
    expect(uptimeText.style?.fontSize, lastSampleText.style?.fontSize);
    expect(gateway.lastMetricsIntervalMs, 3000);
    expect(find.text('25.0%'), findsOneWidget);
    expect(find.text('50.0%'), findsOneWidget);
    expect(find.text('32.0%'), findsOneWidget);
    expect(find.text('8.2 KB/s'), findsOneWidget);
    expect(find.text('systemd · running'), findsOneWidget);
    expect(find.text('xray · active'), findsOneWidget);
    expect(find.text('docker · absent'), findsNothing);
    expect(find.text('1024 / 2048 MB\nSwap 256 MB'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('1024 / 2048 MB\nSwap 256 MB')).maxLines,
      2,
    );
    expect(
      find.byKey(const ValueKey<String>('metric-card-cpu')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('metric-card-memory')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('metric-card-disk')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('metric-card-network')),
      findsOneWidget,
    );
    expect(
      tester
          .getSize(find.byKey(const ValueKey<String>('metric-card-cpu')))
          .height,
      144,
    );
    final networkBottom = tester
        .getRect(find.byKey(const ValueKey<String>('metric-card-network')))
        .bottom;
    final servicesTop = tester.getRect(find.text('关键服务')).top;
    expect(servicesTop - networkBottom, lessThan(24));
  });

  testWidgets('service pills wrap up to two rows and hide overflow', (
    tester,
  ) async {
    gateway.services = List<ServiceStatusView>.generate(
      10,
      (index) => ServiceStatusView(
        name: 'service-$index',
        health: ServiceHealth.healthy,
        detail: 'active',
      ),
    );
    await pumpMonitor(tester);
    await tester.pump(const Duration(milliseconds: 50));

    final wrap = find.byKey(const ValueKey<String>('service-pills-wrap'));
    expect(wrap, findsOneWidget);
    final height = tester.getSize(wrap).height;
    expect(height, greaterThan(35));
    expect(height, lessThan(80));
    expect(find.text('service-0 · active'), findsOneWidget);
    expect(find.text('service-9 · active'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow header keeps host and uptime aligned without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    await pumpMonitor(tester);
    gateway.emitMetrics(metrics);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.text('东京生产'), findsOneWidget);
    expect(find.text('deploy@203.0.113.10:22'), findsNothing);
    expect(find.text('运行 1天 1小时'), findsOneWidget);
    expect(find.text('1024 / 2048 MB\nSwap 256 MB'), findsOneWidget);
  });

  testWidgets('monitor resubscribes when sample interval setting changes', (
    tester,
  ) async {
    await pumpMonitor(tester);
    await tester.pump(const Duration(milliseconds: 50));
    expect(gateway.lastMetricsIntervalMs, 3000);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MonitorPage)),
    );
    await container.read(appSettingsProvider.notifier).setSampleIntervalMs(500);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(gateway.lastMetricsIntervalMs, 500);
    expect(gateway.metricsHasListener, isTrue);
  });

  testWidgets('tapping a metric card opens process and port details drawer', (
    tester,
  ) async {
    await pumpMonitor(tester);
    gateway.emitMetrics(metrics);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey<String>('metric-card-cpu')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('监控详情'), findsOneWidget);
    expect(find.text('Top 进程'), findsOneWidget);
    expect(find.text('nginx'), findsOneWidget);
    expect(find.textContaining('0.0.0.0:22'), findsOneWidget);
    expect(find.text('监听端口'), findsOneWidget);
  });

  testWidgets('disposing monitor page cancels metrics subscription', (
    tester,
  ) async {
    await pumpMonitor(tester);
    expect(gateway.metricsHasListener, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(gateway.metricsHasListener, isFalse);
  });

  testWidgets('inactive monitor page does not subscribe', (tester) async {
    await pumpMonitor(tester, isActive: false);
    expect(gateway.metricsHasListener, isFalse);
  });

  testWidgets(
    'old samples stay visible but offline when controller is not connected',
    (tester) async {
      await pumpMonitor(tester);
      gateway.emitMetrics(metrics);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('离线'), findsOneWidget);
      expect(find.text('25.0%'), findsOneWidget);
      expect(find.text('最后采样 12:34:56'), findsOneWidget);

      connectionOf(tester).setPhase(host.id, HostConnectionPhase.connected);
      await tester.pump();
      expect(find.text('在线'), findsOneWidget);

      connectionOf(tester).setPhase(host.id, HostConnectionPhase.reconnecting);
      await tester.pump();
      expect(find.text('离线'), findsOneWidget);
      expect(find.text('25.0%'), findsOneWidget);
      expect(find.text('最后采样 12:34:56'), findsOneWidget);

      gateway.emitMetricsError(StateError('monitor probe failed'));
      await tester.pump();
      expect(find.textContaining('监控流中断'), findsOneWidget);
      expect(find.text('最后采样 12:34:56'), findsOneWidget);
    },
  );

  testWidgets('sparkline uses metric timestamps but hides x-axis labels', (
    tester,
  ) async {
    await pumpMonitor(tester);
    gateway.emitMetrics(metricsAt(DateTime(2026, 1, 1, 12, 0, 0)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    var chart = tester.widgetList<LineChart>(find.byType(LineChart)).first;
    expect(chart.data.maxX, 1);
    expect(chart.data.titlesData.bottomTitles.sideTitles.showTitles, isFalse);

    gateway.emitMetrics(metricsAt(DateTime(2026, 1, 1, 12, 0, 0, 500)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    chart = tester.widgetList<LineChart>(find.byType(LineChart)).first;
    expect(chart.data.maxX, closeTo(0.5, 0.001));
    expect(chart.data.titlesData.show, isFalse);
    expect(chart.data.titlesData.bottomTitles.sideTitles.showTitles, isFalse);
    expect(find.text('-0.5s'), findsNothing);
    expect(find.text('0s'), findsNothing);
  });
}
