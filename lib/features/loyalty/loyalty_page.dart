import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/utils/money.dart';
import '../../core/utils/qty.dart';
import '../../core/widgets/money_input.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../customers/presentation/customers_cubit.dart';
import '../inventory/presentation/widgets/inventory_widgets.dart';
import '../inventory/presentation/widgets/stock_ui.dart';
import 'loyalty.dart';
import 'points_ui.dart';
import '../desktop/desktop_frame.dart';
import '../desktop/widgets/page_header.dart';
import '../desktop/widgets/table_parts.dart';
import '../desktop/widgets/total_card.dart';

part 'loyalty_desktop.dart';

/// Turns loyalty points on, sets what they cost the shop, and shows who
/// has the most. Route: /loyalty.
class LoyaltyPage extends StatefulWidget implements DesktopLayout {
  const LoyaltyPage({super.key});

  @override
  State<LoyaltyPage> createState() => _LoyaltyPageState();
}

class _LoyaltyPageState extends State<LoyaltyPage> {
  late LoyaltyRules _saved = LoyaltyStore.rules;
  late bool _on = _saved.on;
  late bool _onCredit = _saved.onCredit;
  late final _spend = TextEditingController(text: formatAmount(_saved.spend));
  late final _value = TextEditingController(text: formatAmount(_saved.value));
  late final _minimum = TextEditingController(text: '${_saved.minimum}');

  @override
  void dispose() {
    _spend.dispose();
    _value.dispose();
    _minimum.dispose();
    super.dispose();
  }

  LoyaltyRules get _rules => LoyaltyRules(
        on: _on,
        spend: parseMoney(_spend.text) ?? 0,
        value: parseMoney(_value.text) ?? 0,
        minimum: int.tryParse(_minimum.text) ?? 0,
        onCredit: _onCredit,
      );

  bool get _ok => _rules.spend > 0 && _rules.value > 0;

  Future<void> _save() async {
    final rules = _rules;
    await LoyaltyStore.saveRules(rules);
    if (!mounted) return;
    setState(() => _saved = rules);
    showStockMessage(context, tr('Loyalty points saved'));
  }

  void _set(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopLoyalty(this);
    final colors = PosColors.of(context);
    return Scaffold(
      backgroundColor: colors.panel,
      bottomNavigationBar: _rules == _saved
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: AppButton(
                  key: const ValueKey('loyalty-save'),
                  label: tr('Save'),
                  icon: Icons.check_rounded,
                  onPressed: _ok ? _save : null,
                ),
              ),
            ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: tr('Loyalty points')),
            Expanded(
              child: PointsBuilder(
                builder: (context, rules, points) =>
                    _body(context, rules, points),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, LoyaltyRules saved, PointBalances points) {
    final colors = PosColors.of(context);
    final customers = context.watch<CustomersCubit>().state.customers;
    final members = [
      for (final c in customers)
        if ((points[c.id] ?? 0) > 0) (customer: c, points: points[c.id]!),
    ]..sort((a, b) => b.points.compareTo(a.points));
    final total = members.fold<int>(0, (sum, m) => sum + m.points);
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(AppSpacing.lg, 4, AppSpacing.lg,
          MediaQuery.paddingOf(context).bottom + 24),
      children: [
        HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Points customers can still use'),
                style: TextStyle(
                    fontSize: 14, color: Colors.white.withValues(alpha: 0.85)),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  formatAmount(total.toDouble()),
                  key: const ValueKey('loyalty-total'),
                  style: const TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: HeroStatTile(
                      icon: Icons.payments_outlined,
                      value: formatTzs(saved.worth(total)),
                      label: tr('What they are worth'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: HeroStatTile(
                      icon: Icons.people_alt_outlined,
                      value: '${members.length}',
                      label: tr('Customers with points'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        MenuGroup(children: [
          MenuTile(
            key: const ValueKey('loyalty-on'),
            icon: Icons.stars_outlined,
            title: tr('Give loyalty points'),
            subtitle: tr('When a customer is picked at checkout'),
            trailing: Switch(
              value: _on,
              onChanged: (v) => setState(() => _on = v),
            ),
            onTap: () => setState(() => _on = !_on),
          ),
        ]),
        if (_on) ..._fields(colors),
        if (members.isNotEmpty) ...[
          SectionTitle(tr('Most points')),
          MenuGroup(children: [
            for (final m in members.take(20))
              MenuTile(
                icon: Icons.person_outline_rounded,
                title: m.customer.name,
                subtitle: tr('Worth {amount}',
                    {'amount': formatTzs(saved.worth(m.points))}),
                value: formatAmount(m.points.toDouble()),
                onTap: () => context.push('/customers/${m.customer.id}'),
              ),
          ]),
        ],
      ],
    );
  }

  List<Widget> _fields(PosColors colors) {
    final rules = _rules;
    final percent = rules.rate * 100;
    final high = percent > 10;
    final example = rules.pointsFor(50000, 'Cash');
    return [
      const SizedBox(height: AppSpacing.md),
      SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MoneyInput(
              key: const ValueKey('loyalty-spend'),
              controller: _spend,
              label: tr('Spend for 1 point'),
              onChanged: () => setState(() {}),
            ),
            const SizedBox(height: 14),
            MoneyInput(
              key: const ValueKey('loyalty-value'),
              controller: _value,
              label: tr('1 point is worth'),
              onChanged: () => setState(() {}),
            ),
            const SizedBox(height: 14),
            PointsInput(
              key: const ValueKey('loyalty-minimum'),
              controller: _minimum,
              label: tr('Points needed before using them'),
              onChanged: () => setState(() {}),
            ),
            if (_ok) ...[
              const SizedBox(height: 14),
              Container(
                key: const ValueKey('loyalty-example'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: high ? colors.warningSoft : colors.accentSoft,
                  borderRadius: BorderRadius.circular(AppRadius.tile),
                ),
                child: Text(
                  [
                    tr(
                        'Someone who spends {spent} gets {points}, worth '
                        '{amount}. You give back {percent}% of what they '
                        'spend.',
                        {
                          'spent': formatTzs(50000),
                          'points': pointsLabel(example),
                          'amount': formatTzs(rules.worth(example)),
                          'percent': plainQty(percent),
                        }),
                    if (high) tr('That is a lot. Check both numbers.'),
                  ].join(' '),
                  style: TextStyle(
                      fontSize: 14, height: 1.4, color: colors.textPrimary),
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      MenuGroup(children: [
        MenuTile(
          key: const ValueKey('loyalty-credit'),
          icon: Icons.schedule_rounded,
          title: tr('Points on Pay later sales'),
          subtitle: tr('Off: only sales paid at once give points'),
          iconColor: colors.warning,
          iconBackground: colors.warningSoft,
          trailing: Switch(
            value: _onCredit,
            onChanged: (v) => setState(() => _onCredit = v),
          ),
          onTap: () => setState(() => _onCredit = !_onCredit),
        ),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 10, 6, 0),
        child: Text(
          tr('New numbers count from the next sale. Customers keep the '
              'points they already have.'),
          style: TextStyle(
              fontSize: 13.5, height: 1.35, color: colors.textSecondary),
        ),
      ),
    ];
  }
}
