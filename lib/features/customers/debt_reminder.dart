import '../../core/l10n/l10n.dart';
import '../../core/utils/money.dart';
import '../../core/utils/whatsapp.dart';
import '../shop/domain/entities/shop.dart';
import '../shop/domain/receipt_extras.dart';
import 'domain/customer.dart';

/// A polite WhatsApp message about what a customer still owes.
abstract final class DebtReminder {
  static String message(CustomerAccount account, Shop shop) {
    final name = shop.name.trim();
    final lipa = ReceiptExtras.lipaLines(shop);
    return [
      tr('Hello {name},', {'name': account.customer.name}),
      name.isEmpty
          ? tr('A friendly reminder that your balance is *{amount}*.',
              {'amount': formatTzs(account.balance)})
          : tr(
              'A friendly reminder from {shop} that your balance is '
              '*{amount}*.',
              {'shop': name, 'amount': formatTzs(account.balance)}),
      if (lipa.isNotEmpty) ...[
        '',
        tr('You can pay with:'),
        ...lipa,
      ],
      '',
      tr('If you have already paid, please ignore this message. Thank you!'),
    ].join('\n');
  }

  /// Opens the customer's chat with the message ready. Without a usable
  /// number WhatsApp asks who to send it to.
  static Future<bool> send(CustomerAccount account, Shop shop) => WhatsApp.send(
        phone: WhatsApp.number(account.customer.phone),
        text: message(account, shop),
      );
}
