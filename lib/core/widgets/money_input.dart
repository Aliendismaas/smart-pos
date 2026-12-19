import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/pos_colors.dart';
import '../../features/shop/presentation/widgets/shop_fields.dart';

/// "1,250" as a number; null when there is none.
double? parseMoney(String text) {
  final clean = text.replaceAll(',', '').trim();
  return clean.isEmpty ? null : double.tryParse(clean);
}

/// A field for an amount in shillings.
class MoneyInput extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool autofocus;
  final VoidCallback onChanged;

  const MoneyInput({
    super.key,
    required this.controller,
    required this.label,
    this.autofocus = false,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return TextField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
      onChanged: (_) => onChanged(),
      style: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: colors.textPrimary,
      ),
      decoration: shopField(context, label, '0').copyWith(
        prefixText: 'TZS  ',
        prefixStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: colors.textSecondary,
        ),
      ),
    );
  }
}

/// A row that opens a picker: label above, choice below.
class PickInput extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;

  const PickInput({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: InputDecorator(
          decoration: shopField(context, label, '', icon: icon).copyWith(
            suffixIcon: Icon(Icons.keyboard_arrow_down_rounded,
                color: colors.textSecondary),
          ),
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
