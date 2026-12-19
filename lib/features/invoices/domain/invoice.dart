import 'package:equatable/equatable.dart';
import 'package:uuid/uuid.dart';

import '../../../core/l10n/l10n.dart';
import '../../customers/domain/customer.dart';
import '../../../core/utils/qty.dart';
import '../../product/domain/entities/product.dart' show roundMoney;

/// An invoice bills a customer for a sale; an estimate (quote) only says
/// what it would cost, so nothing is sold and stock doesn't change.
enum InvoiceKind {
  invoice('Invoice', 'INV'),
  estimate('Estimate', 'EST');

  final String _label;
  final String prefix;

  const InvoiceKind(this._label, this.prefix);

  String get label => tr(_label);

  static InvoiceKind parse(String? name) =>
      name == estimate.name ? estimate : invoice;
}

/// Where an invoice or estimate stands, worked out from its record and
/// the payments made on it.
enum InvoiceStatus {
  unpaid('Unpaid'),
  partlyPaid('Partly paid'),
  overdue('Overdue'),
  paid('Paid'),
  cancelled('Cancelled'),
  open('Open'),
  expired('Expired'),
  accepted('Accepted'),
  declined('Declined');

  final String _label;

  const InvoiceStatus(this._label);

  String get label => tr(_label);
}

/// What the PDF looks like.
enum InvoiceTemplate {
  modern('Modern'),
  classic('Classic'),
  minimal('Minimal');

  final String _label;

  const InvoiceTemplate(this._label);

  String get label => tr(_label);

  static InvoiceTemplate parse(String? name) => InvoiceTemplate.values
      .firstWhere((t) => t.name == name, orElse: () => InvoiceTemplate.modern);
}

/// Accent colours offered for the PDF (ARGB).
const invoiceColors = [
  0xFF4953CF, // indigo
  0xFF0F766E, // teal
  0xFF15803D, // green
  0xFFB45309, // amber
  0xFFC2410C, // orange
  0xFFBE123C, // red
  0xFF7C3AED, // violet
  0xFF1F2937, // charcoal
];

/// One line: a product from the shop, or a custom line such as delivery
/// or a service (empty [productId]).
class InvoiceLine extends Equatable {
  final String productId;
  final String name;
  /// What one [quantity] is ("Kg", or "Box" for a pack line).
  final String unit;

  /// Price of one [quantity].
  final double price;

  /// Can be a decimal (1.5 kg).
  final double quantity;

  /// Cost of one [quantity] when added; 0 when unknown.
  final double costPrice;

  /// Product units in one [quantity]: 24 for a box of 24, else 1.
  final double perUnit;

  const InvoiceLine({
    this.productId = '',
    required this.name,
    this.unit = '',
    required this.price,
    required this.quantity,
    this.costPrice = 0,
    this.perUnit = 1,
  });

  bool get isCustom => productId.isEmpty;

  double get total => roundMoney(price * quantity);

  /// Product units this line takes from stock.
  double get stockUnits => roundQty(quantity * perUnit);

  InvoiceLine copyWith({String? name, double? price, double? quantity}) =>
      InvoiceLine(
        productId: productId,
        name: name ?? this.name,
        unit: unit,
        price: price ?? this.price,
        quantity: quantity ?? this.quantity,
        costPrice: costPrice,
        perUnit: perUnit,
      );

  Map<String, dynamic> toMap() => {
        'productId': productId,
        'name': name,
        'unit': unit,
        'price': price,
        'quantity': quantity,
        'costPrice': costPrice,
        'perUnit': perUnit,
      };

  factory InvoiceLine.fromMap(Map map) => InvoiceLine(
        productId: map['productId'] as String? ?? '',
        name: map['name'] as String? ?? '',
        unit: map['unit'] as String? ?? '',
        price: (map['price'] as num?)?.toDouble() ?? 0,
        quantity: (map['quantity'] as num?)?.toDouble() ?? 1,
        costPrice: (map['costPrice'] as num?)?.toDouble() ?? 0,
        perUnit: (map['perUnit'] as num?)?.toDouble() ?? 1,
      );

  @override
  List<Object?> get props =>
      [productId, name, unit, price, quantity, costPrice, perUnit];
}

/// An invoice or estimate, stored as a map in the `invoices` Hive box.
class Invoice extends Equatable {
  final String id;
  final InvoiceKind kind;

  /// e.g. INV-0007 or EST-0012.
  final String number;
  final DateTime date;

  /// When an invoice should be paid, or until when an estimate holds.
  final DateTime? dueDate;

