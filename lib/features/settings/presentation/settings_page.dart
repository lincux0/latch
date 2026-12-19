
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/app_platform_policy.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../widgets/desktop_shell.dart';
import '../../../widgets/surface_card.dart';
import '../../hosts/presentation/host_form_sheet.dart';
import '../../hosts/state/host_controllers.dart';
import 'about_page.dart';
import 'appearance_page.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  Future<void> _addHost(BuildContext context, WidgetRef ref) async {
    final submission = await showHostFormSheet(context);
    if (submission == null || !context.mounted) {
      return;
    }
    try {
      await ref.read(hostListProvider.future);
      await ref
          .read(hostListProvider.notifier)
          .saveHost(
            profile: submission.profile,
            credential: submission.credential,
          );
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('主机已添加')));
    } catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('保存主机失败：$error')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.latchColors;
    final text = context.latchText;
    final settings = ref.watch(appSettingsProvider);
    final policy = ref.watch(appPlatformPolicyProvider);
    final controller = ref.read(appSettingsProvider.notifier);
    final seconds = settings.sampleIntervalSeconds;

    final leftCards = <Widget>[
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              key: const ValueKey<String>('settings-add-host-tile'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xxs,
              ),
              leading: Icon(Icons.add_rounded, color: colors.accent),
              title: Text('添加主机', style: text.titleMedium),
              subtitle: Text('配置新的 VPS SSH 连接与安全凭证', style: text.bodySmall),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: () => _addHost(context, ref),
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
            child: Column(
              children: <Widget>[
                SwitchListTile(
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
                Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: colors.hairline,
                ),
                SwitchListTile(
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
                        ? policy.skipMutatingConfirmationHint
                        : '变更类命令执行前需要轻确认',
                    style: text.bodySmall,
                  ),
                  value: settings.skipMutatingConfirmation,
                  onChanged: (value) =>
                      controller.setSkipMutatingConfirmation(value),
                ),
                Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: colors.hairline,
                ),
                SwitchListTile(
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
              ],
            ),
          ),
    ];
    final rightCards = <Widget>[
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  key: const ValueKey<String>('settings-auto-connect-switch'),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xxs,
                  ),
                  title: Text('开启应用自动连接', style: text.titleMedium),
                  subtitle: Text(
                    settings.autoConnect
                        ? '打开应用时自动验证并连接全部主机'
                        : '关闭时打开应用不自动连接主机',
                    style: text.bodySmall,
                  ),
                  value: settings.autoConnect,
                  onChanged: (value) => controller.setAutoConnect(value),
                ),
                Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: colors.hairline,
                ),
                if (policy.showBackgroundKeepAlive) ...<Widget>[
                  SwitchListTile(
                    key: const ValueKey<String>(
                      'settings-background-keep-alive-switch',
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.xxs,
                    ),
                    title: Text('后台保持连接', style: text.titleMedium),
                    subtitle: Text(
                      settings.backgroundKeepAlive
                          ? '后台常驻通知并保持 SSH 连接与监控（Android 15+ 最长 6 小时）'
                          : '已关闭后台保活，切到后台后系统可能暂停连接',
                      style: text.bodySmall,
                    ),
                    value: settings.backgroundKeepAlive,
                    onChanged: (value) =>
                        controller.setBackgroundKeepAlive(value),
                  ),
                  Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    color: colors.hairline,
                  ),
                ],
                SwitchListTile(
                  key: const ValueKey<String>('settings-host-region-switch'),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xxs,
                  ),
                  title: Text('显示主机地区', style: text.titleMedium),
                  subtitle: Text(
                    settings.showHostRegion
                        ? '将主机公网 IP 发送至 ipwho.is 查询国家/地区，内网地址不会发送'
                        : '默认关闭，不向第三方查询主机 IP 属地',
                    style: text.bodySmall,
                  ),
                  value: settings.showHostRegion,
                  onChanged: (value) => controller.setShowHostRegion(value),
                ),
              ],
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
                Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: colors.hairline,
                ),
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
            child: ListTile(
              key: const ValueKey<String>('settings-appearance-tile'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xxs,
              ),
              leading: Icon(Icons.palette_outlined, color: colors.accent),
              title: Text('外观', style: text.titleMedium),
              subtitle: Text('主题、配色深浅与液态玻璃', style: text.bodySmall),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const AppearancePage()),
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
              leading: Icon(Icons.info_outline_rounded, color: colors.accent),
              title: Text('关于', style: text.titleMedium),
              subtitle: Text('版本、更新与开发者信息', style: text.bodySmall),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const AboutPage()),
              ),
            ),
          ),
    ];
    if (useWideLayout(context, policy)) {
      return DesktopPageScaffold(
        title: '设置',
        subtitle: '采样、命令台、连接、Agent 与应用选项',
        navItems: desktopSettingsNavItems(context, selectedId: 'settings'),
        selectedNavId: 'settings',
        brandIconKey: const ValueKey<String>('desktop-settings-brand-icon'),
        onBrandTap: () {
          final navigator = Navigator.of(context);
          if (navigator.canPop()) {
            navigator.popUntil((route) => route.isFirst);
          }
        },
        showBack: Navigator.of(context).canPop(),
        body: ListView(
          key: const ValueKey<String>('settings-wide-list'),
          padding: const EdgeInsets.fromLTRB(28, 8, 28, 32),
          children: <Widget>[
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: leftCards,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: rightCards,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text('设置', style: text.titleLarge)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: <Widget>[
          ...leftCards,
          const SizedBox(height: AppSpacing.sm),
          ...rightCards,
        ],
      ),
    );
  }
}
