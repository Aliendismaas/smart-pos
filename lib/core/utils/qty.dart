import 'package:intl/intl.dart';

import '../l10n/l10n.dart';

/// Quantities and stock are decimals (1.5 kg, 0.25 L). They are kept to
/// three decimal places so repeated sums don't drift (0.1 + 0.2).
double roundQty(num value) => (value * 1000).round() / 1000;

final NumberFormat _qty = NumberFormat('#,##0.###');

/// "2", "1.5", "0.25", "1,200". No trailing zeros.
String formatQty(num value) => _qty.format(roundQty(value));

final NumberFormat _plainQty = NumberFormat('0.###');

/// Like [formatQty] without thousands commas, for text fields and CSV.
String plainQty(num value) => _plainQty.format(roundQty(value));

/// Units that can be sold in parts: weight, volume, length, time.
const decimalUnits = {'Kg', 'Gram', 'Litre', 'ml', 'Metre', 'Hour'};

bool unitAllowsDecimals(String unit) => decimalUnits.contains(unit);

/// "1.5 Kg", "3 Box". The plain piece unit shows only the number.
String qtyWithUnit(num quantity, String unit) {
  final q = formatQty(quantity);
  if (unit.isEmpty || unit == 'Piece') return q;
  return '$q ${unitLabel(unit)}';
}

/// Reads a typed quantity: accepts "1.5" and "1,5"; null when not a number.
double? parseQty(String text) {
  final t = text.trim().replaceAll(' ', '');
  if (t.isEmpty) return null;
  // A single comma with no dot is a decimal comma; otherwise commas group.
  final normal = !t.contains('.') &&
          RegExp(r'^\d+,\d{1,3}$').hasMatch(t) &&
          !RegExp(r'^\d{1,3},\d{3}$').hasMatch(t)
      ? t.replaceAll(',', '.')
      : t.replaceAll(',', '');
  final v = double.tryParse(normal);
  return v == null ? null : roundQty(v);
}

/// Like [trn] for a quantity that can be a decimal: "1 unit", "2.5 units".
String trnQty(num quantity, String one, String many,
        [Map<String, Object?> args = const {}]) =>
    tr(quantity == 1 ? one : many, {'n': formatQty(quantity), ...args});

/// "TZS 500 each" for pieces, "TZS 3,000 / Kg" for other units.
String pricePerUnitText(String amount, String unit) =>
    unit.isEmpty || unit == 'Piece'
        ? tr('{amount} each', {'amount': amount})
        : '$amount / ${unitLabel(unit)}';
