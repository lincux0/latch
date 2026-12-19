import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/app_platform_policy.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../widgets/desktop_shell.dart';
import '../../../widgets/surface_card.dart';

class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.latchColors;
    final text = context.latchText;
    final policy = ref.watch(appPlatformPolicyProvider);
    final settings = ref.watch(appSettingsProvider);
    final themeMode = ref.watch(themeModeProvider);
    final controller = ref.read(appSettingsProvider.notifier);
    final darkActive =
        themeMode == ThemeMode.dark ||
        (themeMode == ThemeMode.system &&
            Theme.of(context).brightness == Brightness.dark);
    final themeLabel = switch (themeMode) {
      ThemeMode.system => '跟随系统明暗',
      ThemeMode.light => '浅色模式',
      ThemeMode.dark => '深色模式',
    };
    final depthPercent = (settings.paletteDepth * 100).round();
    final brightness = Theme.of(context).brightness;

    final children = <Widget>[
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xxs,
              ),
              leading: Icon(
                darkActive
                    ? Icons.dark_mode_outlined
                    : Icons.light_mode_outlined,
                color: colors.accent,
              ),
              title: Text(
                '外观主题',
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(themeLabel, style: text.bodySmall),
              trailing: IconButton(
                key: const ValueKey<String>('theme-toggle-button'),
                tooltip: '切换浅色 / 深色主题',
                onPressed: () => ref.read(themeModeProvider.notifier).toggle(),
                icon: Icon(
                  darkActive
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SurfaceCard(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '配色方案',
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      settings.palette.label,
                      key: const ValueKey<String>('settings-palette-value'),
                      style: AppTextStyles.mono(
                        size: 13,
                        weight: FontWeight.w600,
                        color: colors.accent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text('选择强调色方案，状态与风控语义色保持固定', style: text.bodySmall),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: <Widget>[
                    for (final palette in LatchPalette.values)
                      Builder(
                        builder: (context) {
                          final paletteColors = LatchColors.resolve(
                            brightness,
                            palette: palette,
                            depth: settings.paletteDepth,
                          );
                          final selected = settings.palette == palette;
                          return ChoiceChip(
                            key: ValueKey<String>(
                              'settings-palette-${palette.name}',
                            ),
                            avatar: CircleAvatar(
                              radius: 8,
                              backgroundColor: paletteColors.accent,
                              child: selected
                                  ? Icon(
                                      Icons.check_rounded,
                                      size: 12,
                                      color: paletteColors.onAccent,
                                    )
                                  : null,
                            ),
                            showCheckmark: false,
                            elevation: 0,
                            pressElevation: 0,
                            shadowColor: Colors.transparent,
                            surfaceTintColor: Colors.transparent,
                            label: Text(palette.label),
                            selected: selected,
                            onSelected: (_) => controller.setPalette(palette),
                          );
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SurfaceCard(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '配色深浅',
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      '$depthPercent%',
                      key: const ValueKey<String>(
                        'settings-palette-depth-value',
                      ),
                      style: AppTextStyles.mono(
                        size: 13,
                        weight: FontWeight.w600,
                        color: colors.accent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  settings.paletteDepth < 0.35
                      ? '当前配色偏浅，更清透'
                      : settings.paletteDepth > 0.65
                      ? '当前配色偏深，更浓郁'
                      : '当前为标准深浅',
                  style: text.bodySmall,
                ),
                const SizedBox(height: AppSpacing.xs),
                Slider(
                  key: const ValueKey<String>('settings-palette-depth-slider'),
                  value: settings.paletteDepth,
                  min: 0,
                  max: 1,
                  divisions: 10,
                  label: '$depthPercent%',
                  onChanged: (value) => controller.setPaletteDepth(value),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text('浅', style: text.bodySmall),
                    Text('深', style: text.bodySmall),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: SwitchListTile(
              key: const ValueKey<String>('settings-liquid-glass-switch'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xxs,
              ),
              title: Text(
                '液态玻璃效果',
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                settings.liquidGlass
                    ? '为底部导航与输入区启用通透实时模糊和高光'
                    : '已关闭实时模糊，使用纯色表面',
                style: text.bodySmall,
              ),
              value: settings.liquidGlass,
              onChanged: (value) => controller.setLiquidGlass(value),
            ),
          ),
    ];
    if (useWideLayout(context, policy)) {
      return DesktopPageScaffold(
        title: '外观',
        subtitle: '主题、配色深浅与液态玻璃',
        navItems: desktopSettingsNavItems(
          context,
          selectedId: 'settings',
          onSettingsTap: () => Navigator.of(context).maybePop(),
        ),
        selectedNavId: 'settings',
        brandIconKey: const ValueKey<String>('desktop-appearance-brand-icon'),
        onBrandTap: () => Navigator.of(context).popUntil((route) => route.isFirst),
        showBack: Navigator.of(context).canPop(),
        body: ListView(
          key: const ValueKey<String>('appearance-wide-list'),
          padding: const EdgeInsets.fromLTRB(28, 8, 28, 32),
          children: <Widget>[
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 920),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('外观', style: text.titleLarge),
            Text('主题、配色深浅与液态玻璃', style: text.bodySmall),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: children,
      ),
    );
  }
}
