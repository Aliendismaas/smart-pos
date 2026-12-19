import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/pos_colors.dart';
import '../bloc/sales_bloc.dart';
import '../../../../core/l10n/l10n.dart';

/// Best sellers by revenue, with a bar showing each one against the top
/// seller. Meant to sit inside a card.
class TopProductsList extends StatelessWidget {
  final List<TopProduct> products;
  final PosColors colors;
  final String? emptyMessage;

  const TopProductsList({
    super.key,
    required this.products,
    required this.colors,
    this.emptyMessage,
  });

  static final NumberFormat _money = NumberFormat('#,##0');

  static const _medals = [
    (bg: Color(0xFFFEF3C7), fg: Color(0xFF92400E)), // gold
    (bg: Color(0xFFE2E8F0), fg: Color(0xFF475569)), // silver
    (bg: Color(0xFFFFEDD5), fg: Color(0xFF9A3412)), // bronze
  ];

  @override
  Widget build(BuildContext context) {
    if (products.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
        child: Column(
          children: [
            Icon(Icons.inventory_2_outlined,
                size: 32, color: colors.textSecondary.withValues(alpha: 0.6)),
            const SizedBox(height: 8),
            Text(
              emptyMessage ?? tr('No sales recorded yet'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    final best = products.first.totalRevenue;
    return Column(
      children: [
        for (var i = 0; i < products.length; i++) ...[
          if (i > 0)
            Divider(
              height: 1,
              thickness: 1,
              indent: 60,
              color: colors.border.withValues(alpha: 0.7),
            ),
          _row(i + 1, products[i], best),
        ],
      ],
    );
  }

  Widget _row(int rank, TopProduct product, double best) {
    final medal = rank <= 3 ? _medals[rank - 1] : null;
    final share =
        best > 0 ? (product.totalRevenue / best).clamp(0.0, 1.0) : 0.0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: medal?.bg ?? colors.stepperBg,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$rank',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: medal?.fg ?? colors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        product.productName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 140),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          'TZS ${_money.format(product.totalRevenue)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: share,
                          minHeight: 6,
                          backgroundColor: colors.stepperBg,
                          valueColor: AlwaysStoppedAnimation(colors.accent),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      tr('{amount} sold', {'amount': _money.format(product.totalUnits)}),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
