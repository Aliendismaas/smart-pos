import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../sales/presentation/bloc/sales_bloc.dart';
import '../../../sales/presentation/widgets/payment_style.dart';
import '../../domain/customer.dart';
import '../customers_cubit.dart';
import 'contact_picker.dart';
import '../../../../core/services/phone_contacts.dart';
import '../../../../core/l10n/l10n.dart';

/// Builds [builder] with every customer's account, kept up to date with
/// customers, payments and sales.
class AccountsBuilder extends StatelessWidget {
  final Widget Function(BuildContext, Map<String, CustomerAccount>) builder;

  const AccountsBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CustomersCubit, CustomersState>(
      builder: (context, customers) => BlocBuilder<SalesBloc, SalesState>(
        builder: (context, sales) => builder(
          context,
          CustomerAccount.build(customers.customers, customers.payments,
              sales.queries.withCustomer()),
        ),
      ),
    );
  }
}

/// Red "TZS 5,000" when the customer owes money; nothing otherwise.
class OwedTag extends StatelessWidget {
  final double balance;

  const OwedTag({super.key, required this.balance});

  @override
  Widget build(BuildContext context) {
    if (balance < 0.5) return const SizedBox.shrink();
    final colors = PosColors.of(context);
    return StatusTag(
      label: formatTzs(balance),
      color: colors.danger,
      background: colors.dangerSoft,
    );
  }
}

class _FieldBorder {
  static OutlineInputBorder of(BuildContext context) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
        borderSide: BorderSide(color: PosColors.of(context).border, width: 1.5),
      );
}

InputDecoration _decoration(BuildContext context, String label,
    {String? hint, String? prefix}) {
  final colors = PosColors.of(context);
  final border = _FieldBorder.of(context);
  return InputDecoration(
    labelText: label,
    hintText: hint,
    prefixText: prefix,
    prefixStyle: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      color: colors.textSecondary,
    ),
    border: border,
    enabledBorder: border,
    focusedBorder: border.copyWith(
      borderSide: BorderSide(color: colors.accent, width: 1.5),
    ),
  );
}

// ── Picker ──

/// Lets the cashier pick a customer (or add a new one). Returns the
/// chosen customer, or null when closed.
Future<Customer?> showCustomerPicker(BuildContext context,
    {Customer? selected}) {
  return showAppSheet<Customer>(
    context: context,
    title: tr('Select customer'),
    builder: (_) => _PickerBody(selected: selected),
  );
}

class _PickerBody extends StatefulWidget {
  final Customer? selected;

  const _PickerBody({this.selected});

  @override
  State<_PickerBody> createState() => _PickerBodyState();
}

class _PickerBodyState extends State<_PickerBody> {
  String _query = '';

  Future<void> _addNew() async {
    final navigator = Navigator.of(context);
    final created = await showCustomerForm(context, initialName: _query);
    if (created != null && mounted) navigator.pop(created);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final q = _query.trim().toLowerCase();
    final digits = q.replaceAll(RegExp(r'\D'), '');
    return AccountsBuilder(builder: (context, accounts) {
      final all = accounts.values.toList()
        ..sort((a, b) {
          // People who owe money first: they're the ones asked about.
          final owe = (b.balance > 0.5 ? 1 : 0) - (a.balance > 0.5 ? 1 : 0);
          if (owe != 0) return owe;
          return a.customer.name
              .toLowerCase()
              .compareTo(b.customer.name.toLowerCase());
        });
      final shown = all.where((a) {
        if (q.isEmpty) return true;
        if (a.customer.name.toLowerCase().contains(q)) return true;
        final phone = a.customer.phone.replaceAll(RegExp(r'\D'), '');
        return digits.isNotEmpty && phone.contains(digits);
      }).toList();

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: AppSearchField(
              hint: tr('Search name or phone'),
              onCard: true,
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: AppButton(
              label: tr('New customer'),
              icon: Icons.person_add_alt_1_rounded,
              style: AppButtonStyle.tonal,
              height: 48,
              onPressed: _addNew,
            ),
          ),
          Flexible(
            child: shown.isEmpty
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                    child: Text(
                      all.isEmpty
                          ? tr('No customers yet. Add one to sell on credit.')
                          : tr('No customer matches "{query}".', {'query': _query.trim()}),
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontSize: 14, color: colors.textSecondary),
                    ),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                    itemCount: shown.length,
                    itemBuilder: (context, i) {
                      final a = shown[i];
                      return CustomerRow(
                        account: a,
                        selected: a.customer.id == widget.selected?.id,
                        onTap: () => Navigator.of(context).pop(a.customer),
                      );
                    },
                  ),
          ),
        ],
      );
    });
  }
}

