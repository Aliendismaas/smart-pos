import 'package:flutter/material.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/qty.dart';
import '../../../core/widgets/ui/app_icons.dart';
import '../../product/domain/entities/product.dart';

/// Pieces the computer's tables share: filter chips with counts, the
/// search box, column titles and the stock tag.

/// A filter with how many it holds; filled when chosen.
class CountChip extends StatelessWidget {
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  const CountChip({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final fg = selected ? Colors.white : colors.textPrimary;
    return Material(
      color: selected ? colors.accent : colors.stepperBg,
      shape: const StadiumBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label,
                  style: TextStyle(
                      fontSize: 14.5, fontWeight: FontWeight.w600, color: fg)),
              const SizedBox(width: 8),
              Container(
                constraints: const BoxConstraints(minWidth: 26),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: selected
                      ? Colors.white.withValues(alpha: 0.22)
                      : colors.card,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text('$count',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: selected ? Colors.white : colors.textSecondary)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Name or barcode" search above a table, with a clear button.
class TableSearchBox extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final VoidCallback onChanged;
  final String? hint;

  const TableSearchBox({
    super.key,
    required this.controller,
    required this.onChanged,
    this.focusNode,
    this.hint,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c, width: w),
        );
    return TextField(
      controller: controller,
      focusNode: focusNode,
      onChanged: (_) => onChanged(),
      style: TextStyle(fontSize: 15, color: colors.textPrimary),
      decoration: InputDecoration(
        isDense: true,
        hintText: hint ?? tr('Name or barcode'),
        hintStyle: TextStyle(color: colors.textMuted),
        prefixIcon: Icon(AppIcons.search, size: 19, color: colors.textMuted),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: tr('Clear the search'),
                onPressed: () {
                  controller.clear();
                  onChanged();
                },
                icon: Icon(AppIcons.close, size: 16, color: colors.textMuted),
              ),
        contentPadding: const EdgeInsets.symmetric(vertical: 13),
        border: border(colors.border),
        enabledBorder: border(colors.border),
        focusedBorder: border(colors.accent, 1.5),
      ),
    );
  }
}

/// Column titles: (title, width or null to fill, right-aligned).
class TableHead extends StatelessWidget {
  final List<(String, double?, bool)> columns;
  final EdgeInsets padding;

  const TableHead({
    super.key,
    required this.columns,
    this.padding = const EdgeInsets.fromLTRB(20, 4, 12, 12),
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          for (final (text, width, end) in columns)
            if (text.isEmpty)
              SizedBox(width: width ?? 0)
            else
              _cell(colors, text, width, end),
        ],
      ),
    );
  }

  Widget _cell(PosColors colors, String text, double? width, bool end) {
    final t = Text(text.toUpperCase(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: end ? TextAlign.right : TextAlign.left,
        style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.8,
            color: colors.textMuted));
    return width == null ? Expanded(child: t) : SizedBox(width: width, child: t);
  }
}

/// "24 in stock" in green, "Low · 2 left" in orange, "Out of stock" in red.
class StockTag extends StatelessWidget {
  final Product product;

  const StockTag({super.key, required this.product});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = product;
    if (!p.trackStock) {
      return Text(tr('Not counted'),
          style: TextStyle(fontSize: 14, color: colors.textMuted));
    }
    final stock = qtyWithUnit(p.stock, p.unit);
    final (label, color) = p.isOutOfStock
        ? (tr('Out of stock'), colors.danger)
        : p.isLowStock
            ? (tr('Low · {stock} left', {'stock': stock}), colors.warning)
            : (tr('{stock} in stock', {'stock': stock}), colors.success);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: 13.5, fontWeight: FontWeight.w600, color: color)),
    );
  }
}


/// A line in a row's "⋯" menu; [danger] makes it red.
PopupMenuItem<String> tableMenuItem(
    String value, IconData icon, String label, PosColors colors,
    {bool danger = false, String? note}) {
  final color = danger ? colors.danger : colors.textPrimary;
  return PopupMenuItem(
    key: ValueKey('action-$value'),
    value: value,
    child: Row(
      children: [
        Icon(icon,
            size: 18, color: danger ? colors.danger : colors.textSecondary),
        const SizedBox(width: 12),
        Flexible(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14.5, color: color)),
        ),
        if (note != null) ...[
          const SizedBox(width: 12),
          Text(note,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.warning)),
        ],
      ],
    ),
  );
}
