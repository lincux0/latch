import 'package:material_ui/material_ui.dart';

import '../core/app_info.dart';
import '../core/platform/app_platform_policy.dart';
import '../core/theme/app_tokens.dart';

const double kDesktopLayoutBreakpoint = 960;
const double kDesktopSidebarWidth = 236;

bool useWideLayout(BuildContext context, AppPlatformPolicy policy) {
  return policy.wideLayout &&
      MediaQuery.sizeOf(context).width >= kDesktopLayoutBreakpoint;
}

class DesktopNavItem {
  const DesktopNavItem({
    required this.id,
    required this.label,
    required this.icon,
    this.navKey,
    this.onTap,
  });

  final String id;
  final String label;
  final IconData icon;
  final Key? navKey;
  final VoidCallback? onTap;
}

class DesktopSidebar extends StatelessWidget {
  const DesktopSidebar({
    super.key,
    required this.items,
    required this.selectedId,
    this.header,
    this.footer,
    this.brandIconKey,
    this.onBrandTap,
  });

  final List<DesktopNavItem> items;
  final String selectedId;
  final Widget? header;
  final Widget? footer;
  final Key? brandIconKey;
  final VoidCallback? onBrandTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    final icon = Image.asset(
      AppInfo.iconAsset,
      key: brandIconKey,
      width: 34,
      height: 34,
      color: colors.isDark ? colors.accent : null,
      filterQuality: FilterQuality.high,
      semanticLabel: AppInfo.name,
    );
    return Container(
      key: ValueKey<String>('desktop-sidebar-panel-$selectedId'),
      width: kDesktopSidebarWidth,
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(right: BorderSide(color: colors.hairline)),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 20, 14, 16),
              child: InkWell(
                onTap: onBrandTap,
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 4,
                  ),
                  child: Row(
                    children: <Widget>[
                      icon,
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              'Latch',
                              style: text.titleMedium?.copyWith(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.3,
                              ),
                            ),
                            Text(
                              'VPS 工作台',
                              style: text.bodySmall?.copyWith(
                                color: colors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (header != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: header,
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                children: <Widget>[
                  for (final item in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: _DesktopNavTile(
                        item: item,
                        selected: item.id == selectedId,
                      ),
                    ),
                ],
              ),
            ),
            const Spacer(),
            if (footer != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
                child: footer,
              ),
          ],
        ),
      ),
    );
  }
}

class _DesktopNavTile extends StatelessWidget {
  const _DesktopNavTile({required this.item, required this.selected});

  final DesktopNavItem item;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    final borderRadius = BorderRadius.circular(AppRadii.control);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            color: selected ? colors.accentSoft : Colors.transparent,
            borderRadius: borderRadius,
            border: selected
                ? Border.all(color: colors.accent.withValues(alpha: 0.24))
                : null,
          ),
          child: InkWell(
            key: item.navKey,
            borderRadius: borderRadius,
            onTap: item.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: <Widget>[
                  Icon(
                    item.icon,
                    size: 20,
                    color: selected ? colors.accent : colors.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(
                        color: selected ? colors.accent : colors.textPrimary,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class DesktopPageScaffold extends StatelessWidget {
  const DesktopPageScaffold({
    super.key,
    required this.title,
    this.subtitle,
    required this.navItems,
    required this.selectedNavId,
    required this.body,
    this.sidebarHeader,
    this.sidebarFooter,
    this.brandIconKey,
    this.onBrandTap,
    this.actions = const <Widget>[],
    this.showBack = false,
    this.onBack,
  });

  final String title;
  final String? subtitle;
  final List<DesktopNavItem> navItems;
  final String selectedNavId;
  final Widget body;
  final Widget? sidebarHeader;
  final Widget? sidebarFooter;
  final Key? brandIconKey;
  final VoidCallback? onBrandTap;
  final List<Widget> actions;
  final bool showBack;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final colors = context.latchColors;
    final text = context.latchText;
    return Scaffold(
      body: Row(
        children: <Widget>[
          DesktopSidebar(
            items: navItems,
            selectedId: selectedNavId,
            header: sidebarHeader,
            footer: sidebarFooter,
            brandIconKey: brandIconKey,
            onBrandTap: onBrandTap,
          ),
          Expanded(
            child: SafeArea(
              left: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(28, 20, 28, 12),
                    child: Row(
                      children: <Widget>[
                        if (showBack)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: IconButton(
                              key: const ValueKey<String>(
                                'desktop-back-button',
                              ),
                              tooltip: '返回',
                              onPressed:
                                  onBack ??
                                  () => Navigator.of(context).maybePop(),
                              style: IconButton.styleFrom(
                                backgroundColor: colors.surfaceRaised,
                                foregroundColor: colors.textSecondary,
                                minimumSize: const Size(38, 38),
                                padding: EdgeInsets.zero,
                              ),
                              icon: const Icon(
                                Icons.arrow_back_rounded,
                                size: 19,
                              ),
                            ),
                          ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                title,
                                style: text.titleLarge?.copyWith(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.5,
                                ),
                              ),
                              if (subtitle != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    subtitle!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: text.bodySmall?.copyWith(
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (actions.isNotEmpty) ...<Widget>[
                          const SizedBox(width: 12),
                          ...actions,
                        ],
                      ],
                    ),
                  ),
                  Expanded(child: body),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

List<DesktopNavItem> desktopSettingsNavItems(
  BuildContext context, {
  required String selectedId,
  Key? settingsKey,
  VoidCallback? onHostsTap,
  VoidCallback? onSettingsTap,
}) {
  return <DesktopNavItem>[
    DesktopNavItem(
      id: 'hosts',
      label: '主机',
      icon: Icons.dns_outlined,
      navKey: const ValueKey<String>('desktop-sidebar-hosts'),
      onTap:
          onHostsTap ??
          () => Navigator.of(context).popUntil((route) => route.isFirst),
    ),
    DesktopNavItem(
      id: 'settings',
      label: '设置',
      icon: Icons.settings_outlined,
      navKey: settingsKey ?? const ValueKey<String>('desktop-sidebar-settings'),
      onTap:
          onSettingsTap ??
          (selectedId == 'settings'
              ? null
              : () => Navigator.of(context).maybePop()),
    ),
  ];
}
