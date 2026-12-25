import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/go_back.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../billing/presentation/bloc/billing_bloc.dart';
import '../../customers/presentation/customers_cubit.dart';
import '../../customers/presentation/widgets/customer_sheets.dart';
import '../../product/presentation/bloc/product_bloc.dart';
import '../../sales/presentation/bloc/sales_bloc.dart';
import '../../shop/presentation/bloc/shop_bloc.dart';
import '../../staff/staff.dart';
import '../data/invoice_service.dart';
import '../domain/invoice.dart';
import 'invoice_sheets.dart';
import 'invoices_cubit.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/utils/qty.dart';
import '../../desktop/desktop_frame.dart';
import '../../customers/domain/customer.dart';
import '../../desktop/customer_dialogs.dart';
import '../../desktop/desktop_sidebar.dart';
import '../../product/domain/entities/product.dart';
import '../../shop/domain/entities/shop.dart';
import 'invoice_paper.dart';

part 'invoice_editor_desktop.dart';

/// Opens the editor with a new blank invoice (or estimate).
void openNewInvoice(BuildContext context,
    [InvoiceKind kind = InvoiceKind.invoice]) {
  final draft = context.read<InvoicesCubit>().newDraft(kind);
  context.push('/invoices/new', extra: InvoiceEditorArgs(draft));
}

/// What the editor opens with.
class InvoiceEditorArgs {
  /// A new invoice or estimate, an estimate to change, an estimate to turn
  /// into an invoice ([convert]) or a saved invoice ([detailsOnly]).
  final Invoice draft;

  /// The draft came from the cart; the cart is emptied once saved.
  final bool fromCart;

  /// Turn the estimate in [draft] into an invoice.
  final bool convert;

  /// An invoice already saved: only the date, bill-to address, notes and
  /// look can change, since the sale is already recorded.
  final bool detailsOnly;

  const InvoiceEditorArgs(
    this.draft, {
    this.fromCart = false,
    this.convert = false,
    this.detailsOnly = false,
  });
}

/// Writes an invoice or estimate: who it is for, the items, discount,
/// how it was paid, notes and the PDF look.
class InvoiceEditorPage extends StatefulWidget
    implements DesktopLayout {
  final InvoiceEditorArgs args;

  const InvoiceEditorPage({super.key, required this.args});

  @override
  State<InvoiceEditorPage> createState() => _InvoiceEditorPageState();
}

class _InvoiceEditorPageState extends State<InvoiceEditorPage> {
  late Invoice _draft = widget.args.draft;
  InvoicePaidAs _paidAs = InvoicePaidAs.unpaid;
  String _method = 'Cash';
  double _amountPaid = 0;
  bool _saving = false;

  InvoiceEditorArgs get _args => widget.args;

  /// What is being written, as the customer will see it.
  bool get _asEstimate => _draft.isEstimate && !_args.convert;
  bool get _locked => _args.detailsOnly;
  bool get _isNew =>
      _args.convert ||
      context.read<InvoicesCubit>().state.byId(_draft.id) == null;

  String get _number => _args.convert
      ? context.read<InvoicesCubit>().nextNumber(InvoiceKind.invoice)
      : _draft.number;

  @override
  void initState() {
    super.initState();
    // Without a customer an invoice can't go on account.
    if (_draft.customerId == null) _paidAs = InvoicePaidAs.paid;
  }

  /// For the computer layout, which lives in another part of this file.
  void _update(VoidCallback change) => setState(change);

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: error ? AppTheme.errorColor : AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  void _set(Invoice next) => setState(() => _draft = next);

  Future<void> _pickDate({required bool due}) async {
    final current = due ? _draft.dueDate ?? _draft.date : _draft.date;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    if (due) {
      _set(_draft.copyWith(dueDate: picked));
    } else {
      final shift = _draft.dueDate?.difference(_draft.date);
      _set(_draft.copyWith(
        date: picked,
        dueDate: shift == null ? null : picked.add(shift),
      ));
    }
  }

