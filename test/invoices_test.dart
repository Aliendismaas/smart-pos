import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/customers/presentation/customers_cubit.dart';
import 'package:billing_app/features/invoices/data/invoice_service.dart';
import 'package:billing_app/features/invoices/data/invoice_store.dart';
import 'package:billing_app/features/invoices/domain/invoice.dart';
import 'package:billing_app/features/invoices/invoice_pdf.dart';
import 'package:billing_app/features/invoices/presentation/invoice_editor_page.dart';
import 'package:billing_app/features/invoices/presentation/invoice_page.dart';
import 'package:billing_app/features/invoices/presentation/invoices_cubit.dart';
import 'package:billing_app/features/invoices/presentation/invoices_page.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/sale_returns.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';
import 'package:hive/hive.dart';
import 'package:pdf/widgets.dart' as pw;

import 'support/memory_products.dart';
import 'support/sync_harness.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

class _MemorySales implements SalesRepository, ShopRepository {
  final List<SaleTransaction> sales = [];

  @override
  Future<void> saveSale(SaleTransaction transaction) async =>
      sales.add(transaction);

  @override
  Future<List<SaleTransaction>> getAllSales() async => List.of(sales);

  @override

  SalesQueries get queries => ListSales(() => List.of(sales));

  @override
  Future<Either<Failure, Shop>> getShop() async => const Right(Shop(
        name: 'Corner Store',
        addressLine1: 'Kariakoo, Dar es Salaam',
        phoneNumber: '0712 345 678',
      ));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

final _asha = Customer(
    id: 'c1',
    name: 'Asha Mollel',
    phone: '0754 111 222',
    createdAt: DateTime(2026));

const _sugar = Product(
    id: 'sugar',
    name: 'Sugar 1kg',
    barcode: '1',
    price: 3500,
    costPrice: 3000,
    stock: 20,
    trackStock: true);
const _rice = Product(
    id: 'rice',
    name: 'Rice 5kg',
    barcode: '2',
    price: 16000,
    costPrice: 14000,
    stock: 8,
    trackStock: true);

InvoiceLine _line(Product p, int q) => InvoiceLine(
    productId: p.id,
    name: p.name,
    unit: p.unit,
    price: p.price,
    quantity: q.toDouble(),
    costPrice: p.costPrice);

final _today = DateTime(2026, 12, 17, 10);

Invoice _draft(InvoiceKind kind,
        {String number = 'INV-0001',
        Customer? customer,
        double discount = 0}) =>
    Invoice.draft(
      kind: kind,
      number: number,
      now: _today,
      customer: customer,
      discount: discount,
      lines: [
        _line(_sugar, 4),
        _line(_rice, 2),
        const InvoiceLine(name: 'Delivery to Mbezi', price: 5000, quantity: 1),
      ],
    );

/// Scrolls the page until [finder] is built and on screen.
Future<void> _reveal(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200,
      scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('invoice model', () {
    test('numbers count up per kind', () {
      final a = _draft(InvoiceKind.invoice, number: 'INV-0007');
      final b = _draft(InvoiceKind.estimate, number: 'EST-0002');
      expect(Invoice.nextNumber(InvoiceKind.invoice, [a, b]), 'INV-0008');
      expect(Invoice.nextNumber(InvoiceKind.estimate, [a, b]), 'EST-0003');
      expect(Invoice.nextNumber(InvoiceKind.invoice, []), 'INV-0001');
    });

    test('totals, status and the map round trip', () {
      final inv =
          _draft(InvoiceKind.invoice, customer: _asha, discount: 1000).copyWith(
        saleId: 's1',
      );
      // 4×3,500 + 2×16,000 + 5,000 − 1,000
      expect(inv.subtotal, 51000);
      expect(inv.total, 50000);
      expect(inv.units, 7);
      expect(inv.status(const [], now: _today), InvoiceStatus.unpaid);
      final part = DebtPayment.create(
          customerId: 'c1', amount: 20000, method: 'Cash', invoiceId: inv.id);
      final other =
          DebtPayment.create(customerId: 'c1', amount: 99000, method: 'Cash');
      expect(inv.paid([part, other]), 20000,
          reason: 'only payments linked to this invoice count');
      expect(inv.status([part], now: _today), InvoiceStatus.partlyPaid);
      expect(inv.status([part], now: _today.add(const Duration(days: 15))),
          InvoiceStatus.overdue);
      final rest = DebtPayment.create(
          customerId: 'c1', amount: 30000, method: 'M-Pesa', invoiceId: inv.id);
      expect(inv.status([part, rest], now: _today), InvoiceStatus.paid);
      expect(inv.copyWith(state: 'cancelled').status(const []),
          InvoiceStatus.cancelled);

      final back = Invoice.fromMap(inv.toMap());
      expect(back, inv);
      expect(back.lines.last.isCustom, isTrue);
    });

    test('estimates open, expire, get declined or accepted', () {
      final est = _draft(InvoiceKind.estimate, number: 'EST-0001');
      expect(est.status(const [], now: _today), InvoiceStatus.open);
      expect(est.status(const [], now: _today.add(const Duration(days: 30))),
          InvoiceStatus.expired);
      expect(est.copyWith(state: 'declined').status(const []),
          InvoiceStatus.declined);
      expect(est.copyWith(convertedToId: 'x').status(const []),
          InvoiceStatus.accepted);
      expect(est.balance(const []), 0, reason: 'nothing is owed on a quote');
    });

    test('amount in words', () {
      expect(amountInWords(0), 'Zero');
      expect(amountInWords(50000), 'Fifty thousand');
      expect(amountInWords(1250750),
          'One million two hundred fifty thousand seven hundred fifty');
      expect(amountInWords(21), 'Twenty-one');
    });
  });

  group('invoice service', () {
    late _MemorySales sales;
    late MemoryProductRepository products;
    late CustomerStore customers;
    late InvoiceService service;

    setUp(() {
      sales = _MemorySales();
      products = MemoryProductRepository([_sugar, _rice]);
      customers = CustomerStore()..saveCustomer(_asha);
      service = InvoiceService(
          sales: sales, products: products, customers: customers);
    });

    double stock(String id) => products.items[id]!.stock;

    test('an unpaid invoice is a credit sale that takes stock', () async {
      final inv = await service.issue(
          _draft(InvoiceKind.invoice, customer: _asha, discount: 1000),
          paidAs: InvoicePaidAs.unpaid,
          now: _today);
      final sale = sales.sales.single;
      expect(inv.saleId, sale.id);
      expect(sale.paymentMethod, SaleTransaction.payLater);
      expect(sale.customerId, 'c1');
      expect(sale.totalAmount, 50000);
      expect(sale.discountAmount, 1000);
      expect(sale.items, hasLength(3));
      expect(stock('sugar'), 16);
      expect(stock('rice'), 6);
      expect(service.store.byId(inv.id), isNotNull);

      final account = CustomerAccount.build(
          customers.customers(), customers.payments(), sales.sales)['c1']!;
      expect(account.balance, 50000);

      await service.recordPayment(inv,
          amount: 50000, method: 'M-Pesa', now: _today);
      expect(inv.status(customers.payments(), now: _today), InvoiceStatus.paid);
      final after = CustomerAccount.build(
          customers.customers(), customers.payments(), sales.sales)['c1']!;
      expect(after.balance, 0);
    });

    test('part paid now: the rest goes on the account', () async {
      final inv = await service.issue(
          _draft(InvoiceKind.invoice, customer: _asha),
          paidAs: InvoicePaidAs.partly,
          amountPaid: 11000,
          method: 'Cash',
          now: _today);
      final payment = customers.payments().single;
      expect(payment.invoiceId, inv.id);
      expect(payment.amount, 11000);
      expect(inv.balance(customers.payments()), 40000);
      expect(inv.status(customers.payments(), now: _today),
          InvoiceStatus.partlyPaid);
    });

    test('paid invoices need no customer', () async {
      final inv = await service.issue(_draft(InvoiceKind.invoice),
          paidAs: InvoicePaidAs.paid, method: 'Mobile Money', now: _today);
      expect(sales.sales.single.paymentMethod, 'Mobile Money');
      expect(inv.paidUpfront, 51000);
      expect(inv.status(const [], now: _today), InvoiceStatus.paid);
    });

    test('refuses what can\'t be done', () async {
      expect(
          () => service.issue(_draft(InvoiceKind.invoice),
              paidAs: InvoicePaidAs.unpaid),
          throwsA(isA<InvoiceException>()));
      expect(
          () => service.issue(_draft(InvoiceKind.invoice, customer: _asha),
              paidAs: InvoicePaidAs.partly, amountPaid: 51000),
          throwsA(isA<InvoiceException>()));
      expect(
          () => service.issue(
              _draft(InvoiceKind.invoice).copyWith(lines: const []),
              paidAs: InvoicePaidAs.paid),
          throwsA(isA<InvoiceException>()));
      expect(sales.sales, isEmpty);
      expect(stock('sugar'), 20);
    });

    test('an estimate sells nothing until it is accepted', () async {
      final est = await service.saveEstimate(
          _draft(InvoiceKind.estimate, number: 'EST-0001', customer: _asha));
      expect(sales.sales, isEmpty);
      expect(stock('sugar'), 20);

      final inv =
          await service.issue(est, paidAs: InvoicePaidAs.unpaid, now: _today);
      expect(inv.kind, InvoiceKind.invoice);
      expect(inv.number, 'INV-0001');
      expect(inv.id, isNot(est.id));
      expect(inv.fromEstimateId, est.id);
      final estimate = service.store.byId(est.id)!;
      expect(estimate.convertedToId, inv.id);
      expect(estimate.status(const []), InvoiceStatus.accepted);
      expect(stock('sugar'), 16);
      expect(service.nextNumber(InvoiceKind.invoice), 'INV-0002');
    });

    test('cancelling puts stock back and takes it off the debt', () async {
      final inv = await service.issue(
          _draft(InvoiceKind.invoice, customer: _asha),
          paidAs: InvoicePaidAs.unpaid,
          now: _today);
      final cancelled = await service.cancel(inv, now: _today);
      expect(cancelled.isCancelled, isTrue);
      expect(stock('sugar'), 20);
      expect(stock('rice'), 8);
      final refund = sales.sales.last;
      expect(refund.isReturn, isTrue);
      expect(refund.returnOfId, inv.saleId);
      expect(refund.paymentMethod, SaleTransaction.payLater);
      expect(SaleReturns.status(sales.sales.first, sales.sales),
          ReturnStatus.fully);
      final account = CustomerAccount.build(
          customers.customers(), customers.payments(), sales.sales)['c1']!;
      expect(account.balance, 0);
      expect(cancelled.status(const []), InvoiceStatus.cancelled);
      expect(() => service.cancel(cancelled), throwsA(isA<InvoiceException>()));
    });

    test('details can change on a saved invoice, not the money', () async {
      final inv = await service.issue(
          _draft(InvoiceKind.invoice, customer: _asha),
          paidAs: InvoicePaidAs.unpaid,
          now: _today);
      final edited = await service.updateDetails(inv.copyWith(
        notes: 'Pay by Friday',
        billToAddress: 'Plot 4, Sinza',
        clearDueDate: true,
        discount: 50000,
      ));
      expect(edited.notes, 'Pay by Friday');
      expect(edited.billToAddress, 'Plot 4, Sinza');
      expect(edited.dueDate, isNull);
      expect(edited.total, inv.total, reason: 'the sale is already recorded');
    });

    test('the A4 PDF builds in every look', () async {
      InvoicePdf.theme = () async => pw.ThemeData.withFont(
            base: pw.Font.ttf(File('assets/fonts/Inter-Regular.ttf')
                .readAsBytesSync()
                .buffer
                .asByteData()),
            bold: pw.Font.ttf(File('assets/fonts/Inter-Bold.ttf')
                .readAsBytesSync()
                .buffer
                .asByteData()),
          );
      const shop = Shop(
        name: 'Corner Store',
        vatRegistered: true,
        tin: '123-456-789',
        lipaNumbers: {'M-Pesa': '5123456'},
      );
      final inv = _draft(InvoiceKind.invoice, customer: _asha, discount: 1000);
      for (final t in InvoiceTemplate.values) {
        final bytes =
            await InvoicePdf.build(inv.copyWith(template: t), shop, paid: 5000);
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
        if (screenshotDir.isNotEmpty) {
          File('$screenshotDir/invoice_${t.name}.pdf').writeAsBytesSync(bytes);
        }
      }
      final est = await InvoicePdf.build(
          _draft(InvoiceKind.estimate, number: 'EST-0001'), shop);
      expect(est.length, greaterThan(1000));
      if (screenshotDir.isNotEmpty) {
        File('$screenshotDir/estimate.pdf').writeAsBytesSync(est);
      }
      expect(InvoicePdf.fileName(inv), 'Invoice_INV-0001.pdf');
    });
  });

  group('sync', () {
    late FakeSyncServer server;
    late TestPhone a;
    late TestPhone b;

    setUp(() async {
      server = FakeSyncServer();
      SyncService.client = server.client;
      SyncService.autoSync = false;
      a = await TestPhone.create('inv_a');
      b = await TestPhone.create('inv_b');
      await a.open();
    });

    tearDown(() async {
      await a.destroy();
      await b.destroy();
    });

    test('invoices reach the other phone', () async {
      final r = await SyncService.register(
          serverUrl: 'http://pos.test',
          businessName: 'Duka',
          name: 'Asha',
          email: 'asha@example.com',
          password: 'secret12');
      expect(r.success, isTrue);
      final inv = _draft(InvoiceKind.invoice, customer: _asha)
          .copyWith(saleId: 's1', notes: 'Asante');
      await InvoiceStore().save(inv);
      expect(HiveDatabase.box(HiveDatabase.invoicesBoxName).get('i:${inv.id}'),
          isA<Map>());
      await SyncService.performSync();
      expect(server.row('asha@example.com', 'invoices', inv.id)!['number'],
          'INV-0001');

      await b.open();
      final login = await SyncService.connect(
          serverUrl: 'http://pos.test',
          email: 'asha@example.com',
          password: 'secret12');
      expect(login.success, isTrue);
      final there = InvoiceStore().byId(inv.id)!;
      expect(there, inv);
      expect(there.lines, hasLength(3));

      await InvoiceStore().delete(inv.id);
      await SyncService.performSync();
      await a.open();
      await SyncService.performSync();
      expect(InvoiceStore().byId(inv.id), isNull,
          reason: 'deleting an estimate reaches the other phone too');
    });
  });

  group('screens', () {
    setUpAll(loadAppFonts);
    setUp(() => StaffSession.instance.reset());

    for (final c in layoutCases) {
      testWidgets('write, save and collect an invoice: ${c.name}',
          (tester) async {
        setScreen(tester, c.size, c.scale);
        final shot = GlobalKey();
        final sales = _MemorySales();
        final products = MemoryProductRepository([_sugar, _rice]);
        final store = CustomerStore()..saveCustomer(_asha);
        final service =
            InvoiceService(sales: sales, products: products, customers: store);
        // An older estimate and a paid invoice so the list has rows.
        await service.saveEstimate(
            _draft(InvoiceKind.estimate, number: 'EST-0001', customer: _asha));
        await service.issue(_draft(InvoiceKind.invoice, number: 'INV-0001'),
            paidAs: InvoicePaidAs.paid, now: _today);
        final invoices = InvoicesCubit(service);
        final customers = CustomersCubit(store);
        final shop = ShopBloc(
          getShopUseCase: GetShopUseCase(sales),
          updateShopUseCase: UpdateShopUseCase(sales),
        )..add(LoadShopEvent());

        final router = GoRouter(
          initialLocation: '/invoices',
          routes: [
            GoRoute(
              path: '/invoices',
              builder: (_, __) => InvoicesPage(now: _today),
            ),
            GoRoute(
              path: '/invoices/new',
              builder: (_, state) =>
                  InvoiceEditorPage(args: state.extra as InvoiceEditorArgs),
            ),
            GoRoute(
              path: '/invoices/:id',
              builder: (_, state) => InvoicePage(
                  invoiceId: state.pathParameters['id']!, now: _today),
            ),
          ],
        );
        await tester.pumpWidget(MultiBlocProvider(
          providers: [
            BlocProvider.value(value: invoices),
            BlocProvider.value(value: customers),
            BlocProvider.value(value: shop),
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
        expect(find.text('Invoices'), findsWidgets);
        expect(
            find.text('INV-0001 · 17 Dec', findRichText: true), findsOneWidget);
        expectNoOverflow(tester, 'invoice list');
        await screenshot(tester, shot, 'invoices_${c.name}');

        await tester.tap(find.text('Estimates'));
        await tester.pumpAndSettle();
        expect(find.text('Asha Mollel'), findsOneWidget);
        expectNoOverflow(tester, 'estimate list');

        // A new invoice, as if from the cart: Asha, three lines.
        final draft = invoices.newDraft(
          InvoiceKind.invoice,
          now: _today,
          customer: _asha,
          lines: _draft(InvoiceKind.invoice).lines,
        );
        router.push('/invoices/new', extra: InvoiceEditorArgs(draft));
        await tester.pumpAndSettle();
        expect(find.text('INV-0002'), findsOneWidget);
        expect(find.text('Asha Mollel'), findsOneWidget);
        expectNoOverflow(tester, 'editor');
        await screenshot(tester, shot, 'invoice_editor_${c.name}');

        // Change the delivery line's price.
        final delivery = find.text('Delivery to Mbezi');
        await _reveal(tester, delivery);
        await tester.tap(delivery);
        await tester.pumpAndSettle();
        await tester.enterText(
            find.byKey(const ValueKey('line-price')), '7000');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'line sheet');
        await tester.tap(find.byKey(const ValueKey('line-save')));
        await tester.pumpAndSettle();

        final save = find.byKey(const ValueKey('save-invoice'));
        await tester.tap(save);
        await tester.pumpAndSettle();

        // Now on the saved invoice.
        expect(find.text('Invoice · Unpaid'), findsOneWidget);
        expect(sales.sales.last.totalAmount, 53000);
        expect(sales.sales.last.paymentMethod, SaleTransaction.payLater);
        expect(products.items['sugar']!.stock, 12);
        expectNoOverflow(tester, 'invoice page');
        await screenshot(tester, shot, 'invoice_${c.name}');

        final pay = find.byKey(const ValueKey('record-payment'));
        await _reveal(tester, pay);
        await tester.tap(pay);
        await tester.pumpAndSettle();
        await tester.enterText(
            find.byKey(const ValueKey('payment-amount')), '20000');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'payment sheet');
        await tester.tap(find.byKey(const ValueKey('payment-save')));
        await tester.pumpAndSettle();
        expect(store.payments().single.amount, 20000);
        await tester.drag(
            find.byType(Scrollable).first, const Offset(0, 3000));
        await tester.pumpAndSettle();
        expect(find.text('Invoice · Partly paid'), findsOneWidget);
        expect(store.payments().single.invoiceId, isNotNull);
        expectNoOverflow(tester, 'after payment');

      });
    }

    testWidgets('cashiers can\'t cancel an invoice', (tester) async {
      final sales = _MemorySales();
      final products = MemoryProductRepository([_sugar, _rice]);
      final store = CustomerStore()..saveCustomer(_asha);
      final service =
          InvoiceService(sales: sales, products: products, customers: store);
      final inv = await service.issue(
          _draft(InvoiceKind.invoice, customer: _asha),
          paidAs: InvoicePaidAs.unpaid,
          now: _today);
      StaffStore.clearMemory();
      final session = StaffSession.instance;
      final owner =
          StaffMember.create(name: 'Asha', role: StaffRole.owner, pin: '1111');
      final cashier = StaffMember.create(
          name: 'Neema', role: StaffRole.cashier, pin: '1234');
      await session.store.save(owner);
      await session.store.save(cashier);
      session.refresh();
      final invoices = InvoicesCubit(service);
      final customers = CustomersCubit(store);
      final shop = ShopBloc(
        getShopUseCase: GetShopUseCase(sales),
        updateShopUseCase: UpdateShopUseCase(sales),
      )..add(LoadShopEvent());

      Future<void> open() async {
        await tester.pumpWidget(MultiBlocProvider(
          providers: [
            BlocProvider.value(value: invoices),
            BlocProvider.value(value: customers),
            BlocProvider.value(value: shop),
          ],
          child: MaterialApp(
            key: UniqueKey(),
            home: InvoicePage(invoiceId: inv.id, now: _today),
          ),
        ));
        await tester.pumpAndSettle();
      }

      session.unlock(cashier, '1234');
      await open();
      await _reveal(tester, find.byKey(const ValueKey('record-payment')));
      expect(find.byKey(const ValueKey('cancel-invoice')), findsNothing);

      session.unlock(owner, '1111');
      await open();
      await _reveal(tester, find.byKey(const ValueKey('cancel-invoice')));
      session.reset();
      StaffStore.clearMemory();
    });
  });
}
