import 'package:flutter/material.dart';

import '../../../../core/theme/pos_colors.dart';
import '../dashboard_summary.dart';

/// Icon and colours for a payment method, the same on every screen.
class PaymentStyle {
  final String label;
  final IconData icon;
  final Color color;
  final Color background;

  const PaymentStyle(this.label, this.icon, this.color, this.background);

  /// Styles the method as stored on a sale ('Cash', 'Mobile Money', …).
  factory PaymentStyle.of(BuildContext context, String method) {
    final colors = PosColors.of(context);
    final name = PaymentSplit.normalize(method);
    return switch (name.toLowerCase()) {
      'cash' => PaymentStyle(
          name, Icons.payments_outlined, colors.success, colors.successSoft),
      'mobile money' => PaymentStyle(
          name, Icons.phone_android_rounded, colors.accent, colors.accentSoft),
      'card' => PaymentStyle(
          name, Icons.credit_card_rounded, colors.coral, colors.coralSoft),
      'bank transfer' => PaymentStyle(name, Icons.account_balance_outlined,
          colors.warning, colors.warningSoft),
      'pay later' => PaymentStyle(
          name, Icons.schedule_rounded, colors.danger, colors.dangerSoft),
      _ => PaymentStyle(
          name, Icons.receipt_outlined, colors.textSecondary, colors.stepperBg),
    };
  }
}
