import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/customer_store.dart';
import '../domain/customer.dart';

class CustomersState extends Equatable {
  /// Sorted by name.
  final List<Customer> customers;
  final List<DebtPayment> payments;

  const CustomersState({this.customers = const [], this.payments = const []});

  Customer? byId(String? id) =>
      id == null ? null : customers.where((c) => c.id == id).firstOrNull;

  @override
  List<Object?> get props => [customers, payments];
}

/// The shop's customers and the payments they made towards credit.
/// Balances come from [CustomerAccount.build] together with the sales.
class CustomersCubit extends Cubit<CustomersState> {
  final CustomerStore _store;

  CustomersCubit([CustomerStore? store])
      : _store = store ?? CustomerStore(),
        super(const CustomersState()) {
    load();
  }

  void load() {
    final customers = _store.customers()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    emit(CustomersState(customers: customers, payments: _store.payments()));
  }

  /// Adds a customer and returns it (e.g. to attach to the cart).
  Future<Customer> add(String name, {String phone = ''}) async {
    final customer = Customer.create(name: name, phone: phone);
    await _store.saveCustomer(customer);
    load();
    return customer;
  }

  /// Adds several at once, e.g. from the phone's contacts.
  Future<List<Customer>> addAll(
      List<({String name, String phone})> people) async {
    final added = [
      for (final p in people) Customer.create(name: p.name, phone: p.phone),
    ];
    for (final c in added) {
      await _store.saveCustomer(c);
    }
    load();
    return added;
  }

  Future<void> update(Customer customer) async {
    await _store.saveCustomer(customer);
    load();
  }

  /// Removes the customer and their payments. Their sales stay, with the
  /// name saved on each sale.
  Future<void> delete(String id) async {
    await _store.deleteCustomer(id);
    load();
  }

  Future<DebtPayment> recordPayment({
    required String customerId,
    required double amount,
    required String method,
    String note = '',
    DateTime? time,
    String? invoiceId,
  }) async {
    final payment = DebtPayment.create(
      customerId: customerId,
      amount: amount,
      method: method,
      note: note,
      time: time,
      invoiceId: invoiceId,
    );
    await _store.savePayment(payment);
    load();
    return payment;
  }

  Future<void> deletePayment(String id) async {
    await _store.deletePayment(id);
    load();
  }
}