  final String? customerId;
  final String customerName;
  final String customerPhone;
  final String billToAddress;

  final List<InvoiceLine> lines;

  /// Taken off the lines (an amount, not a percent).
  final double discount;
  final String notes;
  final InvoiceTemplate template;
  final int color;

  /// 'open', 'declined' or 'cancelled'. Converted estimates point to
  /// their invoice in [convertedToId].
  final String state;

  /// The sale recorded for an invoice.
  final String? saleId;
  final String? fromEstimateId;
  final String? convertedToId;

  /// Paid when the invoice was saved (a fully paid invoice). Later
  /// payments are customer payments linked to the invoice.
  final double paidUpfront;

  /// How [paidUpfront] was paid.
  final String paymentMethod;

  final String? servedById;
  final String? servedByName;
  final DateTime updatedAt;

  const Invoice({
    required this.id,
    required this.kind,
    required this.number,
    required this.date,
    this.dueDate,
    this.customerId,
    this.customerName = '',
    this.customerPhone = '',
    this.billToAddress = '',
    required this.lines,
    this.discount = 0,
    this.notes = '',
    this.template = InvoiceTemplate.modern,
    this.color = 0xFF4953CF,
    this.state = 'open',
    this.saleId,
    this.fromEstimateId,
    this.convertedToId,
    this.paidUpfront = 0,
    this.paymentMethod = 'Cash',
    this.servedById,
    this.servedByName,
    required this.updatedAt,
  });

  factory Invoice.draft({
    required InvoiceKind kind,
    required String number,
    DateTime? now,
    int dueDays = 14,
    List<InvoiceLine> lines = const [],
    double discount = 0,
    Customer? customer,
    String notes = '',
    InvoiceTemplate template = InvoiceTemplate.modern,
    int color = 0xFF4953CF,
  }) {
    final at = now ?? DateTime.now();
    final day = DateTime(at.year, at.month, at.day);
    return Invoice(
      id: const Uuid().v4(),
      kind: kind,
      number: number,
      date: day,
      dueDate: dueDays > 0 ? day.add(Duration(days: dueDays)) : null,
      customerId: customer?.id,
      customerName: customer?.name ?? '',
      customerPhone: customer?.phone ?? '',
      lines: lines,
      discount: discount,
      notes: notes,
      template: template,
      color: color,
      updatedAt: at,
    );
  }

  bool get isEstimate => kind == InvoiceKind.estimate;
  bool get isCancelled => state == 'cancelled';
  bool get isDeclined => state == 'declined';
  bool get isConverted => convertedToId != null;

  double get subtotal => lines.fold(0, (sum, l) => sum + l.total);

  double get total {
    final t = subtotal - discount;
    return t < 0 ? 0 : t;
  }

  double get units => roundQty(lines.fold(0.0, (n, l) => n + l.quantity));

  /// What has been paid: upfront plus [payments] linked to this invoice.
  double paid(Iterable<DebtPayment> payments) =>
      paidUpfront +
      payments
          .where((p) => p.invoiceId == id)
          .fold<double>(0, (sum, p) => sum + p.amount);

  double balance(Iterable<DebtPayment> payments) {
    if (isEstimate || isCancelled) return 0;
    final b = total - paid(payments);
    return b < 0.5 ? 0 : b;
  }

  InvoiceStatus status(Iterable<DebtPayment> payments, {DateTime? now}) {
    final today = _day(now ?? DateTime.now());
    final due = dueDate;
    if (isEstimate) {
      if (isConverted) return InvoiceStatus.accepted;
      if (isDeclined) return InvoiceStatus.declined;
      if (due != null && due.isBefore(today)) return InvoiceStatus.expired;
      return InvoiceStatus.open;
    }
    if (isCancelled) return InvoiceStatus.cancelled;
    final left = balance(payments);
    if (left <= 0) return InvoiceStatus.paid;
    if (due != null && due.isBefore(today)) return InvoiceStatus.overdue;
    return paid(payments) > 0 ? InvoiceStatus.partlyPaid : InvoiceStatus.unpaid;
  }

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  /// The next free number for [kind], after the highest in [existing].
  static String nextNumber(InvoiceKind kind, Iterable<Invoice> existing) {
    var highest = 0;
    for (final i in existing) {
      if (i.kind != kind) continue;
      final n = int.tryParse(i.number.replaceAll(RegExp(r'[^0-9]'), ''));
      if (n != null && n > highest) highest = n;
    }
    return '${kind.prefix}-${(highest + 1).toString().padLeft(4, '0')}';
  }

