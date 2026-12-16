import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/theme/app_tokens.dart';

class AppBottomSheet {
  static Future<T?> show<T>({
    required BuildContext context,
    required Widget child,
    String? title,
    String? subtitle,
    bool isDismissible = true,
    bool frosted = false,
    Color? borderColor,
  }) {
    final colors = context.latchColors;
    final text = context.latchText;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.92;
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: isDismissible,
      enableDrag: isDismissible,
      backgroundColor: Colors.transparent,
      barrierColor: colors.overlay,
      elevation: 0,
      constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
      builder: (sheetContext) {
        final insets = MediaQuery.viewInsetsOf(sheetContext);
        final sheetRadius = BorderRadius.vertical(
          top: Radius.circular(AppRadii.sheet),
        );
        Widget panel = Container(
          key: const ValueKey<String>('app-bottom-sheet-panel'),
          decoration: BoxDecoration(
            color: frosted
                ? colors.surface.withValues(alpha: 0.9)
                : colors.surface,
            borderRadius: sheetRadius,
            border: borderColor == null
                ? null
                : Border.all(color: borderColor),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: colors.isDark ? 0.5 : 0.14,
                ),
                blurRadius: 30,
                offset: const Offset(0, -6),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            bottom: insets.bottom == 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const SizedBox(height: 10),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.textMuted.withValues(alpha: 0.32),
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                ),
                if (title != null) ...<Widget>[
                  const SizedBox(height: AppSpacing.sm),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.xxs,
                      AppSpacing.md,
                      0,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(title, style: text.titleLarge),
                              if (subtitle != null) ...<Widget>[
                                const SizedBox(height: AppSpacing.xxs),
                                Text(subtitle, style: text.bodyMedium),
                              ],
                            ],
                          ),
                        ),
                        if (isDismissible)
                          IconButton(
                            tooltip: '关闭',
                            visualDensity: VisualDensity.compact,
                            style: IconButton.styleFrom(
                              backgroundColor: colors.surfaceRaised,
                              foregroundColor: colors.textSecondary,
                              minimumSize: const Size(34, 34),
                              padding: EdgeInsets.zero,
                            ),
                            onPressed: () => Navigator.of(sheetContext).pop(),
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                      ],
                    ),
                  ),
                ],
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.lg,
                    ),
                    child: child,
                  ),
                ),
              ],
            ),
          ),
        );
        if (frosted) {
          panel = ClipRRect(
            borderRadius: sheetRadius,
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: panel,
            ),
          );
        }
        return Padding(
          padding: EdgeInsets.only(bottom: insets.bottom),
          child: panel,
        );
      },
    );
  }
}
