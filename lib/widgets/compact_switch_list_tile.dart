import 'package:material_ui/material_ui.dart';

class CompactSwitchListTile extends SwitchListTile {
  const CompactSwitchListTile({
    super.key,
    required super.value,
    required super.onChanged,
    super.title,
    super.subtitle,
    super.contentPadding,
    super.dense,
    super.selected,
    super.controlAffinity,
    super.tileColor,
    super.selectedTileColor,
    super.shape,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final switchTheme = SwitchTheme.of(context);
    final effectiveControlAffinity =
        controlAffinity ??
        ListTileTheme.of(context).controlAffinity ??
        ListTileControlAffinity.platform;
    final control = ExcludeFocus(
      child: Transform.scale(
        scaleY: 0.8,
        child: Switch(
          value: value,
          onChanged: onChanged,
          materialTapTargetSize:
              materialTapTargetSize ?? MaterialTapTargetSize.shrinkWrap,
          thumbColor: thumbColor,
          trackColor: trackColor,
          trackOutlineColor: trackOutlineColor,
          thumbIcon: thumbIcon,
        ),
      ),
    );
    Widget? leading;
    Widget? trailing;
    (leading, trailing) = switch (effectiveControlAffinity) {
      ListTileControlAffinity.leading => (control, secondary),
      ListTileControlAffinity.trailing ||
      ListTileControlAffinity.platform => (secondary, control),
    };
    final states = <WidgetState>{if (selected) WidgetState.selected};
    final effectiveActiveColor =
        activeThumbColor ??
        switchTheme.thumbColor?.resolve(states) ??
        theme.colorScheme.secondary;
    return MergeSemantics(
      child: ListTile(
        selectedColor: effectiveActiveColor,
        leading: leading,
        title: title,
        subtitle: subtitle,
        trailing: trailing,
        isThreeLine: isThreeLine,
        dense: dense,
        contentPadding: contentPadding,
        enabled: onChanged != null,
        onTap: onChanged != null ? () => onChanged!(!value) : null,
        selected: selected,
        selectedTileColor: selectedTileColor,
        tileColor: tileColor,
        shape: shape,
        autofocus: autofocus,
        focusNode: focusNode,
        hoverColor: hoverColor,
        internalAddSemanticForOnTap: internalAddSemanticForOnTap,
      ),
    );
  }
}
