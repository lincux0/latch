import 'package:material_ui/material_ui.dart';

import '../core/theme/app_tokens.dart';
import 'liquid_glass.dart';

/// Shared rounded glass input bar used by the command deck and Agent console.
class ConsoleInputBar extends StatelessWidget {
  const ConsoleInputBar({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onSend,
    required this.sendEnabled,
    required this.fieldKey,
    required this.sendButtonKey,
    this.glassEnabled = true,
    this.enabled = true,
    this.busy = false,
    this.minLines = 1,
    this.maxLines = 1,
    this.keyboardType = TextInputType.text,
    this.textInputAction = TextInputAction.send,
    this.onSubmitted,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.style,
  });

  final TextEditingController controller;
  final String hintText;
  final VoidCallback onSend;
  final bool sendEnabled;
  final Key fieldKey;
  final Key sendButtonKey;
  final bool glassEnabled;
  final bool enabled;
  final bool busy;
  final int minLines;
  final int maxLines;
  final TextInputType keyboardType;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onSubmitted;
  final bool autocorrect;
  final bool enableSuggestions;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    return LiquidGlass(
      enabled: glassEnabled,
      borderRadius: const BorderRadius.all(Radius.circular(26)),
      blurSigma: 24,
      color: colors.floatingSurface,
      padding: const EdgeInsets.all(4),
      shadow: AppShadows.floating(context),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Expanded(
            child: TextField(
              key: fieldKey,
              controller: controller,
              enabled: enabled,
              minLines: minLines,
              maxLines: maxLines,
              keyboardType: keyboardType,
              textInputAction: textInputAction,
              autocorrect: autocorrect,
              enableSuggestions: enableSuggestions,
              onSubmitted: onSubmitted,
              style: style,
              decoration: InputDecoration(
                hintText: hintText,
                filled: false,
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                contentPadding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              ),
            ),
          ),
          const SizedBox(width: 4),
          SizedBox(
            width: 36,
            height: 36,
            child: FilledButton(
              key: sendButtonKey,
              onPressed: sendEnabled && !busy ? onSend : null,
              style: FilledButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(36, 36),
                shape: const CircleBorder(),
                backgroundColor: colors.accent,
                foregroundColor: colors.onAccent,
                disabledBackgroundColor: colors.surfaceInset.withValues(
                  alpha: 0.72,
                ),
                disabledForegroundColor: colors.textMuted,
              ),
              child: busy
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.textMuted,
                      ),
                    )
                  : const Icon(Icons.arrow_upward_rounded, size: 18),
            ),
          ),
        ],
      ),
    );
  }
}
