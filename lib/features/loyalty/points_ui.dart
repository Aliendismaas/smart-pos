import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/l10n/l10n.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../customers/domain/customer.dart';
import '../sales/presentation/bloc/sales_bloc.dart';
import '../shop/presentation/widgets/shop_fields.dart';
import 'loyalty.dart';

/// Every customer's points, by customer id.
typedef PointBalances = Map<String, int>;

/// Builds with the loyalty rules and everyone's points, kept up to date.
class PointsBuilder extends StatelessWidget {
  final Widget Function(BuildContext, LoyaltyRules rules, PointBalances points)
      builder;

  const PointsBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: LoyaltyStore.changes,
        builder: (context, _) => BlocBuilder<SalesBloc, SalesState>(
          buildWhen: (p, c) => p.revision != c.revision,
          builder: (context, state) => builder(
            context,
            LoyaltyStore.rules,
            LoyaltyStore.balances(
                state.queries.withPoints(), LoyaltyStore.entries()),
          ),
        ),
      );
}

String pointsLabel(int n) => trn(n, '{n} point', '{n} points');

/// A field for a whole number of points.
class PointsInput extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool autofocus;
  final VoidCallback onChanged;

  const PointsInput({
    super.key,
    required this.controller,
    required this.label,
    this.autofocus = false,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(7),
        ],
        onChanged: (_) => onChanged(),
        style: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: PosColors.of(context).textPrimary,
        ),
        decoration: shopField(context, label, '0', icon: Icons.stars_outlined),
      );
}

/// Asks how many of [balance] points to use on a cart whose items cost
/// [payable]. Null when closed; 0 for none.
Future<int?> showUsePointsSheet(
  BuildContext context, {
  required Customer customer,
  required LoyaltyRules rules,
  required int balance,
  required double payable,
  required int current,
}) =>
    showAppSheet<int>(
      context: context,
      title: tr('Use points'),
      subtitle: tr('{name} has {points}, worth {amount}.', {
        'name': customer.name,
        'points': pointsLabel(balance),
        'amount': formatTzs(rules.worth(balance)),
      }),
      builder: (_) => _UsePointsBody(
        rules: rules,
        most: rules.usable(balance, payable),
        payable: payable,
        current: current,
      ),
    );

class _UsePointsBody extends StatefulWidget {
  final LoyaltyRules rules;
  final int most;
  final double payable;
  final int current;

  const _UsePointsBody({
    required this.rules,
    required this.most,
    required this.payable,
    required this.current,
  });

  @override
  State<_UsePointsBody> createState() => _UsePointsBodyState();
}

class _UsePointsBodyState extends State<_UsePointsBody> {
  late final _points = TextEditingController(
      text: '${widget.current > 0 ? widget.current : widget.most}');

  @override
  void dispose() {
    _points.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final n = int.tryParse(_points.text) ?? 0;
    final tooMany = n > widget.most;
    final worth = widget.rules.worth(n);
    final off = worth > widget.payable ? widget.payable : worth;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PointsInput(
            key: const ValueKey('use-points-field'),
            controller: _points,
            label: tr('Points to use'),
            autofocus: true,
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: 10),
          Text(
            tooMany
                ? tr('At most {n} on this sale.', {'n': widget.most})
                : tr('Takes {amount} off', {'amount': formatTzs(off)}),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: tooMany ? colors.danger : colors.success,
            ),
          ),
          const SizedBox(height: 16),
          AppButton(
            key: const ValueKey('use-points-apply'),
            label: tr('Use points'),
            icon: Icons.check_rounded,
            onPressed:
                n <= 0 || tooMany ? null : () => Navigator.of(context).pop(n),
          ),
          if (widget.current > 0) ...[
            const SizedBox(height: 10),
            AppButton(
              label: tr('Don\'t use points'),
              style: AppButtonStyle.dangerTonal,
              onPressed: () => Navigator.of(context).pop(0),
            ),
          ],
        ],
      ),
    );
  }
}

/// Gives [customer] points by hand, or takes some off.
Future<PointEntry?> showGivePointsSheet(
        BuildContext context, Customer customer, int balance) =>
    showAppSheet<PointEntry>(
      context: context,
      title: tr('Loyalty points'),
      subtitle: tr('{name} has {points} now.',
          {'name': customer.name, 'points': pointsLabel(balance)}),
      builder: (_) => _GivePointsBody(customer: customer, balance: balance),
    );

class _GivePointsBody extends StatefulWidget {
  final Customer customer;
  final int balance;

  const _GivePointsBody({required this.customer, required this.balance});

  @override
  State<_GivePointsBody> createState() => _GivePointsBodyState();
}

class _GivePointsBodyState extends State<_GivePointsBody> {
  final _points = TextEditingController();
  final _note = TextEditingController();
  bool _give = true;
  bool _saving = false;

  @override
  void dispose() {
    _points.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(int n) async {
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final entry = await LoyaltyStore.give(widget.customer, _give ? n : -n,
        note: _note.text);
    navigator.pop(entry);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final n = int.tryParse(_points.text) ?? 0;
    final tooMany = !_give && n > widget.balance;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PillToggle<bool>(
            trackColor: colors.stepperBg,
            options: [
              PillOption(true, tr('Give')),
              PillOption(false, tr('Take off')),
            ],
            value: _give,
            onChanged: (v) => setState(() => _give = v),
          ),
          const SizedBox(height: 14),
          PointsInput(
            key: const ValueKey('give-points-field'),
            controller: _points,
            label: tr('Points'),
            autofocus: true,
            onChanged: () => setState(() {}),
          ),
          if (tooMany)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                tr('They don\'t have that many.'),
                style: TextStyle(fontSize: 13, color: colors.danger),
              ),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(fontSize: 16, color: colors.textPrimary),
            decoration: shopField(
                context, tr('Why? (optional)'), tr('e.g. Holiday gift'),
                icon: Icons.notes_rounded),
          ),
          const SizedBox(height: 16),
          AppButton(
            key: const ValueKey('give-points-save'),
            label: _give ? tr('Give points') : tr('Take points off'),
            icon: Icons.check_rounded,
            onPressed: n <= 0 || tooMany || _saving ? null : () => _save(n),
          ),
        ],
      ),
    );
  }
}
