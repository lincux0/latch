import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latch/core/theme/app_theme.dart';
import 'package:latch/widgets/metric_sparkline.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pumpSparkline(
    WidgetTester tester, {
    required List<double> values,
    required List<DateTime> timestamps,
    double width = 180,
    double sampleIntervalSeconds = 1,
  }) async {
    tester.view.physicalSize = Size(width, 140);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: LatchTheme.dark(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              height: 90,
              child: MetricSparkline(
                values: values,
                timestamps: timestamps,
                color: Colors.teal,
                sampleIntervalSeconds: sampleIntervalSeconds,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  DateTime atMs(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);

  testWidgets('long timestamp gap splits into separate line segments', (
    tester,
  ) async {
    await pumpSparkline(
      tester,
      values: const <double>[10, 20, 30, 40],
      timestamps: <DateTime>[atMs(0), atMs(1000), atMs(2000), atMs(10000)],
    );
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    expect(chart.data.lineBarsData, hasLength(2));
    expect(chart.data.maxX, closeTo(10, 0.001));
  });

  testWidgets('narrow card reduces text ticks and uses larger font', (
    tester,
  ) async {
    await pumpSparkline(
      tester,
      width: 110,
      values: const <double>[10, 20, 30, 40, 50, 60, 70],
      timestamps: <DateTime>[for (var i = 0; i < 7; i++) atMs(i * 500)],
      sampleIntervalSeconds: 0.5,
    );
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    final sideTitles = chart.data.titlesData.bottomTitles.sideTitles;
    expect(sideTitles.interval, closeTo(1.5, 0.001));
    final labels = tester
        .widgetList<Text>(find.byType(Text))
        .where((text) => text.data?.endsWith('s') ?? false)
        .toList();
    expect(labels, isNotEmpty);
    expect(labels.every((text) => text.style?.fontSize == 10.5), isTrue);
  });
}
