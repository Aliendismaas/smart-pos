import 'package:intl/intl.dart';

import '../../features/sales/domain/entities/sale_charge.dart';
import '../../features/sales/domain/entities/sale_item.dart';
import '../../features/sales/domain/entities/sale_transaction.dart';
import '../../features/shop/domain/entities/shop.dart';
import '../../features/shop/domain/receipt_extras.dart';
import '../l10n/l10n.dart';
import '../utils/money.dart';
import '../utils/qty.dart';

/// How a receipt is laid out, on paper and as a PDF.
enum ReceiptLayout {
  classic('Classic', 'Centred heading, one line for each price'),
  bold('Bold', 'Big total that is easy to read'),
  compact('Compact', 'One line per item, saves paper');

  final String _label;
  final String _description;

  const ReceiptLayout(this._label, this._description);

  String get label => tr(_label);
  String get description => tr(_description);

  static ReceiptLayout of(Shop shop) => values
      .firstWhere((l) => l.name == shop.receiptLayout, orElse: () => classic);
}

/// Parts a shop can leave off its receipts. Tax numbers, VAT and refund
/// details always stay.
enum ReceiptPart {
  contact('Phone and address'),
  customer('Customer name'),
  servedBy('Who served'),
  lipa('Lipa numbers');

  final String _label;

  const ReceiptPart(this._label);

  String get label => tr(_label);

  bool shownBy(Shop shop) => !shop.receiptHidden.contains(name);
}

class ReceiptItem {
  final String name;

  /// "2" or "1.5 Kg".
  final String quantity;
  final double price;
  final double total;

  const ReceiptItem(this.name, this.quantity, this.price, this.total);
}

/// Everything a receipt says, worked out once so the printed receipt, the
/// PDF, the preview and the WhatsApp message always agree. Amounts are
/// positive, on refunds too.
class ReceiptDoc {
  final ReceiptLayout layout;
  final String shopName;

  /// Address, phone and tax numbers, one per line.
  final List<String> heading;
  final bool isRefund;

  /// Null for a receipt printed before the sale is recorded.
  final String? number;
  final String? returnOf;
  final DateTime date;
  final List<ReceiptItem> items;
  final double subtotal;
  final double discount;

  /// Paid with loyalty points.
  final int pointsUsed;
  final double pointsValue;
  final List<SaleCharge> charges;
  final double total;

  /// Customer, who served, how it was paid: label and value.
  final List<(String, String)> details;

  /// VAT inside [total]; 0 when the shop doesn't charge VAT.
  final double vat;
  final List<String> lipa;
  final String footer;

  const ReceiptDoc({
    this.layout = ReceiptLayout.classic,
    required this.shopName,
    this.heading = const [],
    this.isRefund = false,
    this.number,
    this.returnOf,
    required this.date,
    required this.items,
    required this.subtotal,
    this.discount = 0,
    this.pointsUsed = 0,
    this.pointsValue = 0,
    this.charges = const [],
    required this.total,
    this.details = const [],
    this.vat = 0,
    this.lipa = const [],
    this.footer = '',
  });

  factory ReceiptDoc.of(SaleTransaction sale, Shop shop) {
    final refund = sale.isReturn;
    final total = sale.totalAmount.abs();
    String text(String? v) => (v ?? '').trim();
    final customer = text(sale.customerName);
    final servedBy = text(sale.servedByName);
    final note = text(sale.returnNote);
    final paidBy = text(sale.paymentMethod);
    final points = sale.points;
    return ReceiptDoc(
      layout: ReceiptLayout.of(shop),
      shopName: text(shop.name).isEmpty ? tr('Receipt') : text(shop.name),
      heading: [
        if (ReceiptPart.contact.shownBy(shop))
          for (final l in [
            shop.addressLine1,
            shop.addressLine2,
            shop.phoneNumber,
          ])
            if (l.trim().isNotEmpty) l.trim(),
        ...ReceiptExtras.taxIds(shop),
      ],
      isRefund: refund,
      number: sale.id.isEmpty ? null : sale.receiptNumber,
      returnOf: sale.returnOfReceipt,
      date: sale.dateTime,
      items: [
        for (final i in sale.items)
          ReceiptItem(i.productName, qtyWithUnit(i.quantity.abs(), i.unit),
              i.price, i.total.abs()),
      ],
      subtotal: sale.subtotal.abs(),
      discount: sale.plainDiscount.abs(),
      pointsUsed: points?.used.abs() ?? 0,
      pointsValue: points?.value.abs() ?? 0,
      charges: [
        for (final c in sale.charges) SaleCharge(c.label, c.amount.abs()),
      ],
      total: total,
      details: [
        if (customer.isNotEmpty && ReceiptPart.customer.shownBy(shop))
          (tr('Customer'), customer),
        if (servedBy.isNotEmpty && ReceiptPart.servedBy.shownBy(shop))
          (tr('Served by'), servedBy),
        if (note.isNotEmpty) (tr('Reason'), note),
        if (refund)
          (
            tr('Money back'),
            sale.isPayLater ? tr('Taken off debt') : paymentLabel(paidBy)
          )
        else if (sale.isPayLater)
          (tr('Payment'), tr('On credit (not paid)'))
        else if (paidBy.isNotEmpty)
          (tr('Paid by'), paymentLabel(paidBy)),
        if (points != null && points.earned != 0)
          (
            refund ? tr('Points taken back') : tr('Points earned'),
            '${points.earned.abs()}'
          ),
        if (points != null && refund && points.used != 0)
          (tr('Points given back'), '${points.used.abs()}'),
        if (points?.balance != null)
          (tr('Your points now'), '${points!.balance}'),
      ],
      vat: shop.vatIn(total),
      lipa: !refund && ReceiptPart.lipa.shownBy(shop)
          ? ReceiptExtras.lipaLines(shop)
          : const [],
      footer: shop.footerText.trim(),
    );
  }

