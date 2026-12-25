import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/l10n/l10n.dart';
import '../../core/services/phone_contacts.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_icons.dart';
import '../customers/domain/customer.dart';
import '../customers/presentation/customers_cubit.dart';
import '../customers/presentation/widgets/customer_sheets.dart';

/// Who a bill or invoice is for, chosen on a computer: a search box, a
/// "New customer" button and the customers below. [address] is set when
/// the customer was just added with a billing address.
typedef PickedCustomer = ({Customer customer, String? address});

Future<PickedCustomer?> showDesktopCustomerPicker(BuildContext context,
    {Customer? selected, String title = 'Bill to', bool withAddress = true}) {
  context.read<CustomersCubit?>()?.load();
  return showDialog<PickedCustomer>(
    context: context,
    builder: (_) => _PickerDialog(
        selected: selected, title: tr(title), withAddress: withAddress),
  );
}

/// Adds a customer from a computer. [initialName] may be a phone number,
/// typed in the search box; it then goes in the phone field.
Future<PickedCustomer?> showDesktopCustomerForm(BuildContext context,
    {String initialName = '', bool withAddress = true}) {
  return showDialog<PickedCustomer>(
    context: context,
    builder: (_) =>
        _CustomerDialog(initial: initialName.trim(), withAddress: withAddress),
  );
}

/// A desktop dialog's frame: title, close button, then [child].
class _Frame extends StatelessWidget {
  final String title;
  final double width;
  final Widget child;

  const _Frame({required this.title, required this.width, required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Dialog(
      backgroundColor: colors.card,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(32),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(30, 22, 22, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('dialog-close'),
                    tooltip: tr('Close'),
                    style: IconButton.styleFrom(
                        backgroundColor: colors.stepperBg),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(AppIcons.close,
                        size: 19, color: colors.textPrimary),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

InputDecoration _boxDecoration(PosColors colors,
    {String? hint, Widget? prefix}) {
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c, width: w),
      );
  return InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(color: colors.textMuted),
    isDense: true,
    filled: true,
    fillColor: colors.card,
    prefixIcon: prefix,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
    border: border(colors.border),
    enabledBorder: border(colors.border),
    focusedBorder: border(colors.accent, 1.6),
  );
}

class _PickerDialog extends StatefulWidget {
  final Customer? selected;
  final String title;
  final bool withAddress;

  const _PickerDialog(
      {this.selected, required this.title, required this.withAddress});

  @override
  State<_PickerDialog> createState() => _PickerDialogState();
}

class _PickerDialogState extends State<_PickerDialog> {
  String _query = '';

  Future<void> _addNew() async {
    final navigator = Navigator.of(context);
    final created = await showDesktopCustomerForm(context,
        initialName: _query, withAddress: widget.withAddress);
    if (created != null && mounted) navigator.pop(created);
  }

  void _pick(Customer customer) =>
      Navigator.of(context).pop((customer: customer, address: null));

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final q = _query.trim().toLowerCase();
    final digits = q.replaceAll(RegExp(r'\D'), '');
    return _Frame(
      title: widget.title,
      width: 720,
      child: AccountsBuilder(builder: (context, accounts) {
        final all = accounts.values.toList()
          ..sort((a, b) => a.customer.name
              .toLowerCase()
              .compareTo(b.customer.name.toLowerCase()));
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
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('customer-search'),
                    autofocus: true,
                    onChanged: (v) => setState(() => _query = v),
                    // Enter: the only match, or a new customer.
                    onSubmitted: (_) {
                      if (shown.length == 1) {
                        _pick(shown.single.customer);
                      } else if (shown.isEmpty) {
                        _addNew();
                      }
                    },
                    style: TextStyle(fontSize: 16, color: colors.textPrimary),
                    decoration:
                        _boxDecoration(colors, hint: tr('Name or phone')),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  height: 54,
                  child: OutlinedButton.icon(
                    key: const ValueKey('customer-new'),
                    onPressed: _addNew,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: colors.textPrimary,
                      side: BorderSide(color: colors.border),
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(AppIcons.add, size: 19),
                    label: Text(tr('New customer'),
                        style: const TextStyle(
                            fontSize: 15.5, fontWeight: FontWeight.w600)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Flexible(
              child: shown.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        all.isEmpty
                            ? tr('No customers yet. Add one to sell on credit.')
                            : tr('No customer matches "{query}".',
                                {'query': _query.trim()}),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 14.5, color: colors.textSecondary),
                      ),
                    )
                  : ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 420),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: shown.length,
                        itemBuilder: (context, i) {
                          final a = shown[i];
                          return CustomerRow(
                            key: ValueKey('customer-${a.customer.id}'),
                            account: a,
                            selected:
                                a.customer.id == widget.selected?.id,
                            onTap: () => _pick(a.customer),
                          );
                        },
                      ),
                    ),
            ),
          ],
        );
      }),
    );
  }
}

