import 'dart:async';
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
        final media = MediaQuery.of(sheetContext);
        final insets = media.viewInsets;
        final availableHeight = media.size.height - insets.bottom;
        final shortViewport = availableHeight < 360;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final focusContext = FocusManager.instance.primaryFocus?.context;
          if (focusContext == null || !focusContext.mounted) {
            return;
          }
          if (Scrollable.maybeOf(focusContext) == null) {
            return;
          }
          unawaited(
            Scrollable.ensureVisible(
              focusContext,
              alignment: 0.5,
              duration: AppMotion.fast,
              curve: AppMotion.curve,
            ).catchError((Object _) {}),
          );
        });
        final sheetRadius = BorderRadius.vertical(
          top: Radius.circular(AppRadii.sheet),
        );
        final closeButton = isDismissible
            ? IconButton(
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
              )
            : null;
        final Widget? fixedHeader = title == null
            ? null
            : Padding(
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
                          Text(
                            title,
                            style: text.titleLarge,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (subtitle != null) ...<Widget>[
                            const SizedBox(height: AppSpacing.xxs),
                            Text(subtitle, style: text.bodyMedium),
                          ],
                        ],
                      ),
                    ),
                    ?closeButton,
                  ],
                ),
              );
        final scrollChild = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (shortViewport && title != null) ...<Widget>[
              Row(
                key: const ValueKey<String>('app-bottom-sheet-compact-title'),
                children: <Widget>[
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  ?closeButton,
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
            KeyedSubtree(
              key: const ValueKey<String>('app-bottom-sheet-content'),
              child: child,
            ),
          ],
        );
        Widget panel = Container(
          key: const ValueKey<String>('app-bottom-sheet-panel'),
          decoration: BoxDecoration(
            color: frosted
                ? colors.surface.withValues(alpha: 0.9)
                : colors.surface,
            borderRadius: sheetRadius,
            border: borderColor == null ? null : Border.all(color: borderColor),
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
                SizedBox(height: shortViewport ? 6 : 10),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.textMuted.withValues(alpha: 0.32),
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                ),
                if (!shortViewport && fixedHeader != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: fixedHeader,
                  )
                else
                  const SizedBox.shrink(),
                Flexible(
                  child: SingleChildScrollView(
                    key: const ValueKey<String>('app-bottom-sheet-scroll'),
                    padding: shortViewport
                        ? const EdgeInsets.fromLTRB(
                            AppSpacing.md,
                            AppSpacing.xs,
                            AppSpacing.md,
                            AppSpacing.md,
                          )
                        : const EdgeInsets.fromLTRB(
                            AppSpacing.md,
                            AppSpacing.md,
                            AppSpacing.md,
                            AppSpacing.lg,
                          ),
                    child: scrollChild,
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
