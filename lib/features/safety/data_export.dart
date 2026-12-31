import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:intl/intl.dart';

import '../../core/data/hive_database.dart';
import '../../core/l10n/l10n.dart';
import '../../core/services/xlsx.dart';
import '../accounts/account_store.dart';
import '../accounts/pages/account_ui.dart';
import '../customers/data/customer_store.dart';
import '../customers/domain/customer.dart';
import '../inventory/data/inventory_store.dart';
import '../inventory/domain/stock_move.dart';
import '../inventory/domain/stock_places.dart';
import '../invoices/data/invoice_store.dart';
import '../workers/pages/work_ui.dart';
import '../workers/pay_statement.dart';
import '../workers/work_store.dart';
import '../sales/data/app_sales.dart';

/// How far back an export goes.
enum ExportPeriod {
  thisMonth('This month'),
  lastMonth('Last month'),
  thisYear('This year'),
  all('Everything');

  final String _label;

  const ExportPeriod(this._label);

  String get label => tr(_label);

  /// First moment in, first moment out (null = no limit).
  (DateTime?, DateTime?) range(DateTime now) => switch (this) {
        thisMonth => (DateTime(now.year, now.month), null),
        lastMonth => (
            DateTime(now.year, now.month - 1),
            DateTime(now.year, now.month)
          ),
        thisYear => (DateTime(now.year), null),
        all => (null, null),
      };
}

/// The shop's records as one Excel file, for the owner or an accountant.
abstract final class DataExport {
  /// Builds the file off the main thread (replaced in tests).
  static Future<Uint8List> Function(List<XlsxSheet> sheets) encode = _encode;

  static Future<Uint8List> _encode(List<XlsxSheet> sheets) =>
      compute(Xlsx.encode, sheets);

  static Future<Uint8List> create(ExportPeriod period, {DateTime? now}) =>
      encode(sheets(period, now: now));

  static String fileName(ExportPeriod period, {DateTime? now}) {
    final today = now ?? DateTime.now();
    final tag = switch (period) {
      ExportPeriod.thisMonth => DateFormat('yyyy-MM').format(today),
      ExportPeriod.lastMonth =>
        DateFormat('yyyy-MM').format(DateTime(today.year, today.month - 1)),
      ExportPeriod.thisYear => '${today.year}',
      ExportPeriod.all => DateFormat('yyyy-MM-dd').format(today),
    };
    return 'trezora-$tag.xlsx';
  }

