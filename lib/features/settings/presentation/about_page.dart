import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_info.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/update/app_update.dart';
import '../../../widgets/surface_card.dart';

class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  Future<void> _openGithub(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(appUpdateServiceProvider).openUrl(AppInfo.githubUrl);
    } catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('无法打开 GitHub：$error')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.latchColors;
    final text = context.latchText;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '关于',
          style: text.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: <Widget>[
          const SizedBox(height: AppSpacing.lg),
          Center(
            child: Column(
              children: <Widget>[
                Image.asset(
                  AppInfo.iconAsset,
                  color: colors.isDark ? colors.accent : null,
                  key: const ValueKey<String>('about-app-icon'),
                  width: 76,
                  height: 76,
                  filterQuality: FilterQuality.high,
                  semanticLabel: AppInfo.name,
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  AppInfo.name,
                  style: text.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  AppInfo.tagline,
                  textAlign: TextAlign.center,
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                ListTile(
                  leading: Icon(Icons.tag_rounded, color: colors.accent),
                  title: Text('版本号', style: text.bodyMedium),
                  trailing: Text(
                    AppInfo.version,
                    key: const ValueKey<String>('about-version'),
                    style: AppTextStyles.mono(
                      size: 13,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                Divider(height: 1, color: colors.border),
                ListTile(
                  leading: Icon(
                    Icons.person_outline_rounded,
                    color: colors.textSecondary,
                  ),
                  title: Text('开发者', style: text.bodyMedium),
                  trailing: Text(
                    AppInfo.developer,
                    key: const ValueKey<String>('about-developer'),
                    style: AppTextStyles.mono(
                      size: 13,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                Divider(height: 1, color: colors.border),
                ListTile(
                  key: const ValueKey<String>('about-github'),
                  contentPadding: const EdgeInsets.only(
                    left: AppSpacing.md,
                    right: AppSpacing.sm,
                  ),
                  leading: Icon(
                    Icons.code_rounded,
                    color: colors.textSecondary,
                  ),
                  title: Text('GitHub 仓库', style: text.bodyMedium),
                  trailing: OutlinedButton.icon(
                    key: const ValueKey<String>('about-github-button'),
                    onPressed: () => _openGithub(context, ref),
                    icon: const Icon(Icons.open_in_new_rounded, size: 15),
                    label: const Text('访问'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: text.labelLarge?.copyWith(fontSize: 12.5),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Center(
            child: Text('© 2026 ${AppInfo.developer}', style: text.bodySmall),
          ),
        ],
      ),
    );
  }
}
