import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/service_locator.dart' as di;
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/go_back.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/window_parts.dart';
import '../../../customers/presentation/customers_cubit.dart';
import '../../../inventory/presentation/inventory_cubit.dart';
import '../../../product/domain/repositories/product_repository.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../../../staff/staff.dart';
import '../../data/sale_return_service.dart';
import '../../domain/entities/sale_charge.dart';
import '../../domain/entities/sale_transaction.dart';
import '../../domain/repositories/sales_repository.dart';
import '../../domain/sale_returns.dart';
import '../bloc/sales_bloc.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/utils/qty.dart';
import '../../../billing/presentation/widgets/cart_sheets.dart' show showQuantitySheet;

part 'return_desktop.dart';

/// Takes items back from a past sale and gives the money back.
class ReturnPage extends StatelessWidget implements DesktopLayout {
  final String saleId;

  /// The sale when the caller has it; otherwise it's looked up by [saleId].
  final SaleTransaction? sale;

  /// Replaces the real service in tests.
  final SaleReturnService? service;

  const ReturnPage({super.key, required this.saleId, this.sale, this.service});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SalesBloc, SalesState>(
      builder: (context, state) {
        final found = sale ?? state.queries.byId(saleId);
        if (found == null || found.isReturn) {
          if (DesktopScope.of(context)) {
            return _ReturnWindow(
              title: tr('Return items'),
              footer: null,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(30, 8, 30, 30),
                child: state.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : EmptyState(
                        icon: Icons.receipt_long_rounded,
                        title: tr('Sale not found'),
                        message: tr('This sale is no longer on this computer.'),
                      ),
              ),
            );
          }
          return Scaffold(
            backgroundColor: PosColors.of(context).panel,
            body: SafeArea(
              child: Column(
                children: [
                  const _Header(subtitle: null),
                  Expanded(
                    child: Center(
                      child: state.isLoading
                          ? const CircularProgressIndicator()
                          : EmptyState(
                              icon: Icons.receipt_long_rounded,
                              title: tr('Sale not found'),
                              message: tr('This sale is no longer on this phone.'),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        return _ReturnForm(
          sale: found,
          // Its returns: all the return rules look at.
          all: state.queries.returnsOf(found.id),
          service: service,
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  final String? subtitle;

  const _Header({required this.subtitle});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, AppSpacing.lg, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: tr('Back'),
            onPressed: () => context.goBack('/sales'),
            icon: Icon(AppIcons.back,
                size: 26, color: colors.textPrimary),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Return items'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppSize.pageTitle,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: colors.textSecondary),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A way to give money back, with the value stored on the return.
class _RefundMethod {
  final String value;
  final String _label;
  final IconData icon;

  const _RefundMethod(this.value, this._label, this.icon);

  String get label => tr(_label);
}

const _paidMethods = [
  _RefundMethod('Cash', 'Cash', Icons.payments_outlined),
  _RefundMethod('Mobile Money', 'Mobile money', Icons.phone_android_rounded),
  _RefundMethod('Card', 'Card', Icons.credit_card_rounded),
  _RefundMethod('Bank transfer', 'Bank', Icons.account_balance_outlined),
];

const _offDebt = _RefundMethod(
    SaleTransaction.payLater, 'Take off debt', Icons.schedule_rounded);

class _ReturnForm extends StatefulWidget {
  final SaleTransaction sale;
  final List<SaleTransaction> all;
  final SaleReturnService? service;

  const _ReturnForm({
    required this.sale,
    required this.all,
    required this.service,
  });

  @override
  State<_ReturnForm> createState() => _ReturnFormState();
}

class _ReturnFormState extends State<_ReturnForm> {
  final Map<int, double> _quantities = {};
  final _note = TextEditingController();
  ReturnReason _reason = ReturnReason.changedMind;
  bool _backInStock = true;

  /// Also give back delivery and the like.
  bool _withCharges = false;
  late String _method = _defaultMethod();
  bool _saving = false;

  SaleTransaction get _sale => widget.sale;

  @override
  void initState() {
    super.initState();
    // One line with one unit left: that's what is coming back.
    final left = SaleReturns.leftPerLine(_sale, widget.all);
    if (left.where((n) => n > 0).length == 1) {
      final i = left.indexWhere((n) => n > 0);
      if (left[i] == 1) _quantities[i] = 1;
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _set(VoidCallback change) => setState(change);

  String _defaultMethod() {
    if (_sale.isPayLater) return SaleTransaction.payLater;
    for (final m in _methods()) {
      if (m.value == _sale.paymentMethod) return m.value;
    }
    return 'Cash';
  }

  List<_RefundMethod> _methods() {
    final state = context.read<ShopBloc>().state;
    final shop = state is ShopLoaded ? state.shop : null;
    return [
      for (final m in _paidMethods)
        if (shop == null ||
            shop.accepts(m.value) ||
            m.value == _sale.paymentMethod)
          m,
      if (_sale.customerId != null) _offDebt,
    ];
  }

  /// Items coming back, counted like "items sold" (1.5 kg is one item).
  int get _units {
    var n = 0;
    _quantities.forEach((i, q) {
      if (q <= 0) return;
      final whole = q == q.roundToDouble();
      n += whole && !unitAllowsDecimals(_sale.items[i].unit) ? q.round() : 1;
    });
    return n;
  }

  double get _refund =>
      SaleReturns.refundFor(_sale, _quantities, widget.all,
          withCharges: _withCharges);

  void _setQuantity(int line, double value, double max) {
    setState(() => _quantities[line] = roundQty(value.clamp(0, max)));
  }

  Future<void> _typeQuantity(int line, double max) async {
    final item = _sale.items[line];
    final q = await showQuantitySheet(
      context,
      productName: item.productName,
      current: _quantities[line] ?? max,
      unit: item.unit,
      decimal: unitAllowsDecimals(item.unit) || item.quantity != item.quantity.roundToDouble(),
    );
    if (q != null) _setQuantity(line, q.quantity, max);
  }

  void _returnAll(List<double> left) {
    setState(() {
      for (var i = 0; i < left.length; i++) {
        _quantities[i] = left[i];
      }
    });
  }

  void _pickReason(ReturnReason r) {
    setState(() {
      _reason = r;
      _backInStock = r.resellable;
    });
  }

  String _noteText() {
    final extra = _note.text.trim();
    if (_reason == ReturnReason.other) return extra.isEmpty ? tr('Other') : extra;
    return extra.isEmpty ? _reason.label : '${_reason.label} · $extra';
  }

  SaleReturnService _service() =>
      widget.service ??
      SaleReturnService(
        sales: di.sl<SalesRepository>(),
        products: di.sl<ProductRepository>(),
      );

  Future<void> _submit() async {
    final refund = _refund;
    final units = _units;
    if (units == 0) return;
    final money = _method == SaleTransaction.payLater
        ? tr('{amount} comes off {name}\'s debt.', {
            'amount': formatTzs(refund),
            'name': _sale.customerName ?? tr('the customer'),
          })
        : tr('{amount} is given back by {method}.', {
            'amount': formatTzs(refund),
            'method': _methods().firstWhere((m) => m.value == _method).label
                .toLowerCase(),
          });
    final ok = await showConfirmSheet(
      context: context,
      title: tr('Refund {amount}?', {'amount': formatTzs(refund)}),
      message: [
        _backInStock
            ? trn(units, '{n} item goes back in stock.',
                '{n} items go back in stock.')
            : trn(units, '{n} item is written off as damaged.',
                '{n} items are written off as damaged.'),
        money,
        tr('This can\'t be undone.'),
      ].join(' '),
      actionLabel: tr('Refund'),
    );
    if (!ok || !mounted) return;

    setState(() => _saving = true);
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final salesBloc = context.read<SalesBloc>();
    final productBloc = context.read<ProductBloc?>();
    final customers = context.read<CustomersCubit?>();
    final inventory = context.read<InventoryCubit?>();
    try {
      final staff = StaffSession.instance.current;
      final record = await _service().record(
        sale: _sale,
        quantities: Map.of(_quantities),
        refundMethod: _method,
        backInStock: _backInStock,
        withCharges: _withCharges,
        note: _noteText(),
        servedById: staff?.id,
        servedByName: staff?.name,
      );
      salesBloc.add(LoadDashboardEvent());
      productBloc?.add(LoadProducts());
      customers?.load();
      inventory?.load();
      Haptics.tap();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(tr('Refund of {amount} recorded', {'amount': formatTzs(refund)})),
          backgroundColor: AppTheme.successColor,
          behavior: SnackBarBehavior.floating,
        ));
      router.pushReplacement('/sales/receipt/${record.id}', extra: record);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(e is ReturnException
              ? e.message
              : tr('Could not save '
                  'the return. Try again.')),
          backgroundColor: AppTheme.errorColor,
          behavior: SnackBarBehavior.floating,
        ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final left = SaleReturns.leftPerLine(_sale, widget.all);
    final returned = SaleReturns.returnedPerLine(_sale, widget.all);
    final anyLeft = left.any((n) => n > 0);
    final methods = _methods();
    final refund = _refund;
    final charges = SaleReturns.chargesLeft(_sale, widget.all);
    final subtitle = '#${_sale.receiptNumber} · '
        '${DateFormat('d MMM, HH:mm').format(_sale.dateTime)}';
    if (DesktopScope.of(context)) {
      return _DesktopReturn(
        form: this,
        left: left,
        returned: returned,
        methods: methods,
        refund: refund,
        charges: charges,
        subtitle: subtitle,
      );
    }

    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _Header(subtitle: subtitle),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 4, AppSpacing.lg, AppSpacing.xl),
                children: [
                  if (!anyLeft)
                    SectionCard(
                      child: EmptyState(
                        icon: Icons.assignment_return_outlined,
                        title: tr('Everything was returned'),
                        message: tr('Nothing is left to return on this sale.'),
                      ),
                    )
                  else ...[
                    SectionTitle(
                      tr('Items to return'),
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
                      actionLabel: tr('Return all'),
                      onAction: () => _returnAll(left),
                    ),
                    SectionCard(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 6),
                      child: Column(
                        children: [
                          for (var i = 0; i < _sale.items.length; i++) ...[
                            if (i > 0)
                              Divider(height: 1, color: colors.divider),
                            _LineRow(
                              key: ValueKey('return-line-$i'),
                              name: _sale.items[i].productName,
                              detail: [
                                tr('{n} sold', {'n': _sale.items[i].quantityText}),
                                if (returned[i] > 0)
                                  tr('{i} returned before', {'i': formatQty(returned[i])}),
                              ].join(' · '),
                              quantity: _quantities[i] ?? 0,
                              max: left[i],
                              onChanged: (q) => _setQuantity(i, q, left[i]),
                              onType: () => _typeQuantity(i, left[i]),
                            ),
                          ],
                        ],
                      ),
                    ),
                    SectionTitle(tr('Why is it coming back?')),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final r in ReturnReason.values)
                          ChoiceChip(
                            label: Text(r.label),
                            selected: _reason == r,
                            selectedColor: AppTheme.primaryColor,
                            labelStyle: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: _reason == r
                                  ? Colors.white
                                  : colors.textPrimary,
                            ),
                            showCheckmark: false,
                            onSelected: (_) => _pickReason(r),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('return-note'),
                      controller: _note,
                      textCapitalization: TextCapitalization.sentences,
                      maxLength: 120,
                      style: TextStyle(fontSize: 16, color: colors.textPrimary),
                      decoration: InputDecoration(
                        labelText: _reason == ReturnReason.other
                            ? tr('What happened?')
                            : tr('Note (optional)'),
                        counterText: '',
                        filled: true,
                        fillColor: colors.card,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.tile),
                          borderSide: BorderSide(color: colors.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.tile),
                          borderSide: BorderSide(color: colors.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadius.tile),
                          borderSide:
                              BorderSide(color: colors.accent, width: 1.5),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    MenuGroup(children: [
                      MenuTile(
                        icon: _backInStock
                            ? Icons.inventory_2_outlined
                            : Icons.broken_image_outlined,
                        iconColor: _backInStock ? colors.accent : colors.danger,
                        iconBackground: _backInStock
                            ? colors.accentSoft
                            : colors.dangerSoft,
                        title: tr('Put back in stock'),
                        subtitle: _backInStock
                            ? tr('The items can be sold again')
                            : tr('Written off as damaged, counted as a loss'),
                        showChevron: false,
                        onTap: () =>
                            setState(() => _backInStock = !_backInStock),
                        trailing: Switch(
                          key: const ValueKey('back-in-stock'),
                          value: _backInStock,
                          onChanged: (v) => setState(() => _backInStock = v),
                          activeThumbColor: Colors.white,
                          activeTrackColor: AppTheme.primaryColor,
                        ),
                      ),
                      if (charges.isNotEmpty)
                        MenuTile(
                          icon: Icons.local_shipping_outlined,
                          title: tr('Give back extra charges'),
                          subtitle: '${charges.map((c) => c.name).join(', ')} · '
                              '${formatTzs(SaleCharge.total(charges))}',
                          showChevron: false,
                          onTap: () =>
                              setState(() => _withCharges = !_withCharges),
                          trailing: Switch(
                            key: const ValueKey('with-charges'),
                            value: _withCharges,
                            onChanged: (v) => setState(() => _withCharges = v),
                            activeThumbColor: Colors.white,
                            activeTrackColor: AppTheme.primaryColor,
                          ),
                        ),
                    ]),
                    SectionTitle(tr('Give the money back by')),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final m in methods)
                          ChoiceChip(
                            key: ValueKey('refund-${m.value}'),
                            avatar: Icon(
                              m.icon,
                              size: 18,
                              color: _method == m.value
                                  ? Colors.white
                                  : colors.textSecondary,
                            ),
                            label: Text(m.label),
                            selected: _method == m.value,
                            selectedColor: AppTheme.primaryColor,
                            labelStyle: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: _method == m.value
                                  ? Colors.white
                                  : colors.textPrimary,
                            ),
                            showCheckmark: false,
                            onSelected: (_) =>
                                setState(() => _method = m.value),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _method == SaleTransaction.payLater
                          ? tr('Nothing is paid out; {name} will owe less.', {
                              'name': _sale.customerName ?? tr('the customer')
                            })
                          : _method == 'Cash'
                              ? tr('The cash comes out of today\'s drawer.')
                              : tr('Send the money back the same way, then '
                                  'record it here.'),
                      style: TextStyle(
                          fontSize: 13.5, color: colors.textSecondary),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: anyLeft
          ? _RefundBar(
              refund: refund,
              units: _units,
              saving: _saving,
              onRefund: _submit,
            )
          : null,
    );
  }
}

class _LineRow extends StatelessWidget {
  final String name;
  final String detail;
  final double quantity;
  final double max;
  final ValueChanged<double> onChanged;
  final VoidCallback onType;

  const _LineRow({
    super.key,
    required this.name,
    required this.detail,
    required this.quantity,
    required this.max,
    required this.onChanged,
    required this.onType,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: max == 0 ? colors.textSecondary : colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: colors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (max == 0)
            StatusTag(
              label: tr('Returned'),
              color: colors.textSecondary,
              background: colors.stepperBg,
            )
          else
            Container(
              decoration: BoxDecoration(
                color: colors.stepperBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: tr('One less'),
                    visualDensity: VisualDensity.compact,
                    onPressed:
                        quantity > 0
                            ? () => onChanged(quantity - 1 < 0 ? 0 : quantity - 1)
                            : null,
                    icon: Icon(Icons.remove_rounded,
                        size: 20,
                        color: quantity > 0
                            ? colors.textSecondary
                            : colors.textSecondary.withValues(alpha: 0.35)),
                  ),
                  InkWell(
                    onTap: onType,
                    borderRadius: BorderRadius.circular(8),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 44),
                      child: Text(
                        '${formatQty(quantity)}/${formatQty(max)}',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: quantity > 0
                              ? colors.textPrimary
                              : colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('One more'),
                    visualDensity: VisualDensity.compact,
                    onPressed:
                        quantity < max ? () => onChanged(quantity + 1) : null,
                    icon: Icon(Icons.add_rounded,
                        size: 20,
                        color: quantity < max
                            ? colors.accent
                            : colors.textSecondary.withValues(alpha: 0.35)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _RefundBar extends StatelessWidget {
  final double refund;
  final int units;
  final bool saving;
  final VoidCallback onRefund;

  const _RefundBar({
    required this.refund,
    required this.units,
    required this.saving,
    required this.onRefund,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.panel,
        border: Border(top: BorderSide(color: colors.divider)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.md),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      units == 0
                          ? tr('Choose items')
                          : trn(units, '{n} item', '{n} items'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 13, color: colors.textSecondary),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: AnimatedAmount(
                        value: refund,
                        format: formatTzs,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AppButton(
                  key: const ValueKey('refund-button'),
                  label: saving ? tr('Saving…') : tr('Refund'),
                  icon: Icons.undo_rounded,
                  style: AppButtonStyle.danger,
                  height: 56,
                  onPressed: units == 0 || saving ? null : onRefund,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