  /// An invented sale, for the preview and the test print.
  factory ReceiptDoc.sample(Shop shop) => ReceiptDoc.of(sampleSale(), shop);

  static SaleTransaction sampleSale() => SaleTransaction(
        id: '5a3b1c2d',
        dateTime: DateTime.now(),
        items: [
          SaleItem(
            productId: 'sample-1',
            productName: tr('Sugar'),
            price: 3000,
            quantity: 1.5,
            total: 4500,
            unit: 'Kg',
          ),
          SaleItem(
            productId: 'sample-2',
            productName: tr('Soda'),
            price: 1000,
            quantity: 2,
            total: 2000,
          ),
        ],
        discountAmount: 500,
        charges: const [SaleCharge('Delivery', 2000)],
        totalAmount: 8000,
        customerName: 'Mama Asha',
        servedByName: 'Neema',
      );

  /// Whether the total needs working out above it.
  bool get hasBreakdown =>
      discount > 0 || pointsValue > 0 || charges.isNotEmpty;

  String get pointsLabel => tr('Points used ({n})', {'n': pointsUsed});

  String get totalLabel => isRefund ? tr('REFUND (TZS)') : tr('TOTAL (TZS)');

  String? get numberLine => number == null
      ? null
      : tr('Receipt #{receiptNumber}', {'receiptNumber': number});

  String? get returnLine => returnOf == null
      ? null
      : tr('Return of #{returnOfReceipt}', {'returnOfReceipt': returnOf});

  /// Item lines in a WhatsApp message; a longer bill ends with "and n more"
  /// so the link stays short enough to open.
  static const _messageItems = 40;

  /// The bill as a message. `*stars*` are bold in WhatsApp.
  String toMessage() {
    final more = items.length - _messageItems;
    final lines = [
      '*$shopName*',
      if (isRefund) '*${tr('REFUND')}*',
      [
        if (numberLine != null) numberLine!,
        DateFormat('d MMM y, HH:mm').format(date),
      ].join(' · '),
      if (returnLine != null) returnLine!,
      '',
      for (final i in items.take(_messageItems))
        '${i.quantity} x ${i.name} = ${formatTzs(i.total)}',
      if (more > 0) trn(more, '… and {n} more item', '… and {n} more items'),
      '',
      if (hasBreakdown) '${tr('Subtotal')}: ${formatTzs(subtotal)}',
      if (discount > 0) '${tr('Discount')}: -${formatTzs(discount)}',
      if (pointsValue > 0) '$pointsLabel: -${formatTzs(pointsValue)}',
      for (final c in charges) '${c.name}: ${formatTzs(c.amount)}',
      '*${isRefund ? tr('Refund') : tr('Total')}: ${formatTzs(total)}*',
      for (final (label, value) in details) '$label: $value',
      if (vat > 0) '${ReceiptExtras.vatLabel}: ${formatTzs(vat)}',
      if (lipa.isNotEmpty) ...['', ...lipa],
      if (footer.isNotEmpty) ...['', footer],
    ];
    return lines.join('\n');
  }
}

/// One line on a till roll: centred text, or [left] with [right] pushed to
/// the other edge.
class PrintLine {
  final String left;
  final String? right;
  final bool center;
  final bool strong;

  /// Twice as wide and tall, so only half as many letters fit.
  final bool large;
  final bool isRule;

  const PrintLine(this.left,
      {this.right,
      this.center = false,
      this.strong = false,
      this.large = false})
      : isRule = false;

