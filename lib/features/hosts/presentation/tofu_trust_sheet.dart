import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../widgets/app_bottom_sheet.dart';
import '../models/host_profile.dart';

Future<bool?> showTofuTrustSheet(
  BuildContext context, {
  required HostProfile host,
  required String fingerprint,
}) {
  return AppBottomSheet.show<bool>(
    context: context,
    title: '首次连接信任确认',
    subtitle: '${host.name} · ${host.endpoint}',
    child: TofuTrustSheet(host: host, fingerprint: fingerprint),
  );
}

class TofuTrustSheet extends StatelessWidget {
  const TofuTrustSheet({
    super.key,
    required this.host,
    required this.fingerprint,
  });

  final HostProfile host;
  final String fingerprint;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: colors.warning.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(Icons.shield_outlined, color: colors.warning, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  '这是首次连接该主机。请通过可信渠道核对下面的 SHA-256 指纹；信任后若指纹发生变化，连接将被自动阻断。',
                  style: text.bodyMedium?.copyWith(color: colors.textPrimary),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          '服务器主机指纹',
          style: text.bodySmall?.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Container(
          key: const ValueKey<String>('tofu-fingerprint-box'),
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: colors.codeBackground,
            borderRadius: BorderRadius.circular(16),
          ),
          child: SelectableText(
            fingerprint,
            style: AppTextStyles.mono(
              size: 12.5,
              color: colors.textPrimary,
              height: 1.5,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        FilledButton.icon(
          key: const ValueKey<String>('tofu-trust-button'),
          onPressed: () => Navigator.of(context).pop(true),
          icon: const Icon(Icons.verified_user_rounded, size: 18),
          label: const Text('信任并记住此指纹'),
        ),
        const SizedBox(height: AppSpacing.xs),
        OutlinedButton.icon(
          key: const ValueKey<String>('tofu-reject-button'),
          onPressed: () => Navigator.of(context).pop(false),
          style: OutlinedButton.styleFrom(
            backgroundColor: colors.danger.withValues(alpha: 0.10),
            foregroundColor: colors.danger,
          ),
          icon: const Icon(Icons.link_off_rounded, size: 18),
          label: const Text('拒绝并断开'),
        ),
      ],
    );
  }
}
