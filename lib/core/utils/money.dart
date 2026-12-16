import 'package:intl/intl.dart';

final NumberFormat _amount = NumberFormat('#,##0.##');

/// "TZS 1,250" / "−TZS 300". Whole shillings show no decimals.
String formatTzs(double value) {
  final text = 'TZS ${_amount.format(value.abs())}';
  return value < 0 ? '−$text' : text;
}

/// "1,250" without the currency, for tight spaces next to a TZS label.
String formatAmount(double value) => _amount.format(value);
