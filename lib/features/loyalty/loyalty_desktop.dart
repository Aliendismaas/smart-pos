part of 'loyalty_page.dart';

/// Loyalty points on a computer: the points still out there across the top,
/// the rules on the left and the customers with the most points on the
/// right. Save sits in the header.
class _DesktopLoyalty extends StatelessWidget {
  final _LoyaltyPageState page;

  const _DesktopLoyalty(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final changed = p._rules != p._saved;
    return Scaffold(
      backgroundColor: colors.panel,
      body: PointsBuilder(builder: (context, saved, points) {
        final customers = context.watch<CustomersCubit>().state.customers;
        final members = [
          for (final c in customers)
            if ((points[c.id] ?? 0) > 0) (customer: c, points: points[c.id]!),
        ]..sort((a, b) => b.points.compareTo(a.points));
        final total = members.fold<int>(0, (sum, m) => sum + m.points);

        final header = DesktopPageHeader(
          icon: AppIcons.star,
          title: tr('Loyalty points'),
          primary: changed
              ? BarAction(
                  key: const ValueKey('loyalty-save'),
                  icon: Icons.check_rounded,
                  label: tr('Save'),
                  onTap: p._ok ? p._save : null,
                )
              : null,
        );
        final totals = TotalGrid(children: [
          TotalCard(
            key: const ValueKey('loyalty-total'),
            icon: AppIcons.star,
            title: tr('Points customers can still use'),
            value: formatAmount(total.toDouble()),
            color: colors.accent,
            tinted: true,
          ),
          TotalCard(
            key: const ValueKey('loyalty-worth'),
            icon: AppIcons.cash,
            title: tr('What they are worth'),
            value: formatTzs(saved.worth(total)),
            color: colors.success,
          ),
          TotalCard(
            key: const ValueKey('loyalty-members'),
            icon: AppIcons.customers,
            title: tr('Customers with points'),
            value: '${members.length}',
            color: colors.warning,
          ),
        ]);
        final rules = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MenuGroup(children: [
              MenuTile(
                key: const ValueKey('loyalty-on'),
                icon: Icons.stars_outlined,
                title: tr('Give loyalty points'),
                subtitle: tr('When a customer is picked at checkout'),
                trailing: Switch(
                  value: p._on,
                  onChanged: (v) => p._set(() => p._on = v),
                ),
                onTap: () => p._set(() => p._on = !p._on),
              ),
            ]),
            if (p._on) ...p._fields(colors),
          ],
        );
        final best = TableCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                child: Text(tr('Most points'),
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary)),
              ),
              TableHead(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                columns: [
                  (tr('Customer'), null, false),
                  (tr('Worth'), 130, true),
                  (tr('Points'), 90, true),
                ],
              ),
              Divider(height: 1, color: colors.divider),
              if (members.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                      tr('Customers who earn points show here.'),
                      style: TextStyle(
                          fontSize: 14, color: colors.textSecondary)),
                )
              else
                for (final m in members.take(20))
                  InkWell(
                    key: ValueKey('loyalty-${m.customer.id}'),
                    onTap: () =>
                        context.push('/customers/${m.customer.id}'),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                            bottom: BorderSide(color: colors.divider)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(m.customer.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: colors.textPrimary)),
                            ),
                            SizedBox(
                              width: 130,
                              child: Text(formatTzs(saved.worth(m.points)),
                                  textAlign: TextAlign.end,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 14,
                                      color: colors.textSecondary)),
                            ),
                            SizedBox(
                              width: 90,
                              child: Text(
                                  formatAmount(m.points.toDouble()),
                                  textAlign: TextAlign.end,
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: colors.textPrimary)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        );

        return LayoutBuilder(builder: (context, box) {
          final split = box.maxWidth >= 1100;
          final rest = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              totals,
              const SizedBox(height: 20),
              if (split)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: rules),
                    const SizedBox(width: 20),
                    SizedBox(width: 440, child: best),
                  ],
                )
              else ...[
                rules,
                const SizedBox(height: 20),
                best,
              ],
            ],
          );
          // The header, with Save, stays in view while the rest scrolls.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 24, 28, 20),
                child: header,
              ),
              Expanded(
                child: SingleChildScrollView(
                  key: const ValueKey('loyalty-page'),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(28, 0, 28, 24),
                  child: rest,
                ),
              ),
            ],
          );
        });
      }),
    );
  }
}
