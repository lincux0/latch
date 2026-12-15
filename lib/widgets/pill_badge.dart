import 'package:material_ui/material_ui.dart';

import '../core/theme/app_tokens.dart';

class PillBadge extends StatelessWidget {
  const PillBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.monospace = false,
  });

  final String label;
  final Color color;
  final IconData? icon;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final textStyle = monospace
        ? AppTextStyles.mono(size: 12, weight: FontWeight.w600, color: color)
        : context.latchText.bodySmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 5),
          ],
          Text(label, style: textStyle),
        ],
      ),
    );
  }
}
