import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/app_tokens.dart';

class MetricSparkline extends StatelessWidget {
  const MetricSparkline({
    super.key,
    required this.values,
    required this.color,
    this.maxY,
    this.sampleIntervalSeconds = 1,
  });

  final List<double> values;
  final Color color;
  final double? maxY;
  final double sampleIntervalSeconds;

  static double xAxisMaxFor(int pointCount) =>
      pointCount > 1 ? (pointCount - 1).toDouble() : 1;

  static int xAxisDivisionsFor(int pointCount) {
    if (pointCount < 2) {
      return 0;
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

    final spots = <FlSpot>[
      for (var i = 0; i < values.length; i++)
        FlSpot(i.toDouble(), values[i].clamp(0, double.infinity).toDouble()),
    ];
    final lastIndex = (spots.length - 1).toDouble();
    final highest = values.reduce(math.max);
    final top = maxY ?? math.max(1.0, highest * 1.2);
    final right = xAxisMaxFor(values.length);
    final divisions = xAxisDivisionsFor(values.length);
    final interval = divisions > 0 ? right / divisions : null;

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
              reservedSize: divisions > 0 ? 15 : 0,
              interval: interval,
              minIncluded: true,
              maxIncluded: true,
              getTitlesWidget: (value, meta) {
                if (value < 0 || value > right + 0.001) {
                  return const SizedBox.shrink();
                }
                final secondsAgo =
                    ((right - value).clamp(0, right) * sampleIntervalSeconds)
                        .round();
                return SideTitleWidget(
                  meta: meta,
                  space: 3,
                  child: Text(
                    secondsAgo == 0 ? '0s' : '-${secondsAgo}s',
                    style: TextStyle(
                      fontSize: 8.5,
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
          LineChartBarData(
            spots: spots,
            isCurved: true,
            curveSmoothness: 0.32,
            preventCurveOverShooting: true,
            color: color,
            barWidth: 2.2,
            isStrokeCapRound: true,
            belowBarData: BarAreaData(
              show: true,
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
              checkToShowDot: (spot, _) => spot.x == lastIndex,
              getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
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
  }
}