class _CustomerDialog extends StatefulWidget {
  final String initial;
  final bool withAddress;

  const _CustomerDialog({required this.initial, required this.withAddress});

  @override
  State<_CustomerDialog> createState() => _CustomerDialogState();
}

class _CustomerDialogState extends State<_CustomerDialog> {
  late final bool _typedPhone =
      RegExp(r'^[0-9+ ]{4,}$').hasMatch(widget.initial);
  late final _name =
      TextEditingController(text: _typedPhone ? '' : widget.initial);
  late final _phone =
      TextEditingController(text: _typedPhone ? widget.initial : '');
  final _address = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || _saving) return;
    setState(() => _saving = true);
    final cubit = context.read<CustomersCubit>();
    final navigator = Navigator.of(context);
    final phone = _phone.text.trim();
    // Someone already saved with this number is the same customer.
    final known = phone.isEmpty
        ? null
        : cubit.state.customers
            .where((c) =>
                c.phone.isNotEmpty &&
                PhoneContact.keyOf(c.phone) == PhoneContact.keyOf(phone))
            .firstOrNull;
    final customer = known ?? await cubit.add(name, phone: phone);
    final address = _address.text.trim();
    navigator.pop((customer: customer, address: address.isEmpty ? null : address));
  }

  Widget _label(PosColors colors, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: colors.textSecondary)),
      );

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final style = TextStyle(fontSize: 16, color: colors.textPrimary);
    final ready = _name.text.trim().isNotEmpty && !_saving;
    return _Frame(
      title: tr('New customer'),
      width: 760,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _label(colors, tr('Name')),
                      TextField(
                        key: const ValueKey('customer-name'),
                        controller: _name,
                        autofocus: !_typedPhone,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => setState(() {}),
                        style: style,
                        decoration:
                            _boxDecoration(colors, hint: tr('e.g. Mama Asha')),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _label(colors, tr('Phone')),
                      TextField(
                        key: const ValueKey('customer-phone'),
                        controller: _phone,
                        autofocus: _typedPhone,
                        keyboardType: TextInputType.phone,
                        textInputAction: widget.withAddress
                            ? TextInputAction.next
                            : TextInputAction.done,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')),
                        ],
                        onSubmitted: widget.withAddress ? null : (_) => _save(),
                        style: style,
                        decoration:
                            _boxDecoration(colors, hint: tr('Optional')),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (widget.withAddress) ...[
              const SizedBox(height: 18),
              _label(colors, tr('Billing address')),
              TextField(
                key: const ValueKey('customer-address'),
                controller: _address,
                textCapitalization: TextCapitalization.sentences,
                minLines: 1,
                maxLines: 3,
                onSubmitted: (_) => _save(),
                style: style,
                decoration: _boxDecoration(colors,
                    hint: tr('e.g. Plot 12, Kariakoo, Dar es Salaam')),
              ),
              const SizedBox(height: 6),
              Text(tr('Printed on this invoice under their name.'),
                  style: TextStyle(fontSize: 13, color: colors.textMuted)),
            ],
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.textPrimary,
                    side: BorderSide(color: colors.border),
                    minimumSize: const Size(100, 50),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text(tr('Cancel')),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  key: const ValueKey('customer-done'),
                  onPressed: ready ? _save : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(100, 50),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text(tr('Done')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