  const PrintLine.rule()
      : left = '',
        right = null,
        center = false,
        strong = false,
        large = false,
        isRule = true;

  static const blank = PrintLine('');

  /// The text padded to [width] characters.
  String text(int width) {
    if (isRule) return '-' * width;
    final r = right;
    if (r == null) return left;
    final w = large ? width ~/ 2 : width;
    final space = w - r.length - 1;
    final l =
        left.length <= space ? left : left.substring(0, space < 0 ? 0 : space);
    return '${l.padRight(w - r.length)}$r';
  }
}

/// Till-roll paper. The choice belongs to the printer, so it is kept on
/// this phone and not synced.
enum ReceiptPaper {
  mm58(58, 32),
  mm80(80, 48);

  final int mm;

  /// Characters on one line (font A).
  final int chars;

  const ReceiptPaper(this.mm, this.chars);

  static const settingKey = 'receipt_paper_mm';

  static ReceiptPaper parse(Object? mm) => mm == 80 ? mm80 : mm58;
}

final NumberFormat _amount = NumberFormat('#,##0.##');

/// [doc] as till-roll lines for paper [width] characters wide.
List<PrintLine> receiptPrintLines(ReceiptDoc doc, int width) {
  final bold = doc.layout == ReceiptLayout.bold;
  final compact = doc.layout == ReceiptLayout.compact;
  final date = DateFormat('dd-MM-yyyy HH:mm').format(doc.date);
  // A big amount doesn't fit in double width; then it stays normal size.
  final total = _amount.format(doc.total);
  final bigTotal = bold && total.length < width ~/ 2;

  Iterable<PrintLine> centered(String text,
          {bool strong = false, bool large = false}) =>
      wrapText(text, large ? width ~/ 2 : width)
          .map((l) => PrintLine(l, center: true, strong: strong, large: large));

  return [
    ...centered(doc.shopName, strong: true, large: !compact),
    for (final l in doc.heading) ...centered(l),
    if (doc.isRefund) ...centered(tr('REFUND'), strong: true),
    if (compact && doc.number != null)
      PrintLine('#${doc.number}', right: date)
    else ...[
      ...centered(date),
      if (doc.numberLine != null) ...centered(doc.numberLine!),
    ],
    if (doc.returnLine != null) ...centered(doc.returnLine!),
    const PrintLine.rule(),
    for (final i in doc.items)
      if (compact)
        PrintLine('${i.quantity} x ${i.name}', right: _amount.format(i.total))
      else ...[
        for (final l in wrapText(i.name, width)) PrintLine(l, strong: bold),
        PrintLine('  ${i.quantity} x ${_amount.format(i.price)}',
            right: _amount.format(i.total)),
      ],
    const PrintLine.rule(),
    if (doc.hasBreakdown)
      PrintLine(tr('Subtotal'), right: _amount.format(doc.subtotal)),
    if (doc.discount > 0)
      PrintLine(tr('Discount'), right: '-${_amount.format(doc.discount)}'),
    if (doc.pointsValue > 0)
      PrintLine(doc.pointsLabel, right: '-${_amount.format(doc.pointsValue)}'),
    for (final c in doc.charges)
      PrintLine(c.name, right: _amount.format(c.amount)),
    if (bigTotal) ...[
      ...centered(doc.totalLabel, strong: true),
      PrintLine(total, center: true, strong: true, large: true),
      const PrintLine.rule(),
    ] else
      PrintLine(doc.totalLabel, right: total, strong: true),
    for (final (label, value) in doc.details)
      if (label.length + value.length < width)
        PrintLine(label, right: value)
      else
        // Too long for one line, such as the reason for a refund.
        for (final l in wrapText('$label: $value', width)) PrintLine(l),
    if (doc.vat > 0)
      PrintLine(ReceiptExtras.vatLabel, right: _amount.format(doc.vat)),
    if (doc.lipa.isNotEmpty || doc.footer.isNotEmpty) ...[
      if (!compact) PrintLine.blank,
      for (final l in doc.lipa) ...centered(l),
      for (final l in doc.footer.split('\n')) ...centered(l),
    ],
  ];
}

/// Breaks [text] into lines of at most [width] characters, between words
/// where possible.
List<String> wrapText(String text, int width) {
  final lines = <String>[];
  var line = '';
  for (var word in text.trim().split(RegExp(r'\s+'))) {
    if (line.isNotEmpty && line.length + 1 + word.length > width) {
      lines.add(line);
      line = '';
    }
    while (word.length > width) {
      lines.add(word.substring(0, width));
      word = word.substring(width);
    }
    line = line.isEmpty ? word : '$line $word';
  }
  if (line.isNotEmpty) lines.add(line);
  return lines;
}
