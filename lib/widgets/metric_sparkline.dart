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
    this.sampleIntervalSeconds = 1,
  });

  final List<double> values;
  final List<DateTime>? timestamps;
  final Color color;
  final double? maxY;
  final double sampleIntervalSeconds;

  static double xAxisMaxFor(int pointCount) =>
      pointCount > 1 ? (pointCount - 1).toDouble() : 1;

  static int xAxisDivisionsFor(int pointCount, {bool compact = false}) {
    if (pointCount < 2) {
      return 0;
    }
    if (compact) {
      if (pointCount <= 4) {
        return 1;
      }
      return 2;
    }
    if (pointCount <= 3) {
      return 1;
    }
    if (pointCount <= 6) {
      return 2;
    }
    if (pointCount <= 12) {
      return 3;
    }
    return 4;
  }

  static String _secondsLabel(double seconds) {
    if (seconds.abs() < 0.05) {
      return '0s';
    }
    final rounded = (seconds * 10).round() / 10;
    final text = (rounded - rounded.roundToDouble()).abs() < 0.001
        ? rounded.toStringAsFixed(0)
        : rounded.toStringAsFixed(1);
    return '-${text}s';
  }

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
    final lastX = xValues.last;
    final maxGapSeconds = math.max(sampleIntervalSeconds * 2.5, 1.0);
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

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth.isFinite && constraints.maxWidth < 140;
        final divisions = xAxisDivisionsFor(values.length, compact: compact);
        final interval = divisions > 0 && right > 0 ? right / divisions : null;
        return LineChart(
          LineChartData(
            minX: 0,
            maxX: right,
            minY: 0,
            maxY: top,
            clipData: const FlClipData.all(),
            gridData: const FlGridData(show: false),
            titlesData: FlTitlesData(
              show: true,
              topTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              leftTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              rightTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: divisions > 0,
                  reservedSize: divisions > 0 ? 17 : 0,
                  interval: interval,
                  minIncluded: true,
                  maxIncluded: true,
                  getTitlesWidget: (value, meta) {
                    if (value < -0.001 || value > right + 0.001) {
                      return const SizedBox.shrink();
                    }
                    final secondsAgo = (right - value)
                        .clamp(0, right)
                        .toDouble();
                    return SideTitleWidget(
                      meta: meta,
                      space: 3,
                      child: Text(
                        _secondsLabel(secondsAgo),
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 10.5,
                          height: 1,
                          color: colors.textMuted,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            borderData: FlBorderData(show: false),
            lineTouchData: const LineTouchData(enabled: false),
            lineBarsData: <LineChartBarData>[
              for (final segment in segments)
                LineChartBarData(
                  spots: segment,
                  isCurved: segment.length > 2,
                  curveSmoothness: 0.32,
                  preventCurveOverShooting: true,
                  color: color,
                  barWidth: 2.2,
                  isStrokeCapRound: true,
                  belowBarData: BarAreaData(
                    show: segment.length > 1,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        color.withValues(alpha: 0.20),
                        color.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                  dotData: FlDotData(
                    show: true,
                    checkToShowDot: (spot, _) =>
                        (spot.x - lastX).abs() < 0.0001,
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
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      },
    );
  }
}
