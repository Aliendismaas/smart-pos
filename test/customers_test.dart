import 'dart:typed_data';

import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/widgets/ui/app_ui.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/billing/presentation/pages/checkout_page.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/customers/presentation/customers_cubit.dart';
import 'package:billing_app/features/customers/presentation/pages/customers_page.dart';
import 'package:billing_app/features/end_of_day/data/day_book.dart';
import 'package:billing_app/features/end_of_day/presentation/end_of_day_summary.dart';
import 'package:billing_app/features/end_of_day/presentation/pages/end_of_day_page.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/repositories/product_repository.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/sales/presentation/sales_overview.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/memory_expenses.dart';
import 'support/ui_harness.dart';

class _Repos implements ProductRepository, SalesRepository, ShopRepository {
  final sales = <SaleTransaction>[];

  @override
  Future<Either<Failure, List<Product>>> getProducts() async =>
      const Right([_soap, _rice]);

  @override
  Future<void> saveSale(SaleTransaction transaction) async =>
      sales.add(transaction);

  @override
  Future<List<SaleTransaction>> getAllSales() async => sales;

  @override
  Future<Either<Failure, Shop>> getShop() async =>
      const Right(Shop(name: 'Duka la Mama'));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

const _soap = Product(id: 'soap', name: 'Soap', barcode: '1', price: 5000);
const _rice = Product(id: 'rice', name: 'Rice', barcode: '2', price: 3000);

final _day = DateTime(2026, 12, 10, 18);

SaleTransaction _sale(String id, double total,
        {String method = 'Cash', String? customer, DateTime? at}) =>
    SaleTransaction(
      id: id,
      dateTime: at ?? DateTime(2026, 12, 10, 10),
      items: [
        SaleItem(
          productId: 'soap',
          productName: 'Soap',
          price: total,
          quantity: 1,
          total: total,
        ),
      ],
      totalAmount: total,
      paymentMethod: method,
      customerId: customer,
      customerName: customer == null ? null : 'Name of $customer',
    );

BillingBloc _billing(_Repos repos) => BillingBloc(
      getProductByBarcodeUseCase: GetProductByBarcodeUseCase(repos),
      saveSaleUseCase: SaveSaleUseCase(repos),
      adjustStockUseCase: AdjustStockUseCase(repos),
    );

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Scrolls the page down until [finder] is on screen.
Future<void> _see(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200,
      scrollable: find
          .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down)
          .first);
  await tester.pumpAndSettle();
}

Future<void> _top(WidgetTester tester) async {
  await tester.fling(find.byType(ListView).first, const Offset(0, 3000), 3000);
  await tester.pumpAndSettle();
}

void _clearSnacks(WidgetTester tester) => tester
    .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
    .clearSnackBars();

/// The text field whose label is [label].
Finder _field(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byType(TextField),
    );

