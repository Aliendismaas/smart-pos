import '../../../core/utils/money.dart';
import 'entities/shop.dart';

/// Lines a shop's receipts carry besides the items: tax numbers, the VAT
/// included in the total and where to pay by mobile money.
class ReceiptExtras {
  /// 'TIN: …' and 'VRN: …' for VAT-registered shops.
  static List<String> taxIds(Shop shop) => [
        if (shop.vatRegistered && shop.tin.trim().isNotEmpty)
          'TIN: ${shop.tin.trim()}',
        if (shop.vatRegistered && shop.vrn.trim().isNotEmpty)
          'VRN: ${shop.vrn.trim()}',
      ];

  static const vatLabel = 'VAT 18% included';

  /// 'VAT 18% included: TZS 1,525', or null when the shop doesn't charge VAT.
  static String? vatLine(Shop shop, double total) {
    final vat = shop.vatIn(total);
    return vat > 0 ? '$vatLabel: ${formatTzs(vat)}' : null;
  }

  /// 'Lipa M-Pesa: 5123456' for each network with a number.
  static List<String> lipaLines(Shop shop) => [
        for (final e in shop.lipaNumbers.entries)
          if (e.value.trim().isNotEmpty) 'Lipa ${e.key}: ${e.value.trim()}',
      ];

  /// The footer for till-roll printing: tax ids, VAT, Lipa numbers, then the
  /// shop's own footer, one per line.
  static String printFooter(Shop shop, double total) => [
        ...taxIds(shop),
        vatLine(shop, total),
        ...lipaLines(shop),
        shop.footerText.trim(),
      ].whereType<String>().where((l) => l.isNotEmpty).join('\n');
}