  Future<void> _pickCustomer() async {
    final customers = context.read<CustomersCubit?>();
    customers?.load();
    // A computer gets a window with a search box; a phone, a sheet.
    final Customer? picked;
    String? address;
    if (DesktopScope.of(context)) {
      final result = await showDesktopCustomerPicker(context,
          selected: _draft.customerId == null
              ? null
              : customers?.state.customers
                  .where((c) => c.id == _draft.customerId)
                  .firstOrNull);
      picked = result?.customer;
      address = result?.address;
    } else {
      picked = await showCustomerPicker(context);
    }
    if (picked == null) return;
    _set(_draft.copyWith(customer: picked));
    if (address != null) _set(_draft.copyWith(billToAddress: address));
    if (_paidAs == InvoicePaidAs.paid && !_asEstimate && _isNew) {
      setState(() => _paidAs = InvoicePaidAs.unpaid);
    }
  }

  Future<void> _editAddress() async {
    final text = await showTextPromptSheet(
      context: context,
      title: tr('Address'),
      subtitle: tr('Printed under the customer\'s name'),
      hint: tr('e.g. Plot 12, Kariakoo, Dar es Salaam'),
      actionLabel: tr('Done'),
    );
    if (text != null) _set(_draft.copyWith(billToAddress: text.trim()));
  }

  Future<void> _addProduct() async {
    final product = await showInvoiceProductPicker(context);
    if (product == null) return;
    _addProductLine(product);
  }

  /// One more of [product]: a new line, or one more on its line.
  void _addProductLine(Product product) {
    final lines = [..._draft.lines];
    final i = lines.indexWhere((l) => l.productId == product.id);
    if (i >= 0) {
      lines[i] = lines[i].copyWith(quantity: lines[i].quantity + 1);
    } else {
      lines.add(InvoiceLine(
        productId: product.id,
        name: product.name,
        unit: product.unit,
        price: product.price,
        quantity: 1,
        costPrice: product.costPrice,
      ));
    }
    _set(_draft.copyWith(lines: lines));
  }

  Future<void> _addCustom() async {
    final edit = await showInvoiceLineSheet(context);
    final line = edit?.line;
    if (line != null) _set(_draft.copyWith(lines: [..._draft.lines, line]));
  }

  Future<void> _editLine(int index) async {
    final edit = await showInvoiceLineSheet(context, line: _draft.lines[index]);
    if (edit == null) return;
    final lines = [..._draft.lines];
    if (edit.remove) {
      lines.removeAt(index);
    } else if (edit.line != null) {
      lines[index] = edit.line!;
    }
    _set(_draft.copyWith(lines: lines));
  }

  Future<void> _editDiscount() async {
    final value = await showAmountSheet(
      context,
      title: tr('Discount'),
      subtitle: tr('Taken off the subtotal of {amount}', {'amount': formatTzs(_draft.subtotal)}),
      current: _draft.discount,
      max: _draft.subtotal,
    );
    if (value != null) _set(_draft.copyWith(discount: value));
  }

  Future<void> _editAmountPaid() async {
    final value = await showAmountSheet(
      context,
      title: tr('Paid now'),
      subtitle: tr('The rest goes on {customerName}\'s account', {'customerName': _draft.customerName}),
      current: _amountPaid,
      max: _draft.total,
    );
    if (value != null) setState(() => _amountPaid = value);
  }

  Future<void> _editNotes() async {
    final result = await showNotesSheet(context, current: _draft.notes);
    if (result == null) return;
    if (result.keep) await InvoiceDefaults.saveTerms(result.notes);
    _set(_draft.copyWith(notes: result.notes));
  }

  Future<void> _editLook() async {
    final result = await showTemplateSheet(context,
        template: _draft.template, color: _draft.color);
    if (result == null) return;
    await InvoiceDefaults.saveLook(result.template, result.color);
    _set(_draft.copyWith(template: result.template, color: result.color));
  }

  void _preview() {
    context.push('/invoices/preview',
        extra: _draft.copyWith(
          kind: _args.convert ? InvoiceKind.invoice : null,
          number: _number,
        ));
  }

