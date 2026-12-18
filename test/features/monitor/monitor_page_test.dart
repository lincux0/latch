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
import 'package:latch/features/workspace/presentation/host_workspace_page.dart';
import 'package:latch/widgets/surface_card.dart';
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

class _ClosableMetricsGateway extends FakeHostConsoleGateway {
  int watchCalls = 0;
  bool failNextWatch = false;

  @override
  Stream<SystemMetricsView> watchMetrics(
    String hostId, {
    int intervalMs = 3000,
  }) {
    watchCalls++;
    lastMetricsIntervalMs = intervalMs;
    if (failNextWatch) {
      failNextWatch = false;
      return Stream<SystemMetricsView>.error(
        StateError('host is not connected'),
      );
    }
    return super.watchMetrics(hostId, intervalMs: intervalMs);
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

  Future<void> pumpMonitor(
    WidgetTester tester, {
    bool isActive = true,
    Size size = const Size(430, 932),
    double scale = 1,
    bool light = false,
  }) async {
    tester.view.physicalSize = size;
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
          theme: light ? LatchTheme.light() : LatchTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: isActive
              ? const HostWorkspacePage(host: host)
              : const Scaffold(body: MonitorPage(host: host, isActive: false)),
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

    expect(find.byTooltip('已连接'), findsOneWidget);
    expect(find.text('已连接'), findsNothing);
    expect(find.text('最后采样 12:34:56'), findsOneWidget);
    expect(find.text('东京生产'), findsOneWidget);
    expect(find.text('deploy@203.0.113.10'), findsOneWidget);
    final nameRect = tester.getRect(find.text('东京生产'));
    final uptimeFinder = find.text('运行 1天 1小时');
    final lastSampleFinder = find.text('最后采样 12:34:56');
    final uptimeRect = tester.getRect(uptimeFinder);
    final lastSampleRect = tester.getRect(lastSampleFinder);
    expect(uptimeRect.top, greaterThan(nameRect.bottom));
    expect((lastSampleRect.top - uptimeRect.top).abs(), lessThan(1));
    expect(uptimeRect.right, lessThan(lastSampleRect.left));
    expect(lastSampleRect.right, closeTo(414, 1));
    expect(gateway.lastMetricsIntervalMs, 3000);
    expect(find.text('25.0%'), findsOneWidget);
    expect(find.text('50.0%'), findsOneWidget);
    expect(find.text('32.0%'), findsOneWidget);
    expect(find.text('3.1 KB/s'), findsOneWidget);
    expect(find.byTooltip('systemd · running'), findsOneWidget);
    expect(find.text('xray'), findsOneWidget);
    expect(find.text('docker · absent'), findsNothing);
    expect(find.textContaining('Swap 256 MB'), findsNothing);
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
      closeTo(193.5, .1),
    );
    final networkBottom = tester
        .getRect(find.byKey(const ValueKey<String>('metric-card-network')))
        .bottom;
    final servicesTop = tester.getRect(find.text('关键服务')).top;
    expect(servicesTop - networkBottom, lessThan(36));
  });

  testWidgets('service pills wrap and keep every service accessible', (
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
    expect(height, greaterThan(80));
    expect(find.byTooltip('service-0 · active'), findsOneWidget);
    expect(find.text('service-9'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow header keeps host and uptime aligned without overflow', (
    tester,
  ) async {
    await pumpMonitor(tester, size: const Size(320, 640));
    gateway.emitMetrics(metrics);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.text('东京生产'), findsOneWidget);
    expect(find.text('deploy@203.0.113.10'), findsOneWidget);
    expect(find.text('运行 1天 1小时'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('metric-card-memory')));
    await tester.pumpAndSettle();
    expect(find.text('1024 / 2048 MB · Swap 256 MB'), findsOneWidget);
    expect(tester.takeException(), isNull);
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

    expect(find.text('CPU 使用率'), findsOneWidget);
    expect(find.text('1 分钟平均负载  0.42'), findsOneWidget);
    expect(find.text('12:34:56'), findsOneWidget);
    expect(find.text('3.2%'), findsOneWidget);
    expect(find.byTooltip('nginx · PID 123'), findsOneWidget);
    expect(find.text('12.5%'), findsOneWidget);
    expect(find.text('Top 进程'), findsOneWidget);
    expect(find.text('nginx'), findsOneWidget);
    expect(find.textContaining('0.0.0.0:22'), findsOneWidget);
    expect(find.text('监听端口'), findsOneWidget);
  });

  testWidgets(
    'network detail shares live history and converts kbit/s to bytes',
    (tester) async {
      await pumpMonitor(tester);
      gateway.emitMetrics(metrics);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('metric-card-network')));
      await tester.pumpAndSettle();
      expect(find.text('↓ 1.0 KB/s    ↑ 2.0 KB/s'), findsOneWidget);
      gateway.emitMetrics(
        SystemMetricsView(
          timestamp: _fixedTime.add(const Duration(seconds: 3)),
          cpuUsagePercent: 15,
          loadAvg1m: 0.6,
          memUsedMb: 2048,
          memTotalMb: 4096,
          swapUsedMb: 0,
          diskRootPercent: 31,
          netRxKbps: 38400,
          netTxKbps: 800,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('4.90 MB/s'), findsNWidgets(2));
      expect(find.text('↓ 4.80 MB/s    ↑ 100.0 KB/s'), findsOneWidget);
      expect(find.text('12:34:59'), findsOneWidget);
      expect(find.text('12:34:56'), findsOneWidget);
      final chart = tester.widgetList<LineChart>(find.byType(LineChart)).last;
      expect(chart.data.gridData.show, isTrue);
      expect(chart.data.maxX, 3);
    },
  );

  testWidgets('light mode and large type keep disk details usable at 320dp', (
    tester,
  ) async {
    await pumpMonitor(
      tester,
      size: const Size(320, 640),
      scale: 1.6,
      light: true,
    );
    gateway.emitMetrics(metrics);
    await tester.pump();
    final disk = find.byKey(const ValueKey('metric-card-disk'));
    await tester.ensureVisible(disk);
    await tester.pumpAndSettle();
    await tester.tap(disk);
    await tester.pumpAndSettle();
    expect(find.text('根分区使用率'), findsOneWidget);
    expect(find.text('挂载点  /'), findsOneWidget);
    expect(tester.takeException(), isNull);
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
      expect(find.byTooltip('未连接'), findsOneWidget);
      expect(find.text('未连接'), findsNothing);
      expect(find.text('25.0%'), findsOneWidget);
      expect(find.text('最后采样 12:34:56'), findsOneWidget);

      connectionOf(tester).setPhase(host.id, HostConnectionPhase.connected);
      await tester.pump();
      expect(find.byTooltip('已连接'), findsOneWidget);
      expect(find.text('已连接'), findsNothing);

      connectionOf(tester).setPhase(host.id, HostConnectionPhase.reconnecting);
      await tester.pump();
      expect(find.byTooltip('恢复中'), findsOneWidget);
      expect(find.text('恢复中'), findsNothing);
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

  testWidgets(
    'monitor resubscribes automatically on reconnect and supports manual retry',
    (tester) async {
      final closableGateway = _ClosableMetricsGateway()..failNextWatch = true;
      gateway.dispose();
      gateway = closableGateway;

      await pumpMonitor(tester);
      expect(closableGateway.watchCalls, 1);
      expect(find.textContaining('host is not connected'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('monitor-retry-stream')),
        findsOneWidget,
      );

      connectionOf(tester).setPhase(host.id, HostConnectionPhase.reconnecting);
      await tester.pump();
      expect(closableGateway.watchCalls, 1);

      connectionOf(tester).setPhase(host.id, HostConnectionPhase.connected);
      await tester.pump();
      expect(closableGateway.watchCalls, 2);

      closableGateway.emitMetrics(metrics);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('监控流中断'), findsNothing);
      expect(find.text('25.0%'), findsOneWidget);

      closableGateway.emitMetricsError(StateError('temporary glitch'));
      await tester.pump();
      expect(find.textContaining('temporary glitch'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('monitor-retry-stream')),
      );
      await tester.pump();
      expect(closableGateway.watchCalls, 3);
      expect(find.textContaining('监控流中断'), findsNothing);
    },
  );

  testWidgets(
    'monitor resubscribes on foreground resume when the stream is stale',
    (tester) async {
      final closableGateway = _ClosableMetricsGateway();
      gateway.dispose();
      gateway = closableGateway;
      await pumpMonitor(tester);
      connectionOf(tester).setPhase(host.id, HostConnectionPhase.connected);
      await tester.pump();
      expect(closableGateway.watchCalls, 1);

      closableGateway.emitMetrics(
        metricsAt(DateTime.now().subtract(const Duration(minutes: 1))),
      );
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(closableGateway.watchCalls, 2);
    },
  );
  testWidgets('monitor metric cards tint light red for abnormal metrics', (
    tester,
  ) async {
    await pumpMonitor(tester);
    connectionOf(tester).setPhase(host.id, HostConnectionPhase.connected);
    final now = DateTime.now();
    SystemMetricsView sample({
      required double cpu,
      required double memoryPercent,
      required double disk,
    }) => SystemMetricsView(
      timestamp: now,
      cpuUsagePercent: cpu,
      loadAvg1m: 0.4,
      memUsedMb: (2048 * memoryPercent / 100).round(),
      memTotalMb: 2048,
      swapUsedMb: 0,
      diskRootPercent: disk,
      netRxKbps: 1,
      netTxKbps: 1,
    );
    SurfaceCard card(String metric) => tester.widget<SurfaceCard>(
      find.descendant(
        of: find.byKey(ValueKey<String>('metric-card-$metric')),
        matching: find.byType(SurfaceCard),
      ),
    );

    gateway.emitMetrics(sample(cpu: 20, memoryPercent: 50, disk: 40));
    await tester.pump();
    expect(card('cpu').backgroundColor, isNull);
    expect(card('memory').backgroundColor, isNull);
    expect(card('disk').backgroundColor, isNull);

    gateway.emitMetrics(sample(cpu: 96, memoryPercent: 96, disk: 91));
    await tester.pump();
    expect(card('cpu').backgroundColor, isNotNull);
    expect(card('memory').backgroundColor, isNotNull);
    expect(card('disk').backgroundColor, isNotNull);
    expect(card('network').backgroundColor, isNull);
  });

}
