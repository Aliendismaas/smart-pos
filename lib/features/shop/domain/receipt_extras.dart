import 'entities/shop.dart';
import '../../../core/l10n/l10n.dart';

/// Lines a shop's receipts carry besides the items: tax numbers, the VAT
/// included in the total and where to pay by mobile money.
class ReceiptExtras {
  /// 'TIN: …' and 'VRN: …' for VAT-registered shops.
  static List<String> taxIds(Shop shop) => [
        if (shop.vatRegistered && shop.tin.trim().isNotEmpty)
          tr('TIN: {tin}', {'tin': shop.tin.trim()}),
        if (shop.vatRegistered && shop.vrn.trim().isNotEmpty)
          'VRN: ${shop.vrn.trim()}',
      ];

  static String get vatLabel => tr('VAT 18% included');

  /// 'Lipa M-Pesa: 5123456' for each network with a number.
  static List<String> lipaLines(Shop shop) => [
        for (final e in shop.lipaNumbers.entries)
          if (e.value.trim().isNotEmpty) tr('Lipa {key}: {value}', {'key': e.key, 'value': e.value.trim()}),
      ];
}
