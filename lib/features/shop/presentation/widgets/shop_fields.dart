import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../onboarding/onboarding.dart';
import '../../../sales/domain/entities/sale_transaction.dart';
import '../../domain/entities/shop.dart';
import '../../../../core/l10n/l10n.dart';

/// A filled, rounded text field decoration used by the shop forms.
InputDecoration shopField(BuildContext context, String label, String hint,
    {IconData? icon}) {
  final colors = PosColors.of(context);
  OutlineInputBorder border(Color c) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
        borderSide: BorderSide(color: c),
      );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: icon == null ? null : Icon(icon, color: colors.textSecondary),
    filled: true,
    fillColor: colors.card,
    border: border(colors.border),
    enabledBorder: border(colors.border),
    focusedBorder: border(AppTheme.primaryColor),
  );
}

/// Ways to pay besides cash and mobile money, with the value stored on sales.
const otherPayMethods = [
  ('Card', 'Card', Icons.credit_card_rounded),
  ('Bank transfer', 'Bank transfer', Icons.account_balance_outlined),
  (SaleTransaction.payLater, 'Pay later (credit)', Icons.schedule_rounded),
];

/// Editable payment choices: mobile money networks (each with a Lipa
/// number) and the other methods.
class PaymentChoices {
  final Map<String, TextEditingController> networks = {};
  final Set<String> methods = {};

  PaymentChoices();

  /// Starts from [shop]'s choices. A shop that never chose keeps every
  /// method except mobile networks, which it has to pick.
  factory PaymentChoices.of(Shop shop) {
    final c = PaymentChoices();
    for (final e in shop.lipaNumbers.entries) {
      c.networks[e.key] = TextEditingController(text: e.value);
    }
    for (final (value, _, _) in otherPayMethods) {
      if (shop.accepts(value)) c.methods.add(value);
    }
    return c;
  }

  Map<String, String> get lipaNumbers =>
      {for (final e in networks.entries) e.key: e.value.text.trim()};

  List<String> get paymentMethods => [
        if (networks.isNotEmpty) 'Mobile Money',
        for (final (value, _, _) in otherPayMethods)
          if (methods.contains(value)) value,
      ];

  void dispose() {
    for (final c in networks.values) {
      c.dispose();
    }
  }
}

/// Cash, mobile money networks and the other methods as switches.
class PaymentOptions extends StatelessWidget {
  final PaymentChoices choices;
  final VoidCallback onChanged;

  const PaymentOptions({
    super.key,
    required this.choices,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget toggle({
      required IconData icon,
      required String title,
      String? subtitle,
      required bool value,
      ValueChanged<bool>? onChanged,
    }) =>
        SwitchListTile(
          value: value,
          onChanged: onChanged,
          activeThumbColor: Colors.white,
          activeTrackColor: AppTheme.primaryColor,
          contentPadding: const EdgeInsets.fromLTRB(16, 2, 10, 2),
          secondary: IconChip(icon: icon),
          title: Text(
            title,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
          subtitle: subtitle == null
              ? null
              : Text(subtitle,
                  style: TextStyle(fontSize: 13, color: colors.textSecondary)),
        );
    final networks = choices.networks;
    final methods = choices.methods;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MenuGroup(children: [
          toggle(
            icon: Icons.payments_outlined,
            title: 'Cash',
            subtitle: tr('Always on'),
            value: true,
          ),
        ]),
        SectionTitle(tr('Mobile money')),
        MenuGroup(children: [
          for (final n in MobileNetwork.all)
            Column(mainAxisSize: MainAxisSize.min, children: [
            toggle(
              icon: Icons.phone_android_rounded,
              title: n.name,
              subtitle: n.hint,
              value: networks.containsKey(n.name),
              onChanged: (on) {
                if (on) {
                  networks[n.name] = TextEditingController();
                } else {
                  networks.remove(n.name)?.dispose();
                }
                onChanged();
              },
            ),
            Reveal(
              visible: networks.containsKey(n.name),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: TextField(
                  controller: networks[n.name],
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(12),
                  ],
                  decoration: shopField(context, tr('{name} Lipa number', {'name': n.name}),
                      tr('Optional, e.g. 5123456')),
                ),
              ),
            ),
            ]),
        ]),
        SectionTitle(tr('Other ways')),
        MenuGroup(children: [
          for (final (value, label, icon) in otherPayMethods)
            toggle(
              icon: icon,
              title: tr(label),
              subtitle: value == SaleTransaction.payLater
                  ? tr('Customers pay you back later')
                  : null,
              value: methods.contains(value),
              onChanged: (on) {
                on ? methods.add(value) : methods.remove(value);
                onChanged();
              },
            ),
        ]),
      ],
    );
  }
}

/// TIN has 9 digits; dashes are allowed when typing.
bool validTin(String tin) => tin.replaceAll(RegExp(r'\D'), '').length == 9;

/// "Yes, registered" / "Not registered", then TIN and VRN when registered.
class VatOptions extends StatelessWidget {
  final bool? registered;
  final TextEditingController tin;
  final TextEditingController vrn;
  final ValueChanged<bool> onChanged;

  const VatOptions({
    super.key,
    required this.registered,
    required this.tin,
    required this.vrn,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget choice(bool value, IconData icon, String label) {
      final on = registered == value;
      return Expanded(
        child: Material(
          color: on ? colors.accentSoft : colors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.field),
            side: BorderSide(
              color: on ? colors.accent : colors.border,
              width: on ? 1.6 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onChanged(value),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconChip(
                        icon: icon,
                        color: on ? Colors.white : null,
                        background: on ? AppTheme.primaryColor : null,
                      ),
                      const Spacer(),
                      Icon(
                        on
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        color: on ? colors.accent : colors.textMuted,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: on ? colors.accent : colors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              choice(true, Icons.verified_outlined, tr('Yes, registered')),
              const SizedBox(width: 12),
              choice(false, Icons.receipt_outlined, tr('Not registered')),
            ],
          ),
        ),
        Reveal(
          visible: registered == true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: tin,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9-]')),
              LengthLimitingTextInputFormatter(11),
            ],
            decoration: shopField(context, tr('TIN'), tr('9 digits, e.g. 123-456-789'))
                .copyWith(
              errorText: tin.text.isNotEmpty && !validTin(tin.text)
                  ? tr('A TIN has 9 digits')
                  : null,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: vrn,
            textCapitalization: TextCapitalization.characters,
            decoration:
                shopField(context, tr('VRN (optional)'), 'e.g. 40-012345-A'),
          ),
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.warningSoft,
              borderRadius: BorderRadius.circular(AppRadius.tile),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded,
                    color: colors.warning, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tr('Prices are taken to include 18% VAT. Receipts show the '
                    'VAT and your TIN, but they don\'t replace your EFD '
                    'receipt.'),
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.35,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
            ],
          ),
        ),
      ],
    );
  }
}
