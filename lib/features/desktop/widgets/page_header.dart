import 'package:flutter/material.dart';

import '../../../core/theme/pos_colors.dart';

/// One button in a page header's joined bar.
class BarAction {
  final Key? key;
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const BarAction(
      {this.key, required this.icon, required this.label, this.onTap});
}

/// The top of a computer page, kept to one compact line: an icon, the
/// title, then joined buttons and one main button. Narrower than [compactBelow]
/// the joined buttons show only their icons.
class DesktopPageHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<BarAction> actions;
  final BarAction? primary;

  /// Shown between the title and the buttons (e.g. a period picker).
  final Widget? middle;

  /// Narrower than this the joined buttons show only their icons.
  final double compactBelow;

  const DesktopPageHeader({
    super.key,
    required this.icon,
    required this.title,
    this.actions = const [],
    this.primary,
    this.middle,
    this.compactBelow = 900,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (context, box) => _row(context, box.maxWidth < compactBelow));

  Widget _row(BuildContext context, bool compact) {
    final colors = PosColors.of(context);
    final main = primary;
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: colors.accentSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 21, color: colors.accent),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: colors.textPrimary)),
        ),
        if (middle != null) ...[middle!, const SizedBox(width: 12)],
        if (actions.isNotEmpty)
          Container(
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: IntrinsicHeight(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final a in actions) ...[
                    if (a != actions.first)
                      VerticalDivider(width: 1, color: colors.border),
                    BarButton(
                      key: a.key,
                      icon: a.icon,
                      label: a.label,
                      compact: compact,
                      onTap: a.onTap,
                    ),
                  ],
                ],
              ),
            ),
          ),
        if (main != null) ...[
          const SizedBox(width: 12),
          FilledButton.icon(
            key: main.key,
            onPressed: main.onTap,
            style: FilledButton.styleFrom(
              backgroundColor: colors.accent,
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            icon: Icon(main.icon, size: 19, color: Colors.white),
            label: Text(main.label,
                style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white)),
          ),
        ],
      ],
    );
  }
}

/// A button in the joined bar: a small tinted icon and a label.
class BarButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  /// Only the icon, with the label as a tooltip (narrow windows).
  final bool compact;

  const BarButton(
      {super.key,
      required this.icon,
      required this.label,
      this.onTap,
      this.compact = false});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final on = onTap != null;
    final button = InkWell(
      onTap: onTap,
      child: Padding(
        padding:
            EdgeInsets.symmetric(horizontal: compact ? 12 : 16, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: colors.accentSoft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon,
                  size: 16, color: on ? colors.accent : colors.textMuted),
            ),
            if (!compact) ...[
              const SizedBox(width: 10),
              Text(label,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: on ? colors.textPrimary : colors.textMuted)),
            ],
          ],
        ),
      ),
    );
    return compact ? Tooltip(message: label, child: button) : button;
  }
}

/// A white card with a border, as the tables sit in.
class TableCard extends StatelessWidget {
  final Widget child;

  const TableCard({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

/// A button that opens a short list to pick from (e.g. the period), with
/// the picked one's name on it. Items have the key 'pick-{value}' (an
/// enum's name).
class PickButton<T> extends StatelessWidget {
  final IconData icon;
  final String label;
  final T selected;

  /// Value, its name and an optional note on the right (e.g. a count).
  final List<(T, String, String?)> options;
  final ValueChanged<T> onPicked;

  const PickButton({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.options,
    required this.onPicked,
  });

  static String keyOf(Object? value) =>
      'pick-${value is Enum ? value.name : value}';

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return PopupMenuButton<T>(
      tooltip: '',
      position: PopupMenuPosition.under,
      color: colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.border),
      ),
      onSelected: onPicked,
      itemBuilder: (_) => [
        for (final (value, name, note) in options)
          PopupMenuItem<T>(
            key: ValueKey(keyOf(value)),
            value: value,
            child: SizedBox(
              width: 200,
              child: Row(
                children: [
                  Expanded(
                    child: Text(name,
                        style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: value == selected
                                ? FontWeight.w700
                                : FontWeight.w400,
                            color: value == selected
                                ? colors.accent
                                : colors.textPrimary)),
                  ),
                  if (note != null)
                    Text(note,
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary)),
                ],
              ),
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: colors.textSecondary),
            const SizedBox(width: 8),
            Text(label,
                style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary)),
            const SizedBox(width: 4),
            Icon(Icons.keyboard_arrow_down_rounded,
                size: 20, color: colors.textSecondary),
          ],
        ),
      ),
    );
  }
}

/// Tabs in a white box, as at the top of Inventory. Each tab has the key
/// 'tab-{value}' (an enum's name).
class PageTabs<T> extends StatelessWidget {
  final List<(T, String)> tabs;
  final T selected;
  final ValueChanged<T> onTap;

  const PageTabs(
      {super.key,
      required this.tabs,
      required this.selected,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (value, label) in tabs)
            Semantics(
              selected: value == selected,
              button: true,
              child: Material(
                key: ValueKey('tab-${value is Enum ? value.name : value}'),
                color: value == selected
                    ? colors.accentSoft
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  onTap: () => onTap(value),
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 10),
                    child: Text(label,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: value == selected
                                ? colors.accent
                                : colors.textSecondary)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
