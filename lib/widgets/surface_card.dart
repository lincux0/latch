import 'package:material_ui/material_ui.dart';

import '../core/theme/app_tokens.dart';

class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.onTap,
    this.highlighted = false,
    this.semanticLabel,
    this.radius = AppRadii.card,
    this.backgroundColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool highlighted;
  final String? semanticLabel;
  final double radius;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final borderRadius = BorderRadius.circular(radius);
    final fill =
        backgroundColor ?? (highlighted ? colors.surfaceRaised : colors.surface);
    final content = Padding(padding: padding, child: child);
    final card = Material(
      color: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: borderRadius),
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? content
          : InkWell(
              onTap: onTap,
              borderRadius: borderRadius,
              child: content,
            ),
    );
    return Semantics(
      container: true,
      button: onTap != null,
      label: semanticLabel,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: borderRadius,
          border: highlighted
              ? Border.all(color: colors.accent.withValues(alpha: 0.28))
              : null,
          boxShadow: highlighted
              ? AppShadows.floating(context)
              : AppShadows.card(context),
        ),
        child: card,
      ),
    );
  }
}