void main() {
  group('accounts', () {
    final asha = Customer(
        id: 'a', name: 'Asha', phone: '0712', createdAt: DateTime(2026));
    final juma = Customer(id: 'j', name: 'Juma', createdAt: DateTime(2026));

    test('balance is credit sales minus payments', () {
      final accounts = CustomerAccount.build(
        [asha, juma],
        [
          DebtPayment(
              id: 'p1',
              customerId: 'a',
              amount: 4000,
              method: 'Cash',
              time: DateTime(2026, 12, 11)),
        ],
        [
          _sale('s1', 10000, method: SaleTransaction.payLater, customer: 'a'),
          _sale('s2', 2000, customer: 'a', at: DateTime(2026, 12, 12)),
          _sale('s3', 500),
        ],
      );
      final a = accounts['a']!;
      expect(a.onCredit, 10000);
      expect(a.paid, 4000);
      expect(a.balance, 6000);
      expect(a.totalSpent, 12000);
      expect(a.sales.map((s) => s.id), ['s2', 's1']);
      expect(a.lastActivity, DateTime(2026, 12, 12));
      expect(accounts['j']!.balance, 0);
      expect(accounts['j']!.lastActivity, isNull);
    });

    test('customers and payments survive a restart', () async {
      final box = await Hive.openBox('customers_store', bytes: Uint8List(0));
      final store = CustomerStore(box);
      await store.saveCustomer(asha);
      await store.savePayment(DebtPayment(
          id: 'p1',
          customerId: 'a',
          amount: 1500,
          method: 'Mobile Money',
          time: DateTime(2026, 12, 11, 9, 30),
          note: 'M-Pesa'));

      final again = CustomerStore(box);
      expect(again.customers(), [asha]);
      expect(again.payments().single.amount, 1500);
      expect(again.payments().single.note, 'M-Pesa');
      expect(again.payments().single.time, DateTime(2026, 12, 11, 9, 30));

      await again.deleteCustomer('a');
      expect(again.customers(), isEmpty);
      await box.close();
    });

    test('cubit adds, renames, records and deletes', () async {
      final cubit = CustomersCubit(CustomerStore());
      final b = await cubit.add(' Zawadi ', phone: ' 0755 ');
      await cubit.add('amina');
      expect(b.name, 'Zawadi');
      expect(b.phone, '0755');
      expect(cubit.state.customers.map((c) => c.name), ['amina', 'Zawadi']);

      await cubit.update(b.copyWith(name: 'Zawadi M'));
      expect(cubit.state.byId(b.id)!.name, 'Zawadi M');

      final p = await cubit.recordPayment(
          customerId: b.id, amount: 3000, method: 'Cash');
      expect(cubit.state.payments, [p]);
      await cubit.deletePayment(p.id);
      expect(cubit.state.payments, isEmpty);

      await cubit.recordPayment(customerId: b.id, amount: 1, method: 'Cash');
      await cubit.delete(b.id);
      expect(cubit.state.byId(b.id), isNull);
      // Their payments go with them.
      expect(cubit.state.payments, isEmpty);
      await cubit.close();
    });
  });

  group('pay later in reports', () {
    final sales = [
      _sale('s1', 10000),
      _sale('s2', 8000, method: SaleTransaction.payLater, customer: 'a'),
    ];

    test('sales tab: credit is not collected, customers are searchable', () {
      final o = SalesOverview.compute(
          sales: sales, period: SalesPeriod.today, now: _day);
      expect(o.collected, 10000);
      expect(o.onCredit, 8000);
      expect(o.orders, 2);
      expect(o.averageBill, 9000);
      expect(o.payments.map((p) => p.method),
          ['Cash', 'Mobile money', 'Pay later']);

      final found = SalesOverview.compute(
          sales: sales,
          period: SalesPeriod.today,
          query: 'name of a',
          now: _day);
      expect(found.shownCount, 1);
      expect(found.days.single.sales.single.id, 's2');
    });

    test('end of day: credit paid back in cash goes in the drawer', () {
      final summary = EndOfDaySummary.compute(sales, _day, debtPayments: [
        DebtPayment(
            id: 'p1',
            customerId: 'a',
            amount: 3000,
            method: 'Cash',
            time: DateTime(2026, 12, 10, 15)),
        DebtPayment(
            id: 'p2',
            customerId: 'a',
            amount: 2000,
            method: 'Mobile Money',
            time: DateTime(2026, 12, 10, 16)),
        // Another day: left out.
        DebtPayment(
            id: 'p3',
            customerId: 'a',
            amount: 900,
            method: 'Cash',
            time: DateTime(2026, 12, 9, 16)),
      ]);
      expect(summary.netSales, 18000);
      expect(summary.onCredit, 8000);
      expect(summary.cashSales, 10000);
      expect(summary.debtPaidCash, 3000);
      expect(summary.debtPaidTotal, 5000);

      final record = DayRecord(day: _day, openingFloat: 5000);
      expect(summary.expectedCash(record), 18000);

      final report = endOfDayReport(record: record, summary: summary);
      expect(report, contains('Pay later: TZS 8,000'));
      expect(report, contains('Credit paid back: TZS 5,000'));
      expect(report, contains('Credit paid back in cash: TZS 3,000'));
      expect(report, contains('Expected in drawer: TZS 18,000'));
    });
  });

  group('cart', () {
    test('pay later needs a customer, and keeps it on the sale', () async {
      final repos = _Repos();
      final bloc = _billing(repos)..add(const AddProductToCartEvent(_soap));
      await Future<void>.delayed(Duration.zero);

      final errors = <String>[];
      final sub = bloc.stream.listen((s) {
        if (s.error != null) errors.add(s.error!);
      });
      bloc.add(
          const CompleteSaleEvent(paymentMethod: SaleTransaction.payLater));
      await Future<void>.delayed(Duration.zero);
      expect(errors, ['Choose a customer for Pay later']);
      expect(repos.sales, isEmpty);

      final asha = Customer.create(name: 'Asha');
      bloc.add(SetCustomerEvent(asha));
      bloc.add(
          const CompleteSaleEvent(paymentMethod: SaleTransaction.payLater));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final sale = repos.sales.single;
      expect(sale.isPayLater, isTrue);
      expect(sale.customerId, asha.id);
      expect(sale.customerName, 'Asha');
      expect(sale.totalAmount, 5000);

      // A cleared cart forgets the customer.
      bloc.add(ClearCartEvent());
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.customer, isNull);
      await sub.cancel();
      await bloc.close();
    });

    test('a held sale keeps its customer', () async {
      final bloc = _billing(_Repos());
      final asha = Customer.create(name: 'Asha');
      bloc
        ..add(const AddProductToCartEvent(_soap))
        ..add(SetCustomerEvent(asha))
        ..add(HoldCartEvent());
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.customer, isNull);
      expect(bloc.state.heldCarts.single.customer, asha);

      bloc.add(ResumeHeldCartEvent(bloc.state.heldCarts.single.id));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.customer, asha);

      bloc.add(const SetCustomerEvent(null));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.customer, isNull);
      await bloc.close();
    });
  });

  group('screens', () {
    setUpAll(loadAppFonts);

    for (final c in layoutCases) {
      testWidgets('sell on credit and get paid back: ${c.name}',
          (tester) async {
        setScreen(tester, c.size, c.scale);

        final repos = _Repos();
        final shopBloc = ShopBloc(
          getShopUseCase: GetShopUseCase(repos),
          updateShopUseCase: UpdateShopUseCase(repos),
        )..add(LoadShopEvent());
        final productBloc = ProductBloc(
          getProductsUseCase: GetProductsUseCase(repos),
          addProductUseCase: AddProductUseCase(repos),
          updateProductUseCase: UpdateProductUseCase(repos),
          deleteProductUseCase: DeleteProductUseCase(repos),
        )..add(LoadProducts());
        final salesBloc = SalesBloc(
          saveSaleUseCase: SaveSaleUseCase(repos),
          getAllSalesUseCase: GetAllSalesUseCase(repos),
        );
        final customers = CustomersCubit(CustomerStore());
        final billing = _billing(repos)
          ..add(const AddProductToCartEvent(_soap))
          ..add(const UpdateQuantityEvent('soap', 2));
        final dayBox = await tester.runAsync(
            () => Hive.openBox('cust_day_${c.name}', bytes: Uint8List(0)));

        final router = GoRouter(
          initialLocation: '/scan',
          routes: [
            GoRoute(
              path: '/scan',
              builder: (context, _) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => context.push('/checkout'),
                    child: const Text('Open cart'),
                  ),
                ),
              ),
            ),
            GoRoute(
                path: '/checkout', builder: (_, __) => const CheckoutPage()),
            GoRoute(
              path: '/customers',
              builder: (_, __) => const CustomersPage(),
              routes: [
                GoRoute(
                  path: ':id',
                  builder: (_, s) => CustomerPage(
                    customerId: s.pathParameters['id']!,
                    now: DateTime.now(),
                  ),
                ),
              ],
            ),
            GoRoute(
              path: '/end-of-day',
              builder: (_, __) => EndOfDayPage(store: DayBookStore(dayBox)),
            ),
          ],
        );
        final shot = GlobalKey();
        await tester.pumpWidget(MultiBlocProvider(
          providers: [
            BlocProvider.value(value: shopBloc),
            BlocProvider.value(value: productBloc),
            BlocProvider.value(value: salesBloc),
            BlocProvider.value(value: billing),
            BlocProvider.value(value: customers),
            BlocProvider(create: (_) => memoryExpenseBloc()),
          ],
          child: RepaintBoundary(
            key: shot,
            child: MaterialApp.router(
              debugShowCheckedModeBanner: false,
              theme: c.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              routerConfig: router,
            ),
          ),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open cart'));
        await tester.pumpAndSettle();

        // The cart offers an optional customer.
        expect(find.text('Add customer'), findsOneWidget);
        expect(find.text('Optional'), findsOneWidget);

        // Pay later without a customer asks for one.
        await tester.scrollUntilVisible(find.text('Pay later'), 150,
            scrollable: find
                .byWidgetPredicate((w) =>
                    w is Scrollable && w.axisDirection == AxisDirection.right)
                .last);
        await _tap(tester, find.text('Pay later'));
        expect(find.text('Pay later TZS 10,000'), findsOneWidget);
        await _see(
            tester, find.text('Pay later: choose who is buying on credit.'));
        expectNoOverflow(tester, 'cart pay later');
        await screenshot(tester, shot, 'cust_cart_paylater_${c.name}');

        await _tap(tester, find.text('Pay later TZS 10,000'));
        expect(find.text('Select customer'), findsOneWidget);
        expect(find.text('No customers yet. Add one to sell on credit.'),
            findsOneWidget);
        expectNoOverflow(tester, 'picker empty');

        await _tap(tester, find.text('New customer'));
        await tester.enterText(_field('Name'), 'Mama Asha');
        await tester.enterText(_field('Phone (optional)'), '0712 345 678');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'new customer form');
        await screenshot(tester, shot, 'cust_new_${c.name}');
        final addCustomer = find.widgetWithText(AppButton, 'Add customer');
        await tester.ensureVisible(addCustomer);
        await tester.pumpAndSettle();
        await tester.tap(addCustomer);
        // A short "done" card confirms the sale, then fades away.
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.text("Added to Mama Asha's balance"), findsOneWidget);
        expect(find.text('TZS 10,000'), findsWidgets);
        await tester.pumpAndSettle();
        expect(find.text("Added to Mama Asha's balance"), findsNothing);

        // Picking the new customer records the sale on credit.
        expect(find.text('Open cart'), findsOneWidget);
        final asha = customers.state.customers.single;
        expect(asha.name, 'Mama Asha');
        expect(asha.phone, '0712 345 678');
        final sale = repos.sales.single;
        expect(sale.isPayLater, isTrue);
        expect(sale.customerId, asha.id);
        expect(sale.totalAmount, 10000);
        _clearSnacks(tester);
        await tester.pumpAndSettle();

        // The next sale: the picker shows what she owes.
        billing.add(const AddProductToCartEvent(_rice));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open cart'));
        await tester.pumpAndSettle();
        await _tap(tester, find.text('Add customer'));
        expect(find.text('TZS 10,000'), findsOneWidget);
        expectNoOverflow(tester, 'picker');
        await screenshot(tester, shot, 'cust_picker_${c.name}');
        await tester.enterText(find.byType(TextField).last, '0712345');
        await tester.pumpAndSettle();
        expect(find.text('Mama Asha'), findsOneWidget);
        await tester.enterText(find.byType(TextField).last, 'juma');
        await tester.pumpAndSettle();
        expect(find.text('No customer matches "juma".'), findsOneWidget);
        await tester.enterText(find.byType(TextField).last, 'asha');
        await tester.pumpAndSettle();
        await _tap(tester, find.text('Mama Asha'));

        expect(find.text('Mama Asha'), findsOneWidget);
        expect(find.text('0712 345 678'), findsOneWidget);
        expect(find.text('Owes TZS 10,000'), findsOneWidget);
        expectNoOverflow(tester, 'cart with customer');
        await screenshot(tester, shot, 'cust_cart_customer_${c.name}');
        // Paying now (cash) still links the sale to her.
        await _tap(tester, find.text('Collect TZS 3,000'));
        expect(repos.sales.last.customerId, asha.id);
        expect(repos.sales.last.isPayLater, isFalse);
        _clearSnacks(tester);
        await tester.pumpAndSettle();

        // Customers list.
        router.push('/customers');
        await tester.pumpAndSettle();
        expect(find.text('Owed to you'), findsOneWidget);
        expect(find.text('TZS 10,000'), findsNWidgets(2));
        expectNoOverflow(tester, 'customers');
        await screenshot(tester, shot, 'cust_list_${c.name}');
        await tester.enterText(find.byType(TextField), 'zzz');
        await tester.pumpAndSettle();
        expect(find.text('Nothing matches'), findsOneWidget);
        await tester.enterText(find.byType(TextField), '');
        await tester.pumpAndSettle();

        // Her page.
        await _tap(tester, find.text('Mama Asha'));
        expect(find.text('Owes you'), findsOneWidget);
        expectNoOverflow(tester, 'customer');
        await screenshot(tester, shot, 'cust_detail_${c.name}');
        await _see(tester, find.text('Paid sale'));
        // The stats tile and the credit sale in the history.
        expect(find.text('Bought on credit'), findsNWidgets(2));
        await _see(
            tester, find.text("Customers who owe money can't be deleted."));
        await _top(tester);

        // She pays 4,000 by mobile money.
        await _tap(tester, find.widgetWithText(AppButton, 'Record payment'));
        expect(find.text('Mama Asha owes TZS\u00A010,000'), findsOneWidget);
        await tester.enterText(_field('Amount paid'), '4000');
        await tester.pumpAndSettle();
        await _tap(tester, find.text('Mobile money'));
        expectNoOverflow(tester, 'record payment');
        await screenshot(tester, shot, 'cust_payment_${c.name}');
        await _tap(
            tester, find.widgetWithText(AppButton, 'Record payment').last);
        expect(find.text('Payment of TZS 4,000 recorded'), findsOneWidget);
        _clearSnacks(tester);
        await tester.pumpAndSettle();
        expect(find.text('TZS 6,000'), findsOneWidget);
        await tester.scrollUntilVisible(find.text('Paid · Mobile money'), 200,
            scrollable: find.byType(Scrollable).last);
        expect(find.text('Paid · Mobile money'), findsOneWidget);
        await tester.drag(find.byType(Scrollable).last, const Offset(0, 5000));
        await tester.pumpAndSettle();
        expect(customers.state.payments.single.method, 'Mobile Money');

        // Paying too much is allowed, with a warning; then she pays the rest
        // in cash.
        await _tap(tester, find.widgetWithText(AppButton, 'Record payment'));
        expect(find.text('6,000'), findsOneWidget);
        await tester.enterText(_field('Amount paid'), '7000');
        await tester.pumpAndSettle();
        expect(
            find.text(
                "That's more than they owe. The extra is kept as credit."),
            findsOneWidget);
        await tester.enterText(_field('Amount paid'), '6000');
        await tester.pumpAndSettle();
        await _tap(
            tester, find.widgetWithText(AppButton, 'Record payment').last);
        _clearSnacks(tester);
        await tester.pumpAndSettle();
        expect(find.text('All paid up'), findsOneWidget);

        // End of day: the cash paid back is expected in the drawer.
        router.push('/end-of-day');
        await tester.pumpAndSettle();
        await _see(tester, find.text('Credit paid back'));
        expect(find.text('TZS 6,000 in cash'), findsOneWidget);
        await _see(tester, find.text('Credit paid back in cash'));
        expectNoOverflow(tester, 'end of day');
        await screenshot(tester, shot, 'cust_eod_${c.name}');
        router.pop();
        await tester.pumpAndSettle();

        // Deleting a payment puts it back on her balance.
        await _see(tester, find.text('Paid · Cash'));
        await _tap(tester, find.text('Paid · Cash'));
        expect(find.text('Delete this payment?'), findsOneWidget);
        await _tap(tester, find.text('Delete payment'));
        await _top(tester);
        expect(find.text('Owes you'), findsOneWidget);
        expect(find.text('TZS 6,000'), findsOneWidget);
        await customers.recordPayment(
            customerId: asha.id, amount: 6000, method: 'Cash');
        await tester.pumpAndSettle();

        // Rename, then delete.
        await _tap(tester, find.byTooltip('Edit customer'));
        await tester.enterText(_field('Name'), 'Mama Asha Juma');
        await tester.pumpAndSettle();
        await _tap(tester, find.text('Save changes'));
        expect(find.text('Mama Asha Juma'), findsOneWidget);
        await _see(tester, find.text('Delete customer'));
        await _tap(tester, find.text('Delete customer'));
        await _tap(tester, find.text('Delete customer').last);
        expect(find.text('No customers yet'), findsOneWidget);
        expect(customers.state.customers, isEmpty);
        // Her sales stay.
        expect(repos.sales, hasLength(2));
        expectNoOverflow(tester, 'customers empty');

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() async {
          await billing.close();
          await customers.close();
          await salesBloc.close();
          await productBloc.close();
          await shopBloc.close();
          await dayBox!.close();
        });
      });
    }
  });
}