  String? _problem() {
    if (_draft.lines.isEmpty) return tr('Add at least one item.');
    if (_asEstimate || _locked) return null;
    if (_paidAs != InvoicePaidAs.paid && _draft.customerId == null) {
      return tr('Choose who it is for, so it can go on their account.');
    }
    if (_paidAs == InvoicePaidAs.partly &&
        (_amountPaid <= 0 || _amountPaid >= _draft.total)) {
      return tr('Enter what was paid now (less than the total).');
    }
    return null;
  }

  Future<void> _save() async {
    final problem = _problem();
    if (problem != null) {
      _snack(problem, error: true);
      return;
    }
    setState(() => _saving = true);
    final cubit = context.read<InvoicesCubit>();
    final router = GoRouter.of(context);
    final billing = context.read<BillingBloc?>();
    final sales = context.read<SalesBloc?>();
    final products = context.read<ProductBloc?>();
    final customers = context.read<CustomersCubit?>();
    try {
      final Invoice saved;
      if (_locked) {
        saved = await cubit.updateDetails(_draft);
      } else if (_asEstimate) {
        saved = await cubit.saveEstimate(_draft);
      } else {
        final staff = StaffSession.instance.current;
        saved = await cubit.issue(
          _draft,
          paidAs: _paidAs,
          method: _method,
          amountPaid: _amountPaid,
          servedById: staff?.id,
          servedByName: staff?.name,
        );
        sales?.add(LoadDashboardEvent());
        products?.add(LoadProducts());
        customers?.load();
      }
      if (_args.fromCart) billing?.add(ClearCartEvent());
      if (!mounted) return;
      _snack(tr('{label} {number} saved', {'label': saved.kind.label, 'number': saved.number}));
      if (_locked || (!_isNew && _asEstimate)) {
        router.pop();
      } else {
        router.pushReplacement('/invoices/${saved.id}');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack(e is InvoiceException ? e.message : tr('Could not save. Try again.'),
          error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final kindLabel = _asEstimate ? tr('Estimate') : tr('Invoice');
    final shopState = context.watch<ShopBloc>().state;
    final shop = shopState is ShopLoaded ? shopState.shop : null;
    final dateFormat = DateFormat('d MMM y');
    final due = _draft.dueDate;
    final hasCustomer = _draft.customerId != null;
    final total = _draft.total;

    // A computer writes it beside a live page.
    if (DesktopScope.of(context)) {
      return _DesktopEditor(editor: this, shop: shop ?? const Shop());
    }

    final title = _locked
        ? tr('Edit details')
        : _args.convert
            ? tr('Turn into invoice')
            : _isNew
                ? (_asEstimate ? tr('New estimate') : tr('New invoice'))
                : tr('Edit estimate');

    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, AppSpacing.lg, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr('Back'),
                    onPressed: () => context.goBack('/invoices'),
                    icon: Icon(AppIcons.back,
                        size: 26, color: colors.textPrimary),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppSize.pageTitle,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 4, AppSpacing.lg, AppSpacing.xl),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _number,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                            StatusTag(
                              label: kindLabel,
                              color: colors.accent,
                              background: colors.accentSoft,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            dateFormat.format(_draft.date),
                            if (due != null)
                              '${_asEstimate ? tr('Valid until') : tr('Due by')} '
                                  '${dateFormat.format(due)}',
                          ].join(' · '),
                          style: TextStyle(
                              fontSize: 14, color: colors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  MenuGroup(children: [
                    if (!_locked)
                      MenuTile(
                        icon: Icons.event_outlined,
                        title: tr('Date'),
                        value: dateFormat.format(_draft.date),
                        onTap: () => _pickDate(due: false),
                      ),
                    MenuTile(
                      icon: Icons.event_available_outlined,
                      title: _asEstimate ? tr('Valid until') : tr('Due by'),
                      value: due == null ? tr('No date') : dateFormat.format(due),
                      onTap: () => _pickDate(due: true),
                      trailing: due == null
                          ? null
                          : IconButton(
                              tooltip: tr('No date'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () =>
                                  _set(_draft.copyWith(clearDueDate: true)),
                              icon: Icon(Icons.close_rounded,
                                  size: 20, color: colors.textSecondary),
                            ),
                    ),
                    MenuTile(
                      icon: Icons.palette_outlined,
                      title: tr('Look'),
                      onTap: _editLook,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _draft.template.label,
                            style: TextStyle(
                                fontSize: 14, color: colors.textSecondary),
                          ),
                          const SizedBox(width: 8),
                          CircleAvatar(
                              radius: 9, backgroundColor: Color(_draft.color)),
                          const SizedBox(width: 4),
                          Icon(Icons.chevron_right_rounded,
                              color: colors.textSecondary),
                        ],
                      ),
                    ),
                  ]),
                  SectionTitle(tr('Bill from and to')),
                  MenuGroup(children: [
                    MenuTile(
                      icon: Icons.storefront_outlined,
                      title: shop == null || shop.name.trim().isEmpty
                          ? tr('Your shop')
                          : shop.name,
                      subtitle: shop == null || shop.phoneNumber.isEmpty
                          ? tr('Add your shop details')
                          : shop.phoneNumber,
                      showChevron:
                          StaffSession.instance.can(Permission.manageShop),
                      onTap: StaffSession.instance.can(Permission.manageShop)
                          ? () => context.push('/shop')
                          : null,
                    ),
                    MenuTile(
                      key: const ValueKey('bill-to'),
                      icon: Icons.person_outline_rounded,
                      iconColor: hasCustomer ? colors.accent : colors.warning,
                      iconBackground:
                          hasCustomer ? colors.accentSoft : colors.warningSoft,
                      title: hasCustomer ? _draft.customerName : tr('Bill to'),
                      subtitle: hasCustomer
                          ? (_draft.customerPhone.isEmpty
                              ? tr('Customer')
                              : _draft.customerPhone)
                          : tr('Choose a customer'),
                      showChevron: !_locked,
                      onTap: _locked ? null : _pickCustomer,
                    ),
                    if (hasCustomer || _draft.billToAddress.isNotEmpty)
                      MenuTile(
                        icon: Icons.location_on_outlined,
                        title: tr('Address'),
                        subtitle: _draft.billToAddress.isEmpty
                            ? tr('Optional')
                            : _draft.billToAddress,
                        onTap: _editAddress,
                      ),
                  ]),
                  SectionTitle(
                    tr('Items'),
                    actionLabel: _locked ? null : tr('Custom item'),
                    onAction: _locked ? null : _addCustom,
                  ),
                  SectionCard(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < _draft.lines.length; i++) ...[
                          if (i > 0) Divider(height: 1, color: colors.divider),
                          _LineRow(
                            line: _draft.lines[i],
                            onTap: _locked ? null : () => _editLine(i),
                          ),
                        ],
                        if (_draft.lines.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Text(
                              tr('No items yet.'),
                              style: TextStyle(color: colors.textSecondary),
                            ),
                          ),
                        if (!_locked) ...[
                          const SizedBox(height: 6),
                          AppButton(
                            key: const ValueKey('add-product'),
                            label: tr('Add product'),
                            icon: Icons.add_rounded,
                            style: AppButtonStyle.tonal,
                            height: 44,
                            onPressed: _addProduct,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  SectionCard(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Column(
                      children: [
                        _SumRow(tr('Subtotal'), formatTzs(_draft.subtotal)),
                        InkWell(
                          onTap: _locked ? null : _editDiscount,
                          child: _SumRow(
                            _locked ? tr('Discount') : tr('Discount  ›'),
                            _draft.discount > 0
                                ? '− ${formatTzs(_draft.discount)}'
                                : _locked
                                    ? '—'
                                    : tr('Add'),
                            color: colors.warning,
                          ),
                        ),
                        Divider(height: 16, color: colors.divider),
                        _SumRow(tr('Total'), formatTzs(total), strong: true),
                      ],
                    ),
                  ),
                  if (!_asEstimate && !_locked) ...[
                    SectionTitle(tr('Mark as')),
                    PillToggle<InvoicePaidAs>(
                      options: [
                        PillOption(InvoicePaidAs.unpaid, tr('Unpaid')),
                        PillOption(InvoicePaidAs.partly, tr('Part paid')),
                        PillOption(InvoicePaidAs.paid, tr('Paid')),
                      ],
                      value: _paidAs,
                      onChanged: (v) => setState(() => _paidAs = v),
                    ),
                    const SizedBox(height: 12),
                    if (_paidAs == InvoicePaidAs.partly) ...[
                      MenuGroup(children: [
                        MenuTile(
                          key: const ValueKey('paid-now'),
                          icon: Icons.payments_outlined,
                          title: tr('Paid now'),
                          value: _amountPaid > 0
                              ? formatTzs(_amountPaid)
                              : tr('Enter amount'),
                          onTap: _editAmountPaid,
                        ),
                      ]),
                      const SizedBox(height: 12),
                    ],
                    if (_paidAs != InvoicePaidAs.unpaid) ...[
                      PayMethodChips(
                        selected: _method,
                        onChanged: (m) => setState(() => _method = m),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Text(
                      switch (_paidAs) {
                        InvoicePaidAs.unpaid => hasCustomer
                            ? tr('{amount} goes on '
                                '{customerName}\'s account until paid.', {'amount': formatTzs(total), 'customerName': _draft.customerName})
                            : tr('Choose who the invoice is for first.'),
                        InvoicePaidAs.partly => hasCustomer
                            ? tr('The rest, {amount}, '
                                'goes on {customerName}\'s account.', {'amount': formatTzs((total - _amountPaid).clamp(0, total).toDouble()), 'customerName': _draft.customerName})
                            : tr('Choose who the invoice is for first.'),
                        InvoicePaidAs.paid =>
                          tr('Recorded as a sale paid in full.'),
                      },
                      style: TextStyle(
                          fontSize: 13.5, color: colors.textSecondary),
                    ),
                  ],
                  if (_asEstimate)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        tr('An estimate sells nothing and leaves stock as it '
                        'is. Turn it into an invoice when the customer '
                        'agrees.'),
                        style: TextStyle(
                            fontSize: 13.5, color: colors.textSecondary),
                      ),
                    ),
                  const SizedBox(height: AppSpacing.md),
                  MenuGroup(children: [
                    MenuTile(
                      icon: Icons.notes_rounded,
                      title: tr('Terms or notes'),
                      subtitle:
                          _draft.notes.isEmpty ? tr('Optional') : _draft.notes,
                      onTap: _editNotes,
                    ),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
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
                  child: AppButton(
                    key: const ValueKey('preview'),
                    label: tr('Preview'),
                    icon: Icons.visibility_outlined,
                    style: AppButtonStyle.secondary,
                    height: 56,
                    onPressed: _draft.lines.isEmpty ? null : _preview,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppButton(
                    key: const ValueKey('save-invoice'),
                    label: _saving ? tr('Saving…') : tr('Save'),
                    icon: Icons.check_rounded,
                    height: 56,
                    onPressed: _saving ? null : _save,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  final InvoiceLine line;
  final VoidCallback? onTap;

  const _LineRow({required this.line, this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${qtyWithUnit(line.quantity, line.unit)} × ${formatTzs(line.price)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 130),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  formatTzs(line.total),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ),
            if (onTap != null)
              Icon(Icons.chevron_right_rounded, color: colors.textSecondary),
          ],
        ),
      ),
    );
  }
}

class _SumRow extends StatelessWidget {
  final String label;
  final String value;
  final bool strong;
  final Color? color;

  const _SumRow(this.label, this.value, {this.strong = false, this.color});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: strong ? 17 : 14.5,
              fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
              color:
                  strong ? colors.textPrimary : color ?? colors.textSecondary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  fontSize: strong ? 19 : 15,
                  fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
                  color:
                      strong ? colors.textPrimary : color ?? colors.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
