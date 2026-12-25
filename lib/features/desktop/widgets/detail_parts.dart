import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/go_back.dart';
import '../../../core/widgets/ui/app_icons.dart';
import 'page_header.dart';

/// One record on a computer (an order, an invoice, a customer…): a header
/// with the way back, its name and tag, and buttons; then [children].
class DetailScaffold extends StatelessWidget {
  final Key? listKey;
  final DetailHeader header;
  final List<Widget> children;

  const DetailScaffold({
    super.key,
    this.listKey,
    required this.header,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    // Esc goes back, as it closed these when they were windows.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            context.goBack(header.backTo),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: colors.panel,
          body: ListView(
            key: listKey,
            primary: false,
            padding: const EdgeInsets.fromLTRB(28, 22, 28, 32),
            children: [header, const SizedBox(height: 20), ...children],
          ),
        ),
      ),
    );
  }
}

/// The top of a detail page: back, the title with a tag beside it, joined
/// buttons, a red one (delete) and the main button. When the line gets
/// short the buttons go under the title, and lose their labels only if
/// even that line is short.
class DetailHeader extends StatelessWidget {
  final String title;

  /// Where back goes when there is no page to return to.
  final String backTo;
  final Widget? tag;
  final List<BarAction> actions;
  final BarAction? danger;
  final BarAction? primary;

  const DetailHeader({
    super.key,
    required this.title,
    required this.backTo,
    this.tag,
    this.actions = const [],
    this.danger,
    this.primary,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    // Measured, not guessed: Swahili labels are longer than English ones.
    final family = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    double measure(String text, double size) {
      final painter = TextPainter(
        text: TextSpan(
            text: text,
            style: TextStyle(
                fontFamily: family,
                fontSize: size,
                fontWeight: FontWeight.w600)),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    // A bar button: padding 2 × 16, chip 28, gap 10, a divider.
    final barWide = actions.fold<double>(
        2, (sum, a) => sum + measure(a.label, 15) + 28 + 10 + 32 + 1);
    final main = primary;
    final rightWide = (danger == null ? 0 : 10 + 48) +
        (main == null ? 0 : 12 + measure(main.label, 15.5) + 19 + 8 + 40 + 4);

    return LayoutBuilder(builder: (context, box) {
      const minTitle = 48 + 14 + 240.0;
      final twoLines = box.maxWidth < minTitle + 16 + barWide + rightWide;
      final compact = twoLines && box.maxWidth < barWide + rightWide + 8;

      final title = Row(
        children: [
          IconButton(
            key: const ValueKey('detail-back'),
            tooltip: tr('Back'),
            style: IconButton.styleFrom(
              backgroundColor: colors.card,
              minimumSize: const Size(44, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: colors.border),
              ),
            ),
            onPressed: () => context.goBack(backTo),
            icon: Icon(AppIcons.back, size: 20, color: colors.textPrimary),
          ),
          const SizedBox(width: 14),
          Flexible(
            child: Text(this.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: colors.textPrimary)),
          ),
          if (tag != null) ...[const SizedBox(width: 12), tag!],
        ],
      );

      final buttons = <Widget>[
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
        if (danger != null) ...[
          const SizedBox(width: 10),
          IconButton(
            key: danger!.key,
            tooltip: danger!.label,
            style: IconButton.styleFrom(
              backgroundColor: colors.dangerSoft,
              minimumSize: const Size(48, 48),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: danger!.onTap,
            icon: Icon(danger!.icon, size: 19, color: colors.danger),
          ),
        ],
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
      ];
      if (buttons.isEmpty) return title;
      if (!twoLines) {
        return Row(children: [
          Expanded(child: title),
          const SizedBox(width: 16),
          ...buttons,
        ]);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          title,
          const SizedBox(height: 14),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: buttons),
        ],
      );
    });
  }
}

/// A card with a title (and an optional button beside it).
class DetailPanel extends StatelessWidget {
  final String title;
  final Widget? action;
  final Widget child;
  final EdgeInsets padding;

  const DetailPanel({
    super.key,
    required this.title,
    required this.child,
    this.action,
    this.padding = const EdgeInsets.fromLTRB(22, 0, 22, 18),
  });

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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 16, 14, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(title,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary)),
                ),
                if (action != null) action!,
              ],
            ),
          ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// A label on the left and its value on the right; a value that opens
/// something is in the accent colour with an arrow.
class FactRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final bool bold;
  final VoidCallback? onTap;

  const FactRow(this.label, this.value,
      {super.key, this.valueColor, this.bold = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(label,
                style: TextStyle(fontSize: 14.5, color: colors.textSecondary)),
          ),
          const SizedBox(width: 16),
          Flexible(
            flex: 2,
            child: Text(
              onTap == null ? value : '$value  ›',
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: bold ? 16 : 14.5,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
                color: onTap != null
                    ? colors.accent
                    : valueColor ?? colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
    return onTap == null
        ? row
        : InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: row,
          );
  }
}

/// The main column and a side column, side by side when there is room
/// ([twoColumnsFrom]) and one above the other when not.
class DetailColumns extends StatelessWidget {
  final Widget main;
  final Widget side;
  final double sideWidth;
  final double twoColumnsFrom;

  const DetailColumns({
    super.key,
    required this.main,
    required this.side,
    this.sideWidth = 380,
    this.twoColumnsFrom = 960,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        if (box.maxWidth < twoColumnsFrom) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [main, const SizedBox(height: 16), side],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: main),
            const SizedBox(width: 20),
            SizedBox(width: sideWidth, child: side),
          ],
        );
      });
}

/// A coloured pill (a status).
class DetailTag extends StatelessWidget {
  final String label;
  final Color color;
  final Color background;

  const DetailTag(
      {super.key,
      required this.label,
      required this.color,
      required this.background});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 13.5, fontWeight: FontWeight.w600, color: color)),
      );
}