  Invoice copyWith({
    InvoiceKind? kind,
    String? id,
    String? number,
    DateTime? date,
    DateTime? dueDate,
    bool clearDueDate = false,
    Customer? customer,
    bool clearCustomer = false,
    String? billToAddress,
    List<InvoiceLine>? lines,
    double? discount,
    String? notes,
    InvoiceTemplate? template,
    int? color,
    String? state,
    String? saleId,
    String? fromEstimateId,
    String? convertedToId,
    double? paidUpfront,
    String? paymentMethod,
    String? servedById,
    String? servedByName,
    DateTime? updatedAt,
  }) =>
      Invoice(
        id: id ?? this.id,
        kind: kind ?? this.kind,
        number: number ?? this.number,
        date: date ?? this.date,
        dueDate: clearDueDate ? null : dueDate ?? this.dueDate,
        customerId: clearCustomer ? null : customer?.id ?? customerId,
        customerName: clearCustomer ? '' : customer?.name ?? customerName,
        customerPhone: clearCustomer ? '' : customer?.phone ?? customerPhone,
        billToAddress: billToAddress ?? this.billToAddress,
        lines: lines ?? this.lines,
        discount: discount ?? this.discount,
        notes: notes ?? this.notes,
        template: template ?? this.template,
        color: color ?? this.color,
        state: state ?? this.state,
        saleId: saleId ?? this.saleId,
        fromEstimateId: fromEstimateId ?? this.fromEstimateId,
        convertedToId: convertedToId ?? this.convertedToId,
        paidUpfront: paidUpfront ?? this.paidUpfront,
        paymentMethod: paymentMethod ?? this.paymentMethod,
        servedById: servedById ?? this.servedById,
        servedByName: servedByName ?? this.servedByName,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'kind': kind.name,
        'number': number,
        'date': date.microsecondsSinceEpoch,
        'dueDate': dueDate?.microsecondsSinceEpoch,
        'customerId': customerId,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'billToAddress': billToAddress,
        'lines': [for (final l in lines) l.toMap()],
        'discount': discount,
        'notes': notes,
        'template': template.name,
        'color': color,
        'state': state,
        'saleId': saleId,
        'fromEstimateId': fromEstimateId,
        'convertedToId': convertedToId,
        'paidUpfront': paidUpfront,
        'paymentMethod': paymentMethod,
        'servedById': servedById,
        'servedByName': servedByName,
        'updatedAt': updatedAt.microsecondsSinceEpoch,
      };

  factory Invoice.fromMap(Map map) {
    DateTime time(dynamic v) =>
        DateTime.fromMicrosecondsSinceEpoch((v as num?)?.toInt() ?? 0);
    final due = map['dueDate'];
    return Invoice(
      id: map['id'] as String,
      kind: InvoiceKind.parse(map['kind'] as String?),
      number: map['number'] as String? ?? '',
      date: time(map['date']),
      dueDate: due is num ? time(due) : null,
      customerId: map['customerId'] as String?,
      customerName: map['customerName'] as String? ?? '',
      customerPhone: map['customerPhone'] as String? ?? '',
      billToAddress: map['billToAddress'] as String? ?? '',
      lines: [
        for (final l in (map['lines'] as List? ?? const []))
          if (l is Map) InvoiceLine.fromMap(l),
      ],
      discount: (map['discount'] as num?)?.toDouble() ?? 0,
      notes: map['notes'] as String? ?? '',
      template: InvoiceTemplate.parse(map['template'] as String?),
      color: (map['color'] as num?)?.toInt() ?? invoiceColors.first,
      state: map['state'] as String? ?? 'open',
      saleId: map['saleId'] as String?,
      fromEstimateId: map['fromEstimateId'] as String?,
      convertedToId: map['convertedToId'] as String?,
      paidUpfront: (map['paidUpfront'] as num?)?.toDouble() ?? 0,
      paymentMethod: map['paymentMethod'] as String? ?? 'Cash',
      servedById: map['servedById'] as String?,
      servedByName: map['servedByName'] as String?,
      updatedAt: time(map['updatedAt']),
    );
  }

  @override
  List<Object?> get props => [
        id,
        kind,
        number,
        date,
        dueDate,
        customerId,
        customerName,
        customerPhone,
        billToAddress,
        lines,
        discount,
        notes,
        template,
        color,
        state,
        saleId,
        fromEstimateId,
        convertedToId,
        paidUpfront,
        paymentMethod,
        servedById,
        servedByName,
        updatedAt,
      ];
}
