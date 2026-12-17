import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/app_tokens.dart';

class MetricSparkline extends StatelessWidget {
  const MetricSparkline({
    super.key,
    required this.values,
    required this.color,
    this.timestamps,
    this.maxY,
    this.showGrid = false,
    this.sampleIntervalSeconds = 1,
  });

  final List<double> values;
  final List<DateTime>? timestamps;
  final Color color;
  final double? maxY;
  final bool showGrid;
  final double sampleIntervalSeconds;

  List<DateTime> _resolveTimestamps() {
    final provided = timestamps;
    if (provided != null && provided.length == values.length) {
      return provided;
    }
    return <DateTime>[
      for (var index = 0; index < values.length; index++)
        DateTime.fromMillisecondsSinceEpoch(
          (index * sampleIntervalSeconds * 1000).round(),
        ),
    ];
  }

  double _gapThresholdSeconds(List<double> xValues) {
    final baseline = math.max(sampleIntervalSeconds * 4.0, 3.0);
    final gaps = <double>[];
    for (var index = 1; index < xValues.length; index++) {
      final gap = xValues[index] - xValues[index - 1];
      if (gap > 0 && gap <= baseline) {
        gaps.add(gap);
      }
    }
    if (gaps.isEmpty) {
      return baseline;
    }
    gaps.sort();
    final median = gaps[(gaps.length - 1) ~/ 2];
    return math.max(baseline, median * 3.0);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    if (values.isEmpty) {
      return SizedBox.expand(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceRaised.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
        ),
      );
    }

    final stamps = _resolveTimestamps();
    final yValues = <double>[
      for (final value in values) value.clamp(0, double.infinity).toDouble(),
    ];
    List<double> xValues;
    double right;
    if (values.length == 1) {
      xValues = <double>[1];
      right = 1;
    } else {
      final firstMs = stamps.first.millisecondsSinceEpoch;
      final lastMs = stamps.last.millisecondsSinceEpoch;
      if (lastMs > firstMs) {
        xValues = <double>[
          for (final stamp in stamps)
            (stamp.millisecondsSinceEpoch - firstMs) / 1000.0,
        ];
        right = xValues.last;
      } else {
        xValues = <double>[
          for (var index = 0; index < values.length; index++)
            index * sampleIntervalSeconds,
        ];
        right = xValues.last > 0 ? xValues.last : 1;
      }
    }

    final highest = yValues.reduce(math.max);
    final top = maxY ?? math.max(1.0, highest * 1.2);
    final maxGapSeconds = _gapThresholdSeconds(xValues);
    final segments = <List<FlSpot>>[];
    var current = <FlSpot>[];
    for (var index = 0; index < values.length; index++) {
      if (current.isNotEmpty && index > 0) {
        final gap = xValues[index] - xValues[index - 1];
        if (gap > maxGapSeconds) {
          segments.add(current);
          current = <FlSpot>[];
        }
      }
      current.add(FlSpot(xValues[index], yValues[index]));
    }
    if (current.isNotEmpty) {
      segments.add(current);
    }

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: right,
        minY: 0,
        maxY: top,
        clipData: const FlClipData.all(),
        gridData: FlGridData(
          show: showGrid,
          drawVerticalLine: false,
          horizontalInterval: top / 4,
          getDrawingHorizontalLine: (_) =>
              FlLine(color: colors.hairline, strokeWidth: 1),
        ),
        titlesData: const FlTitlesData(
          show: false,
          bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        borderData: FlBorderData(show: false),
        lineTouchData: const LineTouchData(enabled: false),
        lineBarsData: <LineChartBarData>[
          for (final segment in segments)
            LineChartBarData(
              spots: segment,
              color: color,
              barWidth: 2.2,
              isStrokeCapRound: true,
              belowBarData: BarAreaData(
                show: segment.length > 1,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    color.withValues(alpha: 0.30),
                    color.withValues(alpha: 0.0),
                  ],
                ),
              ),
              dotData: FlDotData(
                show: true,
                checkToShowDot: (spot, _) => segment.length == 1,
                getDotPainter: (spot, percent, bar, index) =>
                    FlDotCirclePainter(
                      radius: 2.6,
                      color: color,
                      strokeWidth: 2,
                      strokeColor: colors.surface,
                    ),
              ),
            ),
        ],
      ),
      duration: MediaQuery.disableAnimationsOf(context) || segments.length > 1
          ? Duration.zero
          : AppMotion.standard,
      curve: Curves.easeOutCubic,
    );
  }
}