  /// Products, customers and suppliers are always complete; the rest is
  /// what happened in [period], newest first.
  static List<XlsxSheet> sheets(ExportPeriod period, {DateTime? now}) {
    final (from, to) = period.range(now ?? DateTime.now());
    bool inside(DateTime t) =>
        (from == null || !t.isBefore(from)) && (to == null || t.isBefore(to));

    final products = HiveDatabase.productBox.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final sold = AppSales.queries;
    final sales = [
      ...(from == null && to == null
          ? sold.all()
          : sold.between(from ?? DateTime(1970), to ?? DateTime(9999))),
    ]..sort((a, b) => b.dateTime.compareTo(a.dateTime));
    final customerStore = CustomerStore();
    final customers = customerStore.customers()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final allPayments = customerStore.payments();
    final payments = allPayments.where((p) => inside(p.time)).toList()
      ..sort((a, b) => b.time.compareTo(a.time));
    final accounts =
        CustomerAccount.build(customers, allPayments, sold.withCustomer());
    final names = {for (final c in customers) c.id: c.name};
    final expenses = HiveDatabase.expensesBox.values
        .where((e) => inside(e.dateTime))
        .toList()
      ..sort((a, b) => b.dateTime.compareTo(a.dateTime));
    final inventory = InventoryStore();
    final moves = inventory.moves().where((m) => inside(m.time)).toList()
      ..sort((a, b) => b.time.compareTo(a.time));
    final invoices = InvoiceStore().all().where((i) => inside(i.date)).toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    final workers = WorkStore.workers();
    final workerNames = {for (final w in workers) w.id: w.name};
    final attendance = WorkStore.attendance()
        .where((a) => inside(a.day))
        .toList()
      ..sort((a, b) => b.day.compareTo(a.day));
    final accountNames = {
      for (final a in AccountStore.accounts()) a.id: a.name,
    };
    final entries =
        AccountStore.entries().where((e) => inside(e.time)).toList();

    final sale = tr('Sale');
    final refund = tr('Refund');
    return [
      XlsxSheet(tr('Sales'), [
        tr('Date'),
        tr('Receipt'),
        tr('Type'),
        tr('Customer'),
        tr('Served by'),
        tr('Paid by'),
        tr('Discount'),
        tr('Extra charges'),
        tr('Total'),
        tr('Cost'),
        tr('Note'),
      ], [
        for (final s in sales)
          [
            s.dateTime,
            s.receiptNumber,
            s.isReturn ? refund : sale,
            s.customerName,
            s.servedByName,
            paymentLabel(s.paymentMethod),
            s.discountAmount,
            s.chargesTotal,
            s.totalAmount,
            s.items.fold<double>(0, (sum, i) => sum + i.costPrice * i.quantity),
            s.returnOfReceipt == null
                ? ''
                : tr('Refund of {receipt}', {'receipt': s.returnOfReceipt}),
          ],
      ]),
      XlsxSheet(tr('Items sold'), [
        tr('Date'),
        tr('Receipt'),
        tr('Product'),
        tr('Quantity'),
        tr('Unit'),
        tr('Price'),
        tr('Total'),
        tr('Cost price'),
      ], [
        for (final s in sales)
          for (final i in s.items)
            [
              s.dateTime,
              s.receiptNumber,
              i.productName,
              i.quantity,
              i.unit.isEmpty ? '' : unitLabel(i.unit),
              i.price,
              i.total,
              // 0 means it wasn't known when the item was sold.
              i.costPrice == 0 ? null : i.costPrice,
            ],
      ]),
      XlsxSheet(tr('Products'), [
        tr('Name'),
        tr('Barcode'),
        tr('Category'),
        tr('Unit'),
        tr('Price'),
        tr('Wholesale price'),
        tr('Cost price'),
        tr('Stock'),
        tr('Stock value'),
      ], [
        for (final p in products)
          [
            p.name,
            p.barcode,
            trData(p.category),
            unitLabel(p.unit),
            p.price,
            p.wholesalePrice == 0 ? null : p.wholesalePrice,
            p.costPrice == 0 ? null : p.costPrice,
            p.trackStock ? p.stock : null,
            p.trackStock ? p.stock * p.costPrice : null,
          ],
      ]),
      XlsxSheet(tr('Stock changes'), [
        tr('Date'),
        tr('Product'),
        tr('Type'),
        tr('Quantity'),
        tr('Place'),
        tr('Cost price'),
        tr('Supplier'),
        tr('Expiry date'),
        tr('Note'),
      ], [
        for (final m in moves)
          [
            m.time,
            m.productName,
            m.kind.label,
            m.kind == StockMoveKind.moved ? m.movedQuantity : m.quantity,
            m.kind == StockMoveKind.moved
                ? '${StockPlace.label(m.placeName)} → '
                    '${StockPlace.label(m.toPlaceName)}'
                : StockPlace.label(m.placeName),
            m.unitCost,
            m.supplierName,
            m.expiry == null
                ? null
                : DateFormat('yyyy-MM-dd').format(m.expiry!),
            m.note,
          ],
      ]),
      XlsxSheet(tr('Expenses'), [
        tr('Date'),
        tr('Name'),
        tr('Type'),
        tr('Amount'),
        tr('Paid by'),
        tr('Note'),
      ], [
        for (final e in expenses)
          [
            e.dateTime,
            e.title,
            trData(e.category),
            e.amount,
            paymentLabel(e.paidBy),
            e.description,
          ],
      ]),
      XlsxSheet(tr('Customers'), [
        tr('Name'),
        tr('Phone'),
        tr('Total bought'),
        tr('Owes'),
        tr('Added on'),
      ], [
        for (final c in customers)
          [
            c.name,
            c.phone,
            accounts[c.id]?.totalSpent ?? 0,
            accounts[c.id]?.balance ?? 0,
            c.createdAt,
          ],
      ]),
      XlsxSheet(tr('Credit payments'), [
        tr('Date'),
        tr('Customer'),
        tr('Amount'),
        tr('Paid by'),
        tr('Note'),
      ], [
        for (final p in payments)
          [
            p.time,
            names[p.customerId] ?? '',
            p.amount,
            paymentLabel(p.method),
            p.note,
          ],
      ]),
      XlsxSheet(tr('Invoices'), [
        tr('Number'),
        tr('Type'),
        tr('Date'),
        tr('Due date'),
        tr('Customer'),
        tr('Total'),
        tr('Still to pay'),
        tr('Status'),
      ], [
        for (final i in invoices)
          [
            i.number,
            i.kind.label,
            i.date,
            i.dueDate,
            i.customerName,
            i.total,
            i.balance(allPayments),
            i.status(allPayments, now: now).label,
          ],
      ]),
      if (workers.isNotEmpty) ...[
        XlsxSheet(tr('Attendance'), [
          tr('Date'),
          tr('Name'),
          tr('Attendance'),
          tr('Clocked in'),
          tr('Clocked out'),
          tr('Hours'),
        ], [
          for (final a in attendance)
            [
              DateFormat('yyyy-MM-dd').format(a.day),
              workerNames[a.workerId] ?? '',
              a.status.label,
              a.inAt,
              a.outAt,
              a.worked == null
                  ? null
                  : (a.worked!.inMinutes / 6).roundToDouble() / 10,
            ],
        ]),
        XlsxSheet(tr('Workers'), [
          tr('Name'),
          tr('Phone'),
          tr('Pay'),
          tr('Joined on'),
          tr('Last day'),
          tr('Left to pay'),
        ], [
          for (final w in workers)
            [
              w.name,
              w.phone,
              rateLabel(w.rateFor(now ?? DateTime.now())),
              w.joinedOn,
              w.leftOn,
              PayStatement.compute(
                worker: w,
                month: now ?? DateTime.now(),
                attendance: WorkStore.attendance(),
                adjustments: WorkStore.adjustments(),
                payments: HiveDatabase.expensesBox.values,
              ).owed,
            ],
        ]),
      ],
      if (entries.isNotEmpty)
        XlsxSheet(tr('Cash & bank'), [
          tr('Date'),
          tr('Type'),
          tr('Account'),
          tr('To'),
          tr('Amount'),
          tr('Note'),
        ], [
          for (final e in entries)
            [
              e.time,
              entryLabel(e.kind),
              accountNames[e.accountId] ?? '',
              accountNames[e.toId] ?? '',
              e.amount,
              e.note,
            ],
        ]),
      XlsxSheet(tr('Suppliers'), [
        tr('Name'),
        tr('Phone'),
      ], [
        for (final s in inventory.suppliers()) [s.name, s.phone],
      ]),
    ];
  }
}