/// Avatar, name, phone and what they owe.
class CustomerRow extends StatelessWidget {
  final CustomerAccount account;
  final bool selected;
  final VoidCallback onTap;

  const CustomerRow({
    super.key,
    required this.account,
    required this.onTap,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final c = account.customer;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.tile),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            LetterAvatar(text: c.name),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  if (c.phone.isNotEmpty)
                    Text(
                      c.phone,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 13, color: colors.textSecondary),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Flexible(child: OwedTag(balance: account.balance)),
            if (selected) ...[
              const SizedBox(width: 8),
              Icon(Icons.check_circle_rounded, color: colors.accent),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Add / edit ──

/// Adds a customer, or edits [existing]. Returns the saved customer.
///
/// A new one can come from the phone's contacts. With [onManyAdded],
/// several can be chosen at once; it gets how many were added, and null is
/// returned when that's more than one.
Future<Customer?> showCustomerForm(BuildContext context,
    {Customer? existing,
    String initialName = '',
    ValueChanged<int>? onManyAdded}) {
  return showAppSheet<Customer>(
    context: context,
    title: existing == null ? tr('New customer') : tr('Edit customer'),
    builder: (_) => _CustomerForm(
      existing: existing,
      initialName: initialName.trim(),
      onManyAdded: onManyAdded,
    ),
  );
}

class _CustomerForm extends StatefulWidget {
  final Customer? existing;
  final String initialName;
  final ValueChanged<int>? onManyAdded;

  const _CustomerForm(
      {this.existing, this.initialName = '', this.onManyAdded});

  @override
  State<_CustomerForm> createState() => _CustomerFormState();
}

class _CustomerFormState extends State<_CustomerForm> {
  late final _name =
      TextEditingController(text: widget.existing?.name ?? widget.initialName);
  late final _phone = TextEditingController(text: widget.existing?.phone);
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _fromContacts() async {
    FocusScope.of(context).unfocus();
    final many = widget.onManyAdded != null;
    final picked = await showContactPicker(context, many: many);
    if (picked == null || picked.isEmpty || !mounted || _saving) return;
    final cubit = context.read<CustomersCubit>();
    final navigator = Navigator.of(context);
    if (many) {
      setState(() => _saving = true);
      final added = await cubit
          .addAll([for (final c in picked) (name: c.name, phone: c.phone)]);
      navigator.pop(added.length == 1 ? added.single : null);
      if (added.length > 1) widget.onManyAdded!(added.length);
      return;
    }
    final contact = picked.single;
    final known = cubit.state.customers
        .where((c) =>
            c.phone.isNotEmpty &&
            PhoneContact.keyOf(c.phone) == contact.numberKey)
        .firstOrNull;
    if (known != null) {
      navigator.pop(known);
      return;
    }
    // Filled in, so a name like "Juma Fundi 2" can still be changed.
    setState(() {
      _name.text = contact.name;
      _phone.text = contact.phone;
    });
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || _saving) return;
    setState(() => _saving = true);
    final cubit = context.read<CustomersCubit>();
    final navigator = Navigator.of(context);
    final existing = widget.existing;
    final Customer saved;
    if (existing == null) {
      saved = await cubit.add(name, phone: _phone.text);
    } else {
      saved = existing.copyWith(name: name, phone: _phone.text);
      await cubit.update(saved);
    }
    navigator.pop(saved);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final style = TextStyle(fontSize: 16, color: colors.textPrimary);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.existing == null && PhoneContacts.available) ...[
            AppButton(
              key: const ValueKey('from-contacts'),
              label: tr('Choose from contacts'),
              icon: Icons.contacts_outlined,
              style: AppButtonStyle.tonal,
              height: 48,
              onPressed: _saving ? null : _fromContacts,
            ),
            const SizedBox(height: 14),
          ],
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            style: style,
            decoration: _decoration(context, tr('Name'), hint: tr('e.g. Mama Asha')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.done,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')),
            ],
            onSubmitted: (_) => _save(),
            style: style,
            decoration: _decoration(context, tr('Phone (optional)'),
                hint: 'e.g. 0712 345 678'),
          ),
          const SizedBox(height: 16),
          AppButton(
            label: widget.existing == null ? tr('Add customer') : tr('Save changes'),
            icon: Icons.check_rounded,
            onPressed: _name.text.trim().isEmpty || _saving ? null : _save,
          ),
        ],
      ),
    );
  }
}

