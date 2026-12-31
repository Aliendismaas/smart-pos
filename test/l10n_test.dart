import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/config/routes/app_routes.dart';
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/l10n/l10n.dart';
import 'package:billing_app/core/l10n/sw.dart';
import 'package:billing_app/core/services/receipt_doc.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/features/accounts/account_store.dart';
import 'package:billing_app/features/accounts/money_account.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/billing/presentation/pages/checkout_page.dart';
import 'package:billing_app/features/invoices/presentation/invoice_editor_page.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/customers/presentation/customers_cubit.dart';
import 'package:billing_app/features/expenses/presentation/expense_types.dart';
import 'package:billing_app/features/inventory/domain/stock_move.dart';
import 'package:billing_app/features/inventory/presentation/inventory_cubit.dart';
import 'package:billing_app/features/invoices/data/invoice_service.dart';
import 'package:billing_app/features/invoices/domain/invoice.dart';
import 'package:billing_app/features/invoices/invoice_pdf.dart';
import 'package:billing_app/features/invoices/presentation/invoices_cubit.dart';
import 'package:billing_app/features/onboarding/onboarding.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/product/presentation/product_catalog.dart';
import 'package:billing_app/features/sales/domain/entities/sale_charge.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/sale_returns.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/sales/presentation/sales_overview.dart';
import 'package:billing_app/features/settings/domain/repositories/printer_repository.dart';
import 'package:billing_app/features/settings/presentation/bloc/printer_bloc.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:billing_app/features/subscription/subscription.dart';
import 'package:billing_app/features/workers/work_store.dart';
import 'package:billing_app/features/workers/worker.dart';
import 'package:billing_app/features/help/tips.dart';
import 'package:billing_app/features/loyalty/loyalty.dart';
import 'package:billing_app/features/reminders/reminders.dart';
import 'package:billing_app/features/safety/activity_log.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/memory_expenses.dart';
import 'support/memory_products.dart';
import 'support/sync_harness.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

/// The English keys of every tr('…') and trn(n, '…', '…') in lib/.
Map<String, String> _keysInCode() {
  final keys = <String, String>{};
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart') && !f.path.endsWith('.g.dart'));
  for (final file in files) {
    if (file.path.replaceAll('\\', '/').contains('core/l10n/')) continue;
    final src = file.readAsStringSync();
    for (final m in RegExp(r'\b(trn?)\(').allMatches(src)) {
      var i = m.end;
      if (m.group(1) == 'trn') {
        // Skip the count: up to the first comma outside brackets.
        var depth = 0;
        for (; i < src.length; i++) {
          final c = src[i];
          if ('([{'.contains(c)) depth++;
          if (')]}'.contains(c)) depth--;
          if (c == ',' && depth == 0) break;
        }
        i++;
      }
      for (var arg = 0; arg < (m.group(1) == 'trn' ? 2 : 1); arg++) {
        final (text, end) = _literals(src, i);
        if (text != null) keys[text] = file.path;
        i = end;
        while (i < src.length && src[i] != ',' && src[i] != ')') {
          i++;
        }
        i++;
      }
    }
  }
  return keys;
}

/// Adjacent plain string literals starting at [i], joined; null when the
/// argument isn't one (a variable or an interpolated string).
(String?, int) _literals(String src, int i) {
  final out = StringBuffer();
  var found = false;
  while (true) {
    while (i < src.length && ' \t\r\n'.contains(src[i])) {
      i++;
    }
    if (i >= src.length || (src[i] != "'" && src[i] != '"')) break;
    final quote = src[i++];
    while (src[i] != quote) {
      if (src[i] == '\\') {
        final next = src[i + 1];
        out.write(switch (next) { 'n' => '\n', 't' => '\t', _ => next });
        i += 2;
      } else {
        if (src[i] == r'$') return (null, i);
        out.write(src[i++]);
      }
    }
    i++;
    found = true;
  }
  return (found ? out.toString() : null, i);
}

