import 'package:flutter_test/flutter_test.dart';
import 'package:billing_app/features/billing/presentation/pages/checkout_page.dart';
import 'package:billing_app/features/billing/presentation/pages/scan_page.dart';
import 'package:billing_app/features/product/presentation/pages/product_list_page.dart';
import 'package:billing_app/features/settings/presentation/pages/settings_page.dart';
import 'package:billing_app/features/sales/presentation/pages/dashboard_page.dart';
import 'package:billing_app/features/expenses/presentation/pages/expense_list_page.dart';
import 'package:billing_app/features/expenses/presentation/pages/add_expense_page.dart';

void main() {
  test('Sanity check and compilation validation', () {
    expect(CheckoutPage, isNotNull);
    expect(ScanPage, isNotNull);
    expect(ProductListPage, isNotNull);
    expect(SettingsPage, isNotNull);
    expect(DashboardPage, isNotNull);
    expect(ExpenseListPage, isNotNull);
    expect(AddExpensePage, isNotNull);
  });
}
