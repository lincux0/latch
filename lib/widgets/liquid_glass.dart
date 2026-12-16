import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/theme/app_tokens.dart';

/// Translucent blurred surface used for floating navigation and input controls.
class LiquidGlass extends StatelessWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.enabled = true,
    this.borderRadius = const BorderRadius.all(Radius.circular(AppRadii.card)),
    this.blurSigma = 22,
    this.padding = EdgeInsets.zero,
    this.color,
    this.border,
    this.shadow,
  });

  final Widget child;
  final bool enabled;
  final BorderRadius borderRadius;
  final double blurSigma;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final BoxBorder? border;
  final List<BoxShadow>? shadow;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final base = color ?? colors.surface;
    if (!enabled) {
      return Container(
        padding: padding,
        decoration: BoxDecoration(
          color: base,
          borderRadius: borderRadius,
          border: border,
          boxShadow: shadow,
        ),
        child: child,
      );
    }
    final glassBorder =
        border ??
        Border.all(
          color: Colors.white.withValues(alpha: colors.isDark ? 0.16 : 0.72),
        );
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: borderRadius, boxShadow: shadow),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              border: glassBorder,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  base.withValues(alpha: colors.isDark ? 0.58 : 0.66),
                  base.withValues(alpha: colors.isDark ? 0.36 : 0.44),
                ],
              ),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}
