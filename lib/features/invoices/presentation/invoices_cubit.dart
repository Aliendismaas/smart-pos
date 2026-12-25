import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/data/hive_database.dart';
import '../../customers/domain/customer.dart';
import '../data/invoice_service.dart';
import '../domain/invoice.dart';

class InvoicesState extends Equatable {
  /// Newest first.
  final List<Invoice> invoices;

  const InvoicesState({this.invoices = const []});

  List<Invoice> of(InvoiceKind kind) =>
      invoices.where((i) => i.kind == kind).toList();

  Invoice? byId(String id) => invoices.where((i) => i.id == id).firstOrNull;

  /// The invoice made for a sale, if the sale came from one.
  Invoice? forSale(String saleId) =>
      invoices.where((i) => i.saleId == saleId).firstOrNull;

  @override
  List<Object?> get props => [invoices];
}

/// Invoices and estimates for the screens. Changes go through
/// [InvoiceService]; the list reloads after each one.
class InvoicesCubit extends Cubit<InvoicesState> {
  final InvoiceService service;

  InvoicesCubit(this.service) : super(const InvoicesState()) {
    load();
  }

  void load() {
    final all = service.store.all()
      ..sort((a, b) {
        final byDate = b.date.compareTo(a.date);
        return byDate != 0 ? byDate : b.number.compareTo(a.number);
      });
    emit(InvoicesState(invoices: all));
  }

  String nextNumber(InvoiceKind kind) => service.nextNumber(kind);

  /// A blank invoice or estimate with the shop's saved look, terms and due
  /// days. Estimates stay valid for 30 days.
  Invoice newDraft(
    InvoiceKind kind, {
    List<InvoiceLine> lines = const [],
    double discount = 0,
    Customer? customer,
    DateTime? now,
  }) =>
      Invoice.draft(
        kind: kind,
        number: nextNumber(kind),
        now: now,
        dueDays: kind == InvoiceKind.estimate ? 30 : InvoiceDefaults.dueDays,
        lines: lines,
        discount: discount,
        customer: customer,
        notes: InvoiceDefaults.terms,
        template: InvoiceDefaults.template,
        color: InvoiceDefaults.color,
      );

  Future<Invoice> saveEstimate(Invoice estimate) =>
      _then(service.saveEstimate(estimate));

  Future<Invoice> updateDetails(Invoice invoice) =>
      _then(service.updateDetails(invoice));

  Future<Invoice> issue(
    Invoice draft, {
    required InvoicePaidAs paidAs,
    String method = 'Cash',
    double amountPaid = 0,
    String? servedById,
    String? servedByName,
  }) =>
      _then(service.issue(
        draft,
        paidAs: paidAs,
        method: method,
        amountPaid: amountPaid,
        servedById: servedById,
        servedByName: servedByName,
      ));

  Future<DebtPayment> recordPayment(Invoice invoice,
          {required double amount, required String method}) =>
      _then(service.recordPayment(invoice, amount: amount, method: method));

  Future<Invoice> cancel(Invoice invoice,
          {String? servedById, String? servedByName}) =>
      _then(service.cancel(invoice,
          servedById: servedById, servedByName: servedByName));

  Future<Invoice> setDeclined(Invoice estimate, bool declined) =>
      _then(service.setDeclined(estimate, declined));

  Future<void> deleteEstimate(Invoice estimate) =>
      _then(service.deleteEstimate(estimate));

  Future<T> _then<T>(Future<T> work) async {
    try {
      return await work;
    } finally {
      load();
    }
  }
}

/// The shop's defaults for new invoices, kept in settings on this phone.
abstract final class InvoiceDefaults {
  static const templateKey = 'invoice_template';
  static const colorKey = 'invoice_color';
  static const termsKey = 'invoice_terms';
  static const dueDaysKey = 'invoice_due_days';

  static Box? get _box => HiveDatabase.isOpen(HiveDatabase.settingsBoxName)
      ? HiveDatabase.box(HiveDatabase.settingsBoxName)
      : null;

  static InvoiceTemplate get template =>
      InvoiceTemplate.parse(_box?.get(templateKey) as String?);

  static int get color =>
      (_box?.get(colorKey) as num?)?.toInt() ?? invoiceColors.first;

  static String get terms => _box?.get(termsKey) as String? ?? '';

  /// Days from the invoice date until it is due (0 = no due date).
  static int get dueDays => (_box?.get(dueDaysKey) as num?)?.toInt() ?? 14;

  static Future<void> saveLook(InvoiceTemplate template, int color) async {
    await _box?.put(templateKey, template.name);
    await _box?.put(colorKey, color);
  }

  static Future<void> saveTerms(String terms) async =>
      _box?.put(termsKey, terms.trim());
}
