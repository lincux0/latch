import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/settings/app_settings.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../widgets/surface_card.dart';
import 'about_page.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.latchColors;
    final text = context.latchText;
    final settings = ref.watch(appSettingsProvider);
    final themeMode = ref.watch(themeModeProvider);
    final controller = ref.read(appSettingsProvider.notifier);
    final seconds = settings.sampleIntervalSeconds;
    final darkActive =
        themeMode == ThemeMode.dark ||
        (themeMode == ThemeMode.system &&
            Theme.of(context).brightness == Brightness.dark);
    final themeLabel = switch (themeMode) {
      ThemeMode.system => '跟随系统明暗',
      ThemeMode.light => '浅色模式',
      ThemeMode.dark => '深色模式',
    };

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('设置', style: text.titleLarge),
            Text('采样间隔与命令台偏好', style: text.bodySmall),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: <Widget>[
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
                    Expanded(child: Text('设备状态采样间隔', style: text.titleMedium)),
                    Text(
                      '${seconds.toStringAsFixed(1)} 秒',
                      key: const ValueKey<String>('settings-interval-value'),
                      style: AppTextStyles.mono(
                        size: 13,
                        weight: FontWeight.w600,
                        color: colors.accent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text('监控页刷新 CPU、内存、磁盘与网络的频率（0.5–3.0 秒）', style: text.bodySmall),
                const SizedBox(height: AppSpacing.xs),
                Slider(
                  key: const ValueKey<String>('settings-interval-slider'),
                  value: seconds.clamp(
                    AppSettings.minSampleIntervalMs / 1000,
                    AppSettings.maxSampleIntervalMs / 1000,
                  ),
                  min: AppSettings.minSampleIntervalMs / 1000,
                  max: AppSettings.maxSampleIntervalMs / 1000,
                  divisions:
                      (AppSettings.maxSampleIntervalMs -
                          AppSettings.minSampleIntervalMs) ~/
                      AppSettings.sampleIntervalStepMs,
                  label: '${seconds.toStringAsFixed(1)} 秒',
                  onChanged: (value) =>
                      controller.setSampleIntervalMs((value * 1000).round()),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text('0.5 秒', style: text.bodySmall),
                    Text('3.0 秒', style: text.bodySmall),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: SwitchListTile(
              key: const ValueKey<String>('settings-send-on-enter-switch'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xxs,
              ),
              title: Text('回车键发送命令', style: text.titleMedium),
              subtitle: Text(
                settings.sendCommandOnEnter
                    ? '在命令台按回车直接执行当前命令'
                    : '在命令台按回车换行，使用发送按钮执行',
                style: text.bodySmall,
              ),
              value: settings.sendCommandOnEnter,
              onChanged: (value) => controller.setSendCommandOnEnter(value),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: SwitchListTile(
              key: const ValueKey<String>('settings-quick-actions-switch'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xxs,
              ),
              title: Text('快捷动作', style: text.titleMedium),
              subtitle: Text(
                settings.showQuickActions
                    ? '在命令台顶部显示快捷动作卡片'
                    : '已隐藏命令台顶部的快捷动作卡片',
                style: text.bodySmall,
              ),
              value: settings.showQuickActions,
              onChanged: (value) => controller.setShowQuickActions(value),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: SwitchListTile(
              key: const ValueKey<String>(
                'settings-skip-mutating-confirm-switch',
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xxs,
              ),
              title: Text('变更命令无需确认', style: text.titleMedium),
              subtitle: Text(
                settings.skipMutatingConfirmation
                    ? '变更类命令将直接执行，高危命令仍需滑动或生物识别放行'
                    : '变更类命令执行前需要轻确认',
                style: text.bodySmall,
              ),
              value: settings.skipMutatingConfirmation,
              onChanged: (value) =>
                  controller.setSkipMutatingConfirmation(value),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: SwitchListTile(
              key: const ValueKey<String>('settings-auto-connect-switch'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xxs,
              ),
              title: Text('开启应用自动连接', style: text.titleMedium),
              subtitle: Text(
                settings.autoConnect ? '打开应用时自动验证并连接全部主机' : '关闭时打开应用不自动连接主机',
                style: text.bodySmall,
              ),
              value: settings.autoConnect,
              onChanged: (value) => controller.setAutoConnect(value),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  key: const ValueKey<String>(
                    'settings-agent-work-process-switch',
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xxs,
                  ),
                  title: Text('显示工作过程', style: text.titleMedium),
                  subtitle: Text(
                    settings.showAgentWorkProcess
                        ? '在 Agent 对话中展示推理与工具调用过程'
                        : '已隐藏 Agent 工作过程',
                    style: text.bodySmall,
                  ),
                  value: settings.showAgentWorkProcess,
                  onChanged: (value) =>
                      controller.setShowAgentWorkProcess(value),
                ),
                Divider(height: 1, color: colors.border),
                SwitchListTile(
                  key: const ValueKey<String>(
                    'settings-agent-work-collapse-switch',
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xxs,
                  ),
                  title: Text('默认折叠工作过程', style: text.titleMedium),
                  subtitle: Text(
                    settings.showAgentWorkProcess
                        ? (settings.collapseAgentWorkProcess
                              ? '工作过程默认收起，点击可展开'
                              : '工作过程默认展开，点击可收起')
                        : '开启“显示工作过程”后可设置',
                    style: text.bodySmall,
                  ),
                  value: settings.collapseAgentWorkProcess,
                  onChanged: settings.showAgentWorkProcess
                      ? (value) => controller.setCollapseAgentWorkProcess(value)
                      : null,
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
              title: Text('液态玻璃效果', style: text.titleMedium),
              subtitle: Text(
                settings.liquidGlass
                    ? '底部导航与输入区启用实时模糊和半透明高光'
                    : '已关闭实时模糊，使用纯色表面',
                style: text.bodySmall,
              ),
              value: settings.liquidGlass,
              onChanged: (value) => controller.setLiquidGlass(value),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xxs,
              ),
              leading: Icon(
                Icons.palette_outlined,
                color: colors.textSecondary,
              ),
              title: Text('外观主题', style: text.titleMedium),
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
            padding: EdgeInsets.zero,
            child: ListTile(
              key: const ValueKey<String>('settings-about-tile'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xxs,
              ),
              leading: Icon(
                Icons.info_outline_rounded,
                color: colors.textSecondary,
              ),
              title: Text('关于', style: text.titleMedium),
              subtitle: Text('版本与开发者信息', style: text.bodySmall),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const AboutPage()),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