// ── Record payment ──

const _paymentMethods = [
  ('Cash', 'Cash'),
  ('Mobile Money', 'Mobile money'),
  ('Card', 'Card'),
  ('Bank transfer', 'Bank'),
];

/// Records money a customer paid towards what they owe.
Future<DebtPayment?> showRecordPaymentSheet(
    BuildContext context, CustomerAccount account,
    {DateTime? now}) {
  return showAppSheet<DebtPayment>(
    context: context,
    title: tr('Record payment'),
    subtitle: account.balance > 0.5
        // Non-breaking space keeps "TZS 10,000" on one line.
        ? tr('{name} owes '
            '{amount}', {'name': account.customer.name, 'amount': formatTzs(account.balance).replaceAll(' ', '\u00A0')})
        : account.customer.name,
    builder: (_) => _PaymentBody(account: account, now: now),
  );
}

class _PaymentBody extends StatefulWidget {
  final CustomerAccount account;
  final DateTime? now;

  const _PaymentBody({required this.account, this.now});

  @override
  State<_PaymentBody> createState() => _PaymentBodyState();
}

class _PaymentBodyState extends State<_PaymentBody> {
  late final _amount = TextEditingController(
      text: widget.account.balance > 0.5
          ? formatAmount(widget.account.balance)
          : '');
  final _note = TextEditingController();
  String _method = 'Cash';
  bool _saving = false;

  double? get _value {
    final clean = _amount.text.replaceAll(',', '').trim();
    return clean.isEmpty ? null : double.tryParse(clean);
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = _value;
    if (value == null || value <= 0 || _saving) return;
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final payment = await context.read<CustomersCubit>().recordPayment(
          customerId: widget.account.customer.id,
          amount: value,
          method: _method,
          note: _note.text,
          time: widget.now,
        );
    navigator.pop(payment);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final balance = widget.account.balance;
    final value = _value ?? 0;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            onChanged: (_) => setState(() {}),
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
            decoration:
                _decoration(context, tr('Amount paid'), hint: '0', prefix: 'TZS  '),
          ),
          if (balance > 0.5 && value > balance + 0.5)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                tr('That\'s more than they owe. The extra is kept as credit.'),
                style: TextStyle(fontSize: 13, color: colors.warning),
              ),
            ),
          const SizedBox(height: 14),
          Text(
            tr('Paid with'),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (value, label) in _paymentMethods)
                _MethodChip(
                  method: value,
                  label: tr(label),
                  selected: _method == value,
                  onTap: () => setState(() => _method = value),
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(fontSize: 16, color: colors.textPrimary),
            decoration: _decoration(context, tr('Note (optional)')),
          ),
          const SizedBox(height: 16),
          AppButton(
            label: tr('Record payment'),
            icon: Icons.check_rounded,
            onPressed: value > 0 && !_saving ? _save : null,
          ),
        ],
      ),
    );
  }
}

class _MethodChip extends StatelessWidget {
  final String method;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _MethodChip({
    required this.method,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final style = PaymentStyle.of(context, method);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppTheme.primaryColor : colors.card,
        shape: StadiumBorder(
          side: selected
              ? BorderSide.none
              : BorderSide(color: colors.border, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(style.icon,
                    size: 18, color: selected ? Colors.white : style.color),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : colors.textPrimary,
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
