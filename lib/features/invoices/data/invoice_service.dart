import 'package:uuid/uuid.dart';

import '../../customers/data/customer_store.dart';
import '../../customers/domain/customer.dart';
import '../../loyalty/loyalty.dart';
import '../../product/domain/repositories/product_repository.dart';
import '../../sales/data/sale_return_service.dart';
import '../../sales/domain/entities/sale_item.dart';
import '../../sales/domain/entities/sale_points.dart';
import '../../sales/domain/entities/sale_transaction.dart';
import '../../sales/domain/repositories/sales_repository.dart';
import '../domain/invoice.dart';
import 'invoice_store.dart';
import '../../../core/l10n/l10n.dart';

class InvoiceException implements Exception {
  final String message;

  const InvoiceException(this.message);

  @override
  String toString() => message;
}

/// How an invoice is paid when it is saved.
enum InvoicePaidAs { unpaid, partly, paid }

/// Saves estimates, and turns invoices into sales: stock goes out, the
/// sale counts in reports, and what isn't paid goes on the customer's
/// account. Later payments are customer payments linked to the invoice.
class InvoiceService {
  final InvoiceStore store;
  final SalesRepository _sales;
  final ProductRepository _products;
  final CustomerStore _customers;
  final SaleReturnService _returns;

  InvoiceService({
    required SalesRepository sales,
    required ProductRepository products,
    InvoiceStore? store,
    CustomerStore? customers,
    SaleReturnService? returns,
  })  : store = store ?? InvoiceStore(),
        _sales = sales,
        _products = products,
        _customers = customers ?? CustomerStore(),
        _returns =
            returns ?? SaleReturnService(sales: sales, products: products);

  String nextNumber(InvoiceKind kind) => Invoice.nextNumber(kind, store.all());

  Future<Invoice> saveEstimate(Invoice estimate, {DateTime? now}) async {
    if (!estimate.isEstimate) {
      throw InvoiceException(tr('Only estimates are saved this way.'));
    }
    if (estimate.lines.isEmpty) {
      throw InvoiceException(tr('Add at least one item.'));
    }
    final saved = estimate.copyWith(updatedAt: now ?? DateTime.now());
    await store.save(saved);
    return saved;
  }

  /// Saves details of an invoice that don't change the money: due date,
  /// address, notes and look.
  Future<Invoice> updateDetails(Invoice invoice, {DateTime? now}) async {
    final current = store.byId(invoice.id);
    if (current == null) throw InvoiceException(tr('Invoice not found.'));
    final saved = current.copyWith(
      dueDate: invoice.dueDate,
      clearDueDate: invoice.dueDate == null,
      billToAddress: invoice.billToAddress,
      notes: invoice.notes,
      template: invoice.template,
      color: invoice.color,
      updatedAt: now ?? DateTime.now(),
    );
    await store.save(saved);
    return saved;
  }

