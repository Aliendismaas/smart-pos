import 'package:flutter/material.dart';

import '../../../../core/theme/pos_colors.dart';
import '../../../../core/l10n/l10n.dart';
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
          trData(name), Icons.payments_outlined, colors.success, colors.successSoft),
      'mobile money' => PaymentStyle(
          trData(name), Icons.phone_android_rounded, colors.accent, colors.accentSoft),
      'card' => PaymentStyle(
          trData(name), Icons.credit_card_rounded, colors.coral, colors.coralSoft),
      'bank transfer' => PaymentStyle(trData(name), Icons.account_balance_outlined,
          colors.warning, colors.warningSoft),
      'pay later' => PaymentStyle(
          trData(name), Icons.schedule_rounded, colors.danger, colors.dangerSoft),
      _ => PaymentStyle(
          trData(name), Icons.receipt_outlined, colors.textSecondary, colors.stepperBg),
    };
  }
}
