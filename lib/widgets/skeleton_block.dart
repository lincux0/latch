import 'package:material_ui/material_ui.dart';

import '../core/theme/app_tokens.dart';

class SkeletonBlock extends StatelessWidget {
  const SkeletonBlock({
    super.key,
    this.width,
    required this.height,
    this.radius = AppRadii.control,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: colors.border),
      ),
    );
  }
}

class SkeletonCardList extends StatelessWidget {
  const SkeletonCardList({super.key, this.itemCount = 3});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '正在加载主机列表',
      child: ListView.separated(
        padding: const EdgeInsets.all(AppSpacing.md),
        itemCount: itemCount,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
        itemBuilder: (context, index) {
          return SurfaceCardShell(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const SkeletonBlock(width: 12, height: 12, radius: 999),
                    const SizedBox(width: AppSpacing.xs),
                    SkeletonBlock(
                      width: 120 + (index * 23).toDouble(),
                      height: 18,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                const SkeletonBlock(width: 196, height: 12),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: <Widget>[
                    const SkeletonBlock(width: 72, height: 26, radius: 999),
                    const SizedBox(width: AppSpacing.xs),
                    const SkeletonBlock(width: 64, height: 26, radius: 999),
                    const Spacer(),
                    const SkeletonBlock(width: 84, height: 40),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class SurfaceCardShell extends StatelessWidget {
  const SurfaceCardShell({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: colors.border),
      ),
      child: child,
    );
  }
}