  /// Records the sale for [draft] and saves it as an invoice.
  ///
  /// [paidAs] unpaid or partly needs a customer: the rest goes on their
  /// account. For partly, [amountPaid] is taken now by [method].
  Future<Invoice> issue(
    Invoice draft, {
    required InvoicePaidAs paidAs,
    String method = 'Cash',
    double amountPaid = 0,
    String? servedById,
    String? servedByName,
    DateTime? now,
  }) async {
    if (draft.lines.isEmpty) {
      throw InvoiceException(tr('Add at least one item.'));
    }
    if (paidAs != InvoicePaidAs.paid && draft.customerId == null) {
      throw InvoiceException(
          tr('Choose who the invoice is for, so it can go on their account.'));
    }
    final total = draft.total;
    if (paidAs == InvoicePaidAs.partly &&
        (amountPaid <= 0 || amountPaid >= total)) {
      throw InvoiceException(
          tr('Enter an amount paid that is less than the total.'));
    }
    final at = now ?? DateTime.now();
    final invoice = draft.copyWith(
      kind: InvoiceKind.invoice,
      number: draft.isEstimate ? nextNumber(InvoiceKind.invoice) : null,
      // The invoice made from an estimate gets its own id.
      id: draft.isEstimate ? const Uuid().v4() : null,
      fromEstimateId: draft.isEstimate ? draft.id : null,
    );

    final discount = invoice.discount > invoice.subtotal
        ? invoice.subtotal
        : invoice.discount;
    final earned = invoice.customerId == null
        ? 0
        : LoyaltyStore.rules.pointsFor(
            total,
            paidAs == InvoicePaidAs.paid ? method : SaleTransaction.payLater);
    final sale = SaleTransaction(
      id: const Uuid().v4(),
      dateTime: at,
      items: [
        for (final l in invoice.lines)
          SaleItem(
            productId: l.productId,
            productName: l.name,
            price: l.price,
            quantity: l.quantity,
            total: l.total,
            costPrice: l.costPrice,
            unit: l.unit,
            perUnit: l.perUnit,
          ),
      ],
      totalAmount: total,
      discountAmount: discount,
      paymentMethod:
          paidAs == InvoicePaidAs.paid ? method : SaleTransaction.payLater,
      points: earned == 0 ? null : SalePoints(earned: earned),
      customerId: invoice.customerId,
      customerName: invoice.customerName.isEmpty ? null : invoice.customerName,
      servedById: servedById,
      servedByName: servedByName,
    );
    await _sales.saveSale(sale);
    for (final l in invoice.lines) {
      if (l.isCustom) continue;
      final result = await _products.adjustStock(l.productId, -l.stockUnits);
      result.fold((f) => throw InvoiceException(f.message), (_) {});
    }

    final saved = invoice.copyWith(
      saleId: sale.id,
      paidUpfront: paidAs == InvoicePaidAs.paid ? total : 0,
      paymentMethod: method,
      servedById: servedById,
      servedByName: servedByName,
      updatedAt: at,
    );
    await store.save(saved);
    if (paidAs == InvoicePaidAs.partly) {
      await _customers.savePayment(DebtPayment.create(
        customerId: saved.customerId!,
        amount: amountPaid,
        method: method,
        note: tr('Invoice {number}', {'number': saved.number}),
        time: at,
        invoiceId: saved.id,
      ));
    }
    if (draft.isEstimate) {
      await store.save(draft.copyWith(convertedToId: saved.id, updatedAt: at));
    }
    return saved;
  }

  /// A payment towards [invoice]; it lowers the customer's balance too.
  Future<DebtPayment> recordPayment(
    Invoice invoice, {
    required double amount,
    required String method,
    DateTime? now,
  }) async {
    final customerId = invoice.customerId;
    if (customerId == null) {
      throw InvoiceException(tr('This invoice has no customer.'));
    }
    if (amount <= 0) throw InvoiceException(tr('Enter an amount.'));
    final payment = DebtPayment.create(
      customerId: customerId,
      amount: amount,
      method: method,
      note: tr('Invoice {number}', {'number': invoice.number}),
      time: now,
      invoiceId: invoice.id,
    );
    await _customers.savePayment(payment);
    return payment;
  }

  /// Cancels an invoice: every item comes back into stock and the sale is
  /// reversed the way it was paid (off the debt for unpaid invoices).
  Future<Invoice> cancel(
    Invoice invoice, {
    String? servedById,
    String? servedByName,
    DateTime? now,
  }) async {
    if (invoice.isEstimate || invoice.isCancelled) {
      throw InvoiceException(tr('Only open invoices can be cancelled.'));
    }
    final all = await _sales.getAllSales();
    final sale = all.where((s) => s.id == invoice.saleId).firstOrNull;
    if (sale == null) {
      throw InvoiceException(
          tr('The sale for this invoice isn\'t on this phone yet.'));
    }
    try {
      await _returns.record(
        sale: sale,
        quantities: {
          for (var i = 0; i < sale.items.length; i++) i: sale.items[i].quantity,
        },
        refundMethod: sale.paymentMethod,
        backInStock: true,
        note: tr('Invoice {number} cancelled', {'number': invoice.number}),
        servedById: servedById,
        servedByName: servedByName,
        now: now,
      );
    } on ReturnException catch (e) {
      // Already returned in full: just mark the invoice.
      if (!e.nothingLeft) {
        throw InvoiceException(e.message);
      }
    }
    final saved =
        invoice.copyWith(state: 'cancelled', updatedAt: now ?? DateTime.now());
    await store.save(saved);
    return saved;
  }

  Future<Invoice> setDeclined(Invoice estimate, bool declined,
      {DateTime? now}) async {
    final saved = estimate.copyWith(
        state: declined ? 'declined' : 'open',
        updatedAt: now ?? DateTime.now());
    await store.save(saved);
    return saved;
  }

  Future<void> deleteEstimate(Invoice estimate) async {
    if (!estimate.isEstimate) {
      throw InvoiceException(tr('Invoices can be cancelled, not deleted.'));
    }
    await store.delete(estimate.id);
  }
}
