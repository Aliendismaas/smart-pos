import '../../core/utils/on_web.dart';
import '../../core/l10n/l10n.dart';
import '../staff/staff.dart';

/// A question with its answer, and the screen where it's done.
class HelpAnswer {
  final String question;
  final String answer;

  /// Where the "Show me" button goes, if anywhere.
  final String? route;

  const HelpAnswer(this.question, this.answer, [this.route]);

  /// Hides buttons to screens the signed-in person can't open.
  bool get canOpen {
    if (route == null) return false;
    final need = permissionFor(route!);
    return need == null || StaffSession.instance.can(need);
  }

  /// Every word of [query] is in the question or the answer.
  bool matches(String query) {
    final text = '$question $answer'.toLowerCase();
    return query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .every((word) => text.contains(word));
  }
}

class HelpTopic {
  final String title;
  final List<HelpAnswer> answers;

  const HelpTopic(this.title, this.answers);

  /// Everything the help page can answer, in the app's language.
  static List<HelpTopic> all() => [
        HelpTopic(tr('Selling'), [
          HelpAnswer(
              tr('How do I sell something?'),
              tr('Tap Scan and point the camera at the barcode, or search '
                  'for the product by name. Open the cart, choose how the '
                  'customer pays, then tap the Save button at the bottom.'),
              '/scan'),
          HelpAnswer(
              tr('The barcode does not scan'),
              tr('Turn on the torch, wipe the barcode and hold the phone a '
                  'little further away. You can always search by name. For '
                  'items without a barcode, print your own labels.'),
              '/products/labels'),
          HelpAnswer(
              tr('How do I sell on credit?'),
              tr('In the cart, choose the customer, then choose Pay later. '
                  'If you don\'t see Pay later, turn it on in Shop details. '
                  'What they owe shows under Customers.'),
              '/customers'),
          HelpAnswer(
              tr('How do I give a discount or add delivery?'),
              tr('Open the cart and tap Add discount, or Add delivery or '
                  'other charge.')),
          HelpAnswer(
              tr('A customer brought something back'),
              tr('Open Sales, tap the sale, then tap Return items. Choose '
                  'what came back and how you give the money back.'),
              '/sales'),
          HelpAnswer(
              tr('Can I start another sale before this one is paid?'),
              tr('Yes. Tap Hold in the cart. The sale waits on the Scan '
                  'screen until you open it again.')),
        ]),
        HelpTopic(tr('Products and stock'), [
          HelpAnswer(
              tr('How do I add a product?'),
              tr('Tap Add product, scan or type the barcode, then fill in '
                  'the name and price. The cost price is needed to show '
                  'your profit.'),
              '/products/add'),
          HelpAnswer(
              tr('I have many products. Must I type them all?'),
              tr('No. Put them in an Excel or CSV file and use Import '
                  'products.'),
              '/inventory/import'),
          HelpAnswer(
              tr('New stock has arrived'),
              tr('Open Inventory and tap Receive stock. Choose the '
                  'products, how many came and what they cost.'),
              '/inventory/receive'),
          HelpAnswer(
              tr('The stock in the app is wrong'),
              tr('Count what is on the shelf and type it in Stock count. '
                  'The app corrects the number and keeps a record of the '
                  'difference.'),
              '/inventory/count'),
          HelpAnswer(
              tr('How do I send my prices to customers?'),
              tr('Open Catalogue, choose the products and send them as a '
                  'PDF with photos or as a message.'),
              '/catalogue'),
        ]),
        HelpTopic(tr('Money'), [
          HelpAnswer(
              tr('A customer paid what they owed'),
              tr('Open Customers, tap the customer, then tap Record '
                  'payment.'),
              '/customers'),
          HelpAnswer(
              tr('How do I check the cash at closing time?'),
              tr('Open End of day, count the money in the drawer and type '
                  'it in. Then tap Close day.'),
              '/end-of-day'),
          HelpAnswer(
              tr('How much profit did I make?'),
              tr('Open Profit & loss. It takes the cost of what you sold '
                  'and your expenses off your sales. Products without a '
                  'cost price make the profit look too high.'),
              '/profit-loss'),
        ]),
        HelpTopic(tr('Receipts and printer'), [
          if (!onComputer)
          HelpAnswer(
              tr('How do I connect a printer?'),
              tr('Switch the printer on and pair it in the phone\'s '
                  'Bluetooth settings. Then open Receipt printer and tap '
                  'its name.'),
              '/settings'),
          HelpAnswer(
              tr('Can I send a receipt without a printer?'),
              tr('Yes. Open the sale under Sales and tap Send on '
                  'WhatsApp.'),
              '/sales'),
          HelpAnswer(
              tr('How do I change what the receipt shows?'),
              tr('Open Receipt look to choose the layout, the logo and the '
                  'paper size.'),
              '/shop/receipt'),
        ]),
        HelpTopic(tr('Staff and phones'), [
          HelpAnswer(
              tr('How do I let someone else sell?'),
              tr('Open Staff and tap Add staff. Give them a name, a role '
                  'and a PIN. Cashiers can sell but can\'t see your '
                  'profit.'),
              '/staff'),
          HelpAnswer(
              tr('I forgot my PIN'),
              tr('The owner can give you a new one under Staff. An owner '
                  'taps Forgot PIN? on the PIN screen and signs in with '
                  'the online account.')),
          HelpAnswer(
              tr('How do I use the same shop on two phones?'),
              tr('Sign in to the same online account on both. Sales, '
                  'products and customers then show on each phone when it '
                  'has internet.'),
              '/account'),
          HelpAnswer(
              tr('Does the app work without internet?'),
              tr('Yes. You can sell all day without internet. The app '
                  'sends everything to your online account when it is '
                  'back.')),
          HelpAnswer(
              tr('I have more than one business'),
              tr('Open My businesses and tap Add a business. Each one keeps '
                  'its own products, sales and staff, and has its own free '
                  'trial and subscription. Tap a business there to switch '
                  'to it.'),
              '/businesses'),
          HelpAnswer(
              tr('What if I lose my phone?'),
              tr('Sign in to your online account on another phone, or '
                  'restore a backup. Make backups often if you don\'t use '
                  'an online account.'),
              '/backup'),
        ]),
      ];
}