Set<String> _placeholders(String s) =>
    {for (final m in RegExp(r'\{(\w+)\}').allMatches(s)) m.group(1)!};

class _Repos implements SalesRepository, ShopRepository, PrinterRepository {
  final List<SaleTransaction> sales;

  _Repos(this.sales);

  @override
  Future<List<SaleTransaction>> getAllSales() async => sales;

  @override

  SalesQueries get queries => ListSales(() => sales);

  @override
  Future<void> saveSale(SaleTransaction sale) async => sales.add(sale);

  @override
  Future<Either<Failure, Shop>> getShop() async => const Right(Shop(
        name: 'Duka la Mama Neema',
        phoneNumber: '0712 345 678',
        addressLine1: 'Kariakoo, Dar es Salaam',
      ));

  @override
  String? getSavedPrinterName() => null;

  @override
  String? getSavedPrinterMac() => null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

final _now = DateTime.now();

final _products = [
  const Product(
      id: 'p1',
      name: 'Sukari 1kg',
      barcode: '6201',
      price: 3500,
      costPrice: 3000,
      stock: 2,
      trackStock: true,
      category: 'Sugar & salt'),
  const Product(
      id: 'p2',
      name: 'Mchele wa Mbeya 5kg',
      barcode: '6202',
      price: 16000,
      costPrice: 14000,
      stock: 0,
      trackStock: true,
      unit: 'Kg'),
  const Product(id: 'p3', name: 'Vocha 1000', barcode: '6203', price: 1000),
];

SaleTransaction _sale(String id, Duration ago, String method,
        {String? customerId, String? customerName}) =>
    SaleTransaction(
      id: id,
      dateTime: _now.subtract(ago),
      items: const [
        SaleItem(
            productId: 'p1',
            productName: 'Sukari 1kg',
            price: 3500,
            quantity: 2,
            total: 7000,
            costPrice: 3000),
      ],
      totalAmount: 7000,
      discountAmount: 0,
      paymentMethod: method,
      customerId: customerId,
      customerName: customerName,
    );

void main() {
  tearDown(() => L10n.use(AppLanguage.en));

  group('dictionary', () {
    test('every text in the app has Swahili', () {
      final keys = _keysInCode();
      expect(keys.length, greaterThan(1000));
      final missing = [
        for (final e in keys.entries)
          if (!swahili.containsKey(e.key)) '${e.value}: ${e.key}',
      ];
      expect(missing, isEmpty);
    });

    test('placeholders are the same in both languages', () {
      final wrong = [
        for (final e in swahili.entries)
          if (!_placeholders(e.key).containsAll(_placeholders(e.value)) ||
              !_placeholders(e.value).containsAll(_placeholders(e.key)))
            e.key,
      ];
      expect(wrong, isEmpty);
    });

    test('built-in names and labels all have Swahili', () async {
      await L10n.use(AppLanguage.sw);
      L10n.missing.clear();
      final shown = [
        for (final u in builtInUnits) unitLabel(u.name),
        for (final t in ExpenseTypes.defaults) trData(t.name),
        for (final b in BusinessTypes.all) ...[b.label, ...b.localCategories],
        for (final m in [
          'Cash',
          'Mobile Money',
          'Card',
          'Bank transfer',
          SaleTransaction.payLater,
        ])
          paymentLabel(m),
        for (final k in StockMoveKind.values) k.label,
        for (final r in ReturnReason.values) r.label,
        for (final p in SalesPeriod.values) p.label,
        for (final r in StaffRole.values) ...[r.label, r.description],
        for (final k in InvoiceKind.values) k.label,
        for (final s in InvoiceStatus.values) s.label,
        for (final t in InvoiceTemplate.values) t.label,
        for (final l in ReceiptLayout.values) ...[l.label, l.description],
        for (final p in ReceiptPart.values) p.label,
        for (final c in SaleCharge.common) trData(c),
        for (final k in ReminderKind.values) k.label,
        for (final k in ActivityKind.values) k.label,
      ];
      expect(L10n.missing, isEmpty);
      for (final m in ['Cash', 'Card', 'Bank transfer', 'Pay later']) {
        expect(shown, isNot(contains(m)), reason: '$m should be in Swahili');
      }
      expect(unitLabel('Piece'), 'Kipande');
      expect(paymentLabel('Mobile Money'), 'Pesa ya simu');
      expect(trData('My own type'), 'My own type',
          reason: "the shop's own names stay as typed");
    });

    test('tr fills placeholders and falls back to English', () async {
      await L10n.use(AppLanguage.sw);
      expect(tr('{name} owes {amount}', {'name': 'Asha', 'amount': 'TZS 500'}),
          'Asha anadaiwa TZS 500');
      expect(trn(1, '{n} product', '{n} products'), 'bidhaa 1');
      expect(tr('Not a key yet'), 'Not a key yet');
      await L10n.use(AppLanguage.en);
      expect(trn(2, '{n} product', '{n} products'), '2 products');
    });

    test('amounts in Swahili words', () {
      expect(amountInSwahili(0), 'sifuri');
      expect(amountInSwahili(15000), 'elfu kumi na tano');
      expect(amountInSwahili(2500), 'elfu mbili, mia tano');
      expect(
          amountInSwahili(1250000), 'milioni moja, laki mbili na elfu hamsini');
      expect(amountInSwahili(678), 'mia sita sabini na nane');
      expect(amountInSwahili(605), 'mia sita na tano');
      expect(amountInSwahili(300021), 'laki tatu, ishirini na moja');
    });
  });

  group('screens in Swahili', () {
    late Directory hiveDir;

    setUpAll(() async {
      await loadAppFonts();
      hiveDir = await Directory.systemTemp.createTemp('l10n_test');
      Hive.init(hiveDir.path);
      final empty = Uint8List(0);
      for (final name in [
        HiveDatabase.settingsBoxName,
        HiveDatabase.syncQueueBoxName,
        HiveDatabase.dayBookBoxName,
        HiveDatabase.customersBoxName,
        HiveDatabase.inventoryBoxName,
        HiveDatabase.staffBoxName,
        HiveDatabase.invoicesBoxName,
        HiveDatabase.safetyBoxName,
      ]) {
        await Hive.openBox(name, bytes: empty);
      }
    });

    tearDownAll(() async {
      await Hive.close();
      await hiveDir.delete(recursive: true);
    });

    setUp(() => StaffSession.instance.reset());

    for (final c in [layoutCases.first, layoutCases.last]) {
      testWidgets('every screen fits: ${c.name}', (tester) async {
        setScreen(tester, c.size, c.scale);
        await tester.runAsync(() => L10n.use(AppLanguage.sw));
        L10n.missing.clear();

        final asha = Customer(
            id: 'c1',
            name: 'Asha Mollel',
            phone: '0754 111 222',
            createdAt: _now);
        final customers = CustomerStore()..saveCustomer(asha);
        final repos = _Repos([
          _sale('aaaa1111-0000', const Duration(minutes: 5), 'Cash'),
          _sale('bbbb2222-0000', const Duration(minutes: 3), 'Mobile Money'),
          _sale('cccc3333-0000', const Duration(minutes: 1),
              SaleTransaction.payLater,
              customerId: 'c1', customerName: 'Asha Mollel'),
        ]);
        final products = MemoryProductRepository(_products);
        final invoiceService = InvoiceService(
            sales: repos, products: products, customers: customers);
        final estimate = Invoice.draft(
          kind: InvoiceKind.estimate,
          number: 'EST-0001',
          now: _now,
          customer: asha,
          lines: const [
            InvoiceLine(name: 'Kupeleka Mbezi', price: 5000, quantity: 1),
          ],
        );
        await tester.runAsync(() => invoiceService.saveEstimate(estimate));

        // One person to pay, with an advance, and money moved to the bank.
        WorkStore.now = () => _now;
        addTearDown(() => WorkStore.now = DateTime.now);
        await tester.runAsync(() async {
          final neema = Worker(
              id: 'w1',
              name: 'Neema Mwakalinga',
              phone: '0712 345 678',
              rates: const {
                '2026-01': PayRate(PayKind.monthly, 310000),
              },
              leaveDays: 2,
              joinedOn: DateTime(2026, 1, 5),
              createdAt: DateTime(2026, 1, 5));
          await Tips.start();
          await LoyaltyStore.saveRules(const LoyaltyRules(on: true));
          await LoyaltyStore.give(asha, 120, note: 'Zawadi');
          await WorkStore.saveWorker(neema);
          await WorkStore.mark(neema, _now, DayStatus.half);
          await WorkStore.adjust(neema, _now, -5000, note: 'Glasi');
          await AccountStore.transfer(
              MoneyAccount.main.first, MoneyAccount.main.last, 250000,
              time: _now);
        });

        final router = buildAppRouter(
            initialLocation: '/home',
            navigatorKey: GlobalKey<NavigatorState>());
        // Every layout problem on every screen, with the widget that
        // caused it, instead of stopping at the first one.
        final problems = <String>[];
        final onError = FlutterError.onError;
        FlutterError.onError = (details) {
          final where = RegExp(r'lib/[\w/]+\.dart:\d+')
              .firstMatch(details.toString())
              ?.group(0);
          problems.add('${router.state.uri}: ${details.exceptionAsString()}'
              ' (${where ?? '?'})');
        };
        addTearDown(() => FlutterError.onError = onError);
        void check(String where) {
          final error = tester.takeException();
          if (error != null) problems.add('$where: $error');
        }

        final shot = GlobalKey();
        await tester.pumpWidget(MultiBlocProvider(
          providers: [
            BlocProvider(
                create: (_) => ProductBloc(
                      getProductsUseCase: GetProductsUseCase(products),
                      addProductUseCase: AddProductUseCase(products),
                      updateProductUseCase: UpdateProductUseCase(products),
                      deleteProductUseCase: DeleteProductUseCase(products),
                    )..add(LoadProducts())),
            BlocProvider(
                create: (_) => SalesBloc(
                      saveSaleUseCase: SaveSaleUseCase(repos),
                      getAllSalesUseCase: GetAllSalesUseCase(repos),
                    )..add(LoadDashboardEvent())),
            BlocProvider(
                create: (_) => ShopBloc(
                      getShopUseCase: GetShopUseCase(repos),
                      updateShopUseCase: UpdateShopUseCase(repos),
                    )..add(LoadShopEvent())),
            BlocProvider(create: (_) => PrinterBloc(repository: repos)),
            BlocProvider(
                create: (_) => BillingBloc(
                      getProductByBarcodeUseCase:
                          GetProductByBarcodeUseCase(products),
                      saveSaleUseCase: SaveSaleUseCase(repos),
                      adjustStockUseCase: AdjustStockUseCase(products),
                    )),
            BlocProvider(create: (_) => CustomersCubit(customers)),
            BlocProvider(create: (_) => memoryExpenseBloc()),
            BlocProvider(create: (_) => InventoryCubit(products: products)),
            BlocProvider(create: (_) => InvoicesCubit(invoiceService)),
          ],
          child: RepaintBoundary(
            key: shot,
            child: ValueListenableBuilder<AppLanguage>(
              valueListenable: L10n.language,
              builder: (context, language, _) => MaterialApp.router(
                debugShowCheckedModeBanner: false,
                theme: AppTheme.lightTheme,
                locale: language.locale,
                supportedLocales: [
                  for (final l in AppLanguage.values) l.locale,
                ],
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                routerConfig: router,
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();

        // Three days of trial left: Home shows the reminder.
        await tester.runAsync(() => SubscriptionStore.save(
            FakeSyncServer.subscriptionJson(now: DateTime.now(), days: 3)));
        final screens = [
          '/home',
          '/products',
          '/sales',
          '/manage',
          '/checkout',
          '/products/add',
          '/products/view/p1',
          '/products/view/p1/food',
          '/products/edit/p1',
          '/products/labels',
          '/end-of-day',
          '/shop/receipt',
          '/inventory/expiry',
          '/customers',
          '/customers/c1',
          '/sales/receipt/cccc3333-0000',
          '/sales/return/aaaa1111-0000',
          '/invoices',
          '/invoices/${estimate.id}',
          '/dashboard',
          '/expenses',
          '/expenses/add',
          '/inventory',
          '/inventory/receive',
          '/inventory/count',
          '/inventory/alerts',
          '/inventory/history',
          '/inventory/orders',
          '/inventory/orders/new',
          '/inventory/places',
          '/inventory/places/shop',
          '/inventory/move',
          '/inventory/import',
          '/profit-loss',
          '/shop',
          '/staff',
          '/workers',
          '/workers/edit',
          '/workers/w1',
          '/workers/edit/w1',
          '/my-attendance',
          '/accounts',
          '/accounts/cash',
          '/subscription',
          '/loyalty',
          '/catalogue',
          '/reminders',
          '/reminders/settings',
          '/settings',
          '/help',
          '/about',
          '/businesses',
          '/businesses/new',
          '/recycle-bin',
          '/activity',
          '/export',
          '/connect',
          '/welcome',
        ];
        for (final path in screens) {
          router.go(path);
          await tester.pumpAndSettle();
          check(path);
          final name = path.substring(1).replaceAll('/', '_');
          await screenshot(tester, shot, 'sw_${name}_${c.name}');
          // The bottom of long screens too.
          final list = find.byType(Scrollable);
          if (list.evaluate().isNotEmpty) {
            await tester.drag(list.first, const Offset(0, -3000));
            await tester.pumpAndSettle();
            check('$path (bottom)');
            await screenshot(tester, shot, 'sw_${name}_end_${c.name}');
          }
        }

        // The cart with something in it: every way to pay and all four
        // actions, then the items go over to an estimate.
        router.go('/checkout');
        await tester.pumpAndSettle();
        tester.element(find.byType(CheckoutPage)).read<BillingBloc>()
          ..add(AddProductToCartEvent(_products.first))
          ..add(SetCustomerEvent(asha));
        await tester.pumpAndSettle();
        check('/checkout (filled)');
        await screenshot(tester, shot, 'sw_cart_${c.name}');
        final makeEstimate = find.byKey(const ValueKey('make-estimate'));
        await tester.scrollUntilVisible(makeEstimate, 200,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        for (final key in ['hold-sale', 'make-invoice', 'clear-cart']) {
          if (find.byKey(ValueKey(key)).evaluate().isEmpty) {
            problems.add('/checkout: no $key');
          }
        }
        check('/checkout (filled, bottom)');
        await screenshot(tester, shot, 'sw_cart_end_${c.name}');
        await tester.ensureVisible(makeEstimate);
        await tester.pumpAndSettle();
        await tester.tap(makeEstimate);
        await tester.pumpAndSettle();
        check('estimate from the cart');
        await screenshot(tester, shot, 'sw_cart_estimate_${c.name}');
        FlutterError.onError = onError;
        expect(find.byType(InvoiceEditorPage), findsOneWidget);
        expect(find.textContaining('Valid until'), findsNothing);
        await tester.scrollUntilVisible(
            find.textContaining(_products.first.name), 200,
            scrollable: find
                .descendant(
                    of: find.byType(InvoiceEditorPage),
                    matching: find.byType(Scrollable))
                .first);
        await tester.runAsync(SubscriptionStore.clear);
        expect(problems, isEmpty);
        expect(L10n.missing, isEmpty,
            reason: 'English text shown without a Swahili entry');
        await tester.pumpWidget(const SizedBox());
      });
    }
  });
}
