import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/services/receipt_doc.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/whatsapp.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../customers/domain/customer.dart';
import '../../../customers/presentation/customers_cubit.dart';
import '../../../shop/domain/entities/shop.dart';
import '../../../shop/presentation/widgets/shop_fields.dart';
import '../../domain/entities/sale_transaction.dart';

/// Sends [sale]'s bill as a WhatsApp message. The customer's number is
/// filled in when it's known.
Future<void> showSendBillSheet(
    BuildContext context, SaleTransaction sale, Shop shop) {
  final customers = context.read<CustomersCubit?>();
  return showAppSheet<void>(
    context: context,
    title: tr('Send on WhatsApp'),
    subtitle: tr('WhatsApp opens with the bill ready to send.'),
    builder: (_) => _SendBillBody(
      sale: sale,
      shop: shop,
      customers: customers,
    ),
  );
}

class _SendBillBody extends StatefulWidget {
  final SaleTransaction sale;
  final Shop shop;
  final CustomersCubit? customers;

  const _SendBillBody({
    required this.sale,
    required this.shop,
    required this.customers,
  });

  @override
  State<_SendBillBody> createState() => _SendBillBodyState();
}

class _SendBillBodyState extends State<_SendBillBody> {
  late final Customer? _customer =
      widget.customers?.state.byId(widget.sale.customerId);
  late final _phone = TextEditingController(text: _customer?.phone ?? '');
  late final String _message =
      ReceiptDoc.of(widget.sale, widget.shop).toMessage();
  bool _remember = true;
  bool _failed = false;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  bool get _isNewNumber {
    final customer = _customer;
    final number = WhatsApp.number(_phone.text);
    return customer != null &&
        number != null &&
        number != WhatsApp.number(customer.phone);
  }

  Future<void> _send() async {
    final typed = _phone.text.trim();
    final customer = _customer;
    if (_isNewNumber && _remember && customer != null) {
      await widget.customers?.update(customer.copyWith(phone: typed));
    }
    final ok =
        await WhatsApp.send(phone: WhatsApp.number(typed), text: _message);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final typed = _phone.text.trim();
    final bad = typed.isNotEmpty && WhatsApp.number(typed) == null;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('bill-phone'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            onChanged: (_) => setState(() => _failed = false),
            decoration: shopField(
              context,
              tr('Customer\'s number'),
              'e.g. 0712 345 678',
              icon: Icons.call_outlined,
            ).copyWith(
              errorText: bad ? tr('Check the phone number') : null,
              helperText: typed.isEmpty
                  ? tr('Leave empty to choose the chat in WhatsApp.')
                  : null,
              helperMaxLines: 2,
            ),
          ),
          if (_isNewNumber)
            CheckboxListTile(
              key: const ValueKey('bill-remember'),
              value: _remember,
              onChanged: (v) => setState(() => _remember = v ?? false),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(
                tr('Save this number for {name}', {'name': _customer!.name}),
                style: TextStyle(fontSize: 15, color: colors.textPrimary),
              ),
            ),
          const SizedBox(height: 12),
          Container(
            constraints: const BoxConstraints(maxHeight: 220),
            decoration: BoxDecoration(
              color: colors.successSoft,
              borderRadius: BorderRadius.circular(AppRadius.field),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: Text(
                // The stars only mean bold once it's in WhatsApp.
                _message.replaceAll('*', ''),
                key: const ValueKey('bill-message'),
                style: TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ),
          if (_failed) ...[
            const SizedBox(height: 10),
            Text(
              tr('Could not open WhatsApp. Is it installed?'),
              style: TextStyle(fontSize: 14, color: colors.danger),
            ),
          ],
          const SizedBox(height: 16),
          AppButton(
            label: tr('Open WhatsApp'),
            icon: Icons.chat_rounded,
            onPressed: bad ? null : _send,
          ),
        ],
      ),
    );
  }
}
