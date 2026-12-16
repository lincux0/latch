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
  });

  final List<double> values;
  final Color color;
  final double? maxY;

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
    final right = math.max(1.0, lastIndex);

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: right,
        minY: 0,
        maxY: top,
        clipData: const FlClipData.all(),
        gridData: const FlGridData(show: false),
        titlesData: const FlTitlesData(show: false),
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
