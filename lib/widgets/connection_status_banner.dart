import 'package:material_ui/material_ui.dart';

import '../core/theme/app_tokens.dart';

class ConnectionStatusBanner extends StatelessWidget {
  const ConnectionStatusBanner({
    super.key,
    required this.hostName,
    this.attempt,
  });

  final String hostName;
  final int? attempt;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    return Semantics(
      liveRegion: true,
      label: '正在恢复连接 $hostName',
      child: IgnorePointer(
        child: Container(
          key: const ValueKey<String>('reconnect-banner'),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: colors.surfaceRaised.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(AppRadii.control),
            border: Border.all(color: colors.warning.withValues(alpha: 0.36)),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: colors.overlay.withValues(alpha: 0.35),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 1.8,
                  color: colors.warning,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  attempt == null
                      ? '正在恢复连接 · $hostName'
                      : '正在恢复连接 · $hostName · 第 $attempt 次',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
