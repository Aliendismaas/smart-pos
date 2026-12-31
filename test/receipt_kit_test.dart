import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/services/receipt_doc.dart';
import 'package:billing_app/core/services/receipt_pdf_service.dart';
import 'package:billing_app/core/sync/sync_collections.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/widgets/ui/app_ui.dart';
import 'package:billing_app/core/utils/printer_helper.dart';
import 'package:billing_app/core/utils/whatsapp.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/billing/presentation/pages/checkout_page.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/customers/presentation/customers_cubit.dart';
import 'package:billing_app/features/end_of_day/presentation/end_of_day_summary.dart';
import 'package:billing_app/features/inventory/data/inventory_store.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/profit_loss/profit_loss.dart';
import 'package:billing_app/features/sales/data/models/sale_item_model.dart';
import 'package:billing_app/features/sales/data/models/sale_transaction_model.dart';
import 'package:billing_app/features/sales/data/sale_return_service.dart';
import 'package:billing_app/features/sales/domain/entities/sale_charge.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/sale_returns.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/sales/presentation/pages/receipt_page.dart';
import 'package:billing_app/features/sales/presentation/pages/return_page.dart';
import 'package:billing_app/features/shop/data/models/shop_model.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:billing_app/features/shop/presentation/pages/receipt_look_page.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';
import 'package:hive/hive.dart';

import 'support/memory_products.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

class _Repo implements SalesRepository, ShopRepository {
  final List<SaleTransaction> sales;
  Shop shop = _shop;

  _Repo([List<SaleTransaction>? sales]) : sales = sales ?? [];

  @override
  Future<void> saveSale(SaleTransaction sale) async => sales.add(sale);

  @override
  Future<List<SaleTransaction>> getAllSales() async => [...sales];

  @override

  SalesQueries get queries => ListSales(() => [...sales]);

  @override
  Future<Either<Failure, Shop>> getShop() async => Right(shop);

  @override
  Future<Either<Failure, void>> updateShop(Shop value) async {
    shop = value;
    return const Right(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

class _Printer implements PrinterHelper {
  final printed = <(ReceiptDoc, int)>[];

  @override
  Future<bool> ensureConnected(String? savedMac) async => true;

  @override
  Future<bool> printReceipt(ReceiptDoc doc, {required int width}) async {
    printed.add((doc, width));
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

class _Customers extends Cubit<CustomersState> implements CustomersCubit {
  _Customers(Customer c) : super(CustomersState(customers: [c]));

  @override
  Future<void> update(Customer customer) async =>
      emit(CustomersState(customers: [customer]));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

const _shop = Shop(
  name: 'Duka la Asha',
  addressLine1: 'Kariakoo, Dar es Salaam',
  phoneNumber: '0712 345 678',
  footerText: 'Asante, karibu tena!',
  lipaNumbers: {'M-Pesa': '5123456'},
);

const _sugar = Product(
    id: 'sugar',
    name: 'Sugar',
    barcode: '1',
    price: 5000,
    costPrice: 4000,
    stock: 10,
    trackStock: true);

/// 2 sugar at 5,000, 1,000 off, plus 2,000 delivery: 11,000.
final _sale = SaleTransaction(
  id: 'aaaa1111-sale',
  dateTime: DateTime(2026, 12, 18, 9, 30),
  items: const [
    SaleItem(
        productId: 'sugar',
        productName: 'Sugar',
        price: 5000,
        quantity: 2,
        total: 10000,
        costPrice: 4000),
  ],
  discountAmount: 1000,
  charges: const [SaleCharge('Delivery', 2000)],
  totalAmount: 11000,
  customerId: 'c1',
  customerName: 'Mama Asha',
  servedByName: 'Neema',
);

BillingBloc _billing(_Repo repo,
        {MemoryProductRepository? products, PrinterHelper? printer}) =>
    BillingBloc(
      getProductByBarcodeUseCase: GetProductByBarcodeUseCase(
          products ?? MemoryProductRepository([_sugar])),
      saveSaleUseCase: SaveSaleUseCase(repo),
      adjustStockUseCase:
          AdjustStockUseCase(products ?? MemoryProductRepository([_sugar])),
      printer: printer,
    );

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 10));

List<String> _roll(ReceiptDoc doc, int width) =>
    [for (final l in receiptPrintLines(doc, width)) l.text(width)];

void main() {
  late Directory dir;

  setUpAll(() async {
    await loadAppFonts();
    dir = await Directory.systemTemp.createTemp('receipt_kit');
    Hive.init(dir.path);
    Hive.registerAdapter(ShopModelAdapter(), override: true);
    Hive.registerAdapter(SaleItemModelAdapter(), override: true);
    Hive.registerAdapter(SaleTransactionModelAdapter(), override: true);
    for (final name in [
      HiveDatabase.settingsBoxName,
      HiveDatabase.staffBoxName,
    ]) {
      await Hive.openBox(name, bytes: Uint8List(0));
    }
  });

  tearDownAll(() async {
    await Hive.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  setUp(() => StaffSession.instance.reset());
  tearDown(WhatsApp.resetOpenLink);

  group('extra charges', () {
    test('are added after the discount, and survive holding the cart',
        () async {
      final repo = _Repo();
      final bloc = _billing(repo)
        ..add(const AddProductToCartEvent(_sugar, quantity: 2))
        ..add(const ApplyDiscountEvent(10))
        ..add(const SetChargesEvent(
            [SaleCharge('Delivery', 2000), SaleCharge('Kubeba', 500)]));
      await _settle();
      expect(bloc.state.discountAmount, 1000);
      expect(bloc.state.chargesAmount, 2500);
      expect(bloc.state.totalAmount, 11500);

      bloc.add(HoldCartEvent());
      await _settle();
      expect(bloc.state.charges, isEmpty);
      final held = bloc.state.heldCarts.single;
      expect(held.total, 11500);

      bloc.add(ResumeHeldCartEvent(held.id));
      await _settle();
      expect(bloc.state.totalAmount, 11500);

      bloc.add(const CompleteSaleEvent());
      await bloc.stream.firstWhere((s) => s.saleCompleted);
      final sale = repo.sales.single;
      expect(sale.totalAmount, 11500);
      expect(sale.chargesTotal, 2500);
      expect(sale.itemsPaid, 9000);
      expect(sale.subtotal, 10000);
      expect(bloc.state.lastSale, sale);

      // The next cart starts without them.
      bloc.add(ClearCartEvent());
      await _settle();
      expect(bloc.state.charges, isEmpty);
      expect(bloc.state.lastSale, sale);
      await bloc.close();
    });

    test('count as sales and profit, not as product revenue', () {
      final day = EndOfDaySummary.compute([_sale], _sale.dateTime);
      expect(day.netSales, 11000);
      expect(day.charges, 2000);
      expect(day.profit, 9000 - 8000 + 2000);

      final month = ProfitLoss.compute(
          sales: [_sale], expenses: const [], month: _sale.dateTime);
      expect(month.sales, 11000);
      expect(month.grossProfit, 3000);

      final top = SalesState(
              queries: ListSales(() => [_sale]), selectedMonth: _sale.dateTime)
          .topProducts
          .single;
      expect(top.totalRevenue, 9000);
    });

    test('stay with the shop on a return unless given back, once', () {
      final kept = SaleReturns.build(
          sale: _sale,
          quantities: {0: 2},
          refundMethod: 'Cash',
          all: [_sale],
          id: 'r1')!;
      expect(kept.totalAmount, -9000);
      expect(kept.charges, isEmpty);
      expect(kept.subtotal, -10000);

      final given = SaleReturns.build(
          sale: _sale,
          quantities: {0: 1},
          refundMethod: 'Cash',
          all: [_sale],
          withCharges: true,
          id: 'r2')!;
      expect(given.totalAmount, -4500 - 2000);
      expect(given.itemsPaid, -4500);
      expect(given.charges, const [SaleCharge('Delivery', -2000)]);

      // Already given back: asking again adds nothing.
      final all = [_sale, given];
      expect(SaleReturns.chargesLeft(_sale, all), isEmpty);
      final rest = SaleReturns.build(
          sale: _sale,
          quantities: {0: 1},
          refundMethod: 'Cash',
          all: all,
          withCharges: true,
          id: 'r3')!;
      expect(rest.totalAmount, -4500);
      expect(SaleReturns.refunded(_sale, [...all, rest]), 11000);

      // Both cancel out in the day's figures.
      final day = EndOfDaySummary.compute(
          [_sale, given, rest].map((s) => s).toList(), _sale.dateTime);
      expect(day.orders, 1);
    });

    test('survive the phone and the server', () async {
      final box = await Hive.openBox<SaleTransactionModel>('sales');
      await box.put('a', SaleTransactionModel.fromEntity(_sale));
      await box.close();
      final back = await Hive.openBox<SaleTransactionModel>('sales');
      expect(back.get('a')!.charges, _sale.charges);

      final data = saleToSync(_sale);
      expect(data['charges'], [
        {'label': 'Delivery', 'amount': 2000.0}
      ]);
      final sales = SyncCollections.byName('sales')!;
      await sales.apply('b', {...data, 'id': 'b'});
      expect(back.get('b')!.charges, _sale.charges);
      // From a server or phone that doesn't know charges.
      await sales.apply('c', {...data, 'id': 'c'}..remove('charges'));
      expect(back.get('c')!.charges, isEmpty);
    });
  });

  group('receipt', () {
    test('every layout fits both papers and adds up', () {
      for (final layout in ReceiptLayout.values) {
        final doc =
            ReceiptDoc.of(_sale, _shop.copyWith(receiptLayout: layout.name));
        for (final paper in ReceiptPaper.values) {
          for (final l in receiptPrintLines(doc, paper.chars)) {
            final room = l.large ? paper.chars ~/ 2 : paper.chars;
            expect(l.text(paper.chars).length, lessThanOrEqualTo(room),
                reason: '${layout.name} ${paper.mm}: ${l.left}');
          }
          final text = _roll(doc, paper.chars).join('\n');
          expect(text, contains('Duka la Asha'));
          expect(text, contains('Delivery'));
          expect(text, contains('11,000'));
          expect(text, contains('Lipa M-Pesa: 5123456'));
        }
      }
      expect(_roll(ReceiptDoc.of(_sale, _shop), 32),
          contains('TOTAL (TZS)               11,000'));
    });

    test('a long refund reason stays on the paper', () {
      final refund = SaleReturns.build(
          sale: _sale,
          quantities: {0: 1},
          refundMethod: 'Cash',
          all: [_sale],
          note: 'Wrong item · the customer wanted the brown sugar instead',
          id: 'r1')!;
      final lines = _roll(ReceiptDoc.of(refund, _shop), 32);
      expect(lines.every((l) => l.length <= 32), isTrue);
      expect(lines.join(' '), contains('brown sugar instead'));
      expect(lines, contains('REFUND'));
    });

    test('long names wrap instead of being cut', () {
      expect(wrapText('Mafuta ya kupikia ya alizeti lita tano', 16),
          ['Mafuta ya', 'kupikia ya', 'alizeti lita', 'tano']);
      expect(wrapText('Abcdefghijkl', 5), ['Abcde', 'fghij', 'kl']);
      expect(wrapText('', 10), isEmpty);
    });

    test('hidden parts are left out; unknown values fall back', () {
      final doc = ReceiptDoc.of(
          _sale,
          _shop.copyWith(
            receiptLayout: 'from-a-newer-app',
            receiptHidden: ['contact', 'customer', 'servedBy', 'lipa'],
          ));
      expect(doc.layout, ReceiptLayout.classic);
      final text = _roll(doc, 48).join('\n');
      for (final gone in ['Kariakoo', '0712', 'Mama Asha', 'Neema', 'Lipa']) {
        expect(text, isNot(contains(gone)));
      }
      expect(text, contains('Asante, karibu tena!'));
    });

    test('the printer gets a start, a feed and plain text', () {
      final bytes = PrinterHelper.receiptBytes(ReceiptDoc.of(_sale, _shop), 32);
      expect(bytes.take(2), [0x1B, 0x40]);
      expect(String.fromCharCodes(bytes), contains('Duka la Asha'));
      expect(bytes.reversed.take(3), everyElement(0x0A));
    });

    test('PDF in every layout', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      for (final layout in ReceiptLayout.values) {
        final pdf = await ReceiptPdfService()
            .build(_sale, _shop.copyWith(receiptLayout: layout.name));
        expect(String.fromCharCodes(pdf.take(4)), '%PDF');
        if (screenshotDir.isNotEmpty) {
          File('$screenshotDir/receipt_${layout.name}.pdf')
              .writeAsBytesSync(pdf);
        }
      }
    });

    test('the look is saved and synced; older phones don\'t reset it',
        () async {
      final box = await Hive.openBox<ShopModel>(HiveDatabase.shopBoxName);
      final look =
          _shop.copyWith(receiptLayout: 'compact', receiptHidden: ['lipa']);
      final collection = SyncCollections.byName('shop')!;
      final data = shopToSync(look);
      await collection.apply(shopSyncId, data);
      await box.close();
      final back = await Hive.openBox<ShopModel>(HiveDatabase.shopBoxName);
      expect(back.values.single.receiptLayout, 'compact');
      expect(back.values.single.receiptHidden, ['lipa']);

      await collection.apply(
          shopSyncId,
          {...data, 'name': 'Duka Jipya'}
            ..remove('receipt_layout')
            ..remove('receipt_hidden'));
      expect(back.values.single.name, 'Duka Jipya');
      expect(back.values.single.receiptLayout, 'compact');
      expect(back.values.single.receiptHidden, ['lipa']);
    });
  });

  group('whatsapp', () {
    test('phone numbers', () {
      expect(WhatsApp.number('0712 345 678'), '255712345678');
      expect(WhatsApp.number('712345678'), '255712345678');
      expect(WhatsApp.number('+255 712-345-678'), '255712345678');
      expect(WhatsApp.number('00255712345678'), '255712345678');
      expect(WhatsApp.number('+254 712 345 678'), '254712345678');
      expect(WhatsApp.number('0712 345'), isNull);
      expect(WhatsApp.number('25571234567'), isNull);
      expect(WhatsApp.number(''), isNull);
    });

    test('the message reads like the receipt', () {
      final text = ReceiptDoc.of(_sale, _shop).toMessage();
      expect(text, startsWith('*Duka la Asha*\n'));
      expect(text, contains('2 x Sugar = TZS 10,000'));
      expect(text, contains('Discount: -TZS 1,000'));
      expect(text, contains('Delivery: TZS 2,000'));
      expect(text, contains('*Total: TZS 11,000*'));
      expect(text, endsWith('Asante, karibu tena!'));

      final link = WhatsApp.link(phone: '255712345678', text: text);
      expect(link.host, 'wa.me');
      expect(link.path, '/255712345678');
      expect(link.toString(), isNot(contains('+')));
      expect(link.queryParameters['text'], text);
    });

    test('a very long bill is shortened but keeps its total', () {
      final item = _sale.items.single;
      final long = SaleTransaction(
          id: 'long',
          dateTime: _sale.dateTime,
          items: List.filled(60, item),
          totalAmount: 600000);
      final text = ReceiptDoc.of(long, _shop).toMessage();
      expect('Sugar'.allMatches(text), hasLength(40));
      expect(text, contains('… and 20 more items'));
      expect(text, contains('TZS 600,000'));
    });
  });

  group('screens', () {
    Future<({BillingBloc billing, GlobalKey shot})> pump(
      WidgetTester tester,
      ({String name, Size size, bool dark, double scale}) c,
      _Repo repo,
      String location, {
      _Printer? printer,
      CustomersCubit? customers,
    }) async {
      setScreen(tester, c.size, c.scale);
      final products = MemoryProductRepository([_sugar]);
      final billing = _billing(repo, products: products, printer: printer);
      final shop = ShopBloc(
        getShopUseCase: GetShopUseCase(repo),
        updateShopUseCase: UpdateShopUseCase(repo),
      )..add(LoadShopEvent());
      final salesBloc = SalesBloc(
        saveSaleUseCase: SaveSaleUseCase(repo),
        getAllSalesUseCase: GetAllSalesUseCase(repo),
      )..add(LoadDashboardEvent());
      final service = SaleReturnService(
          sales: repo, products: products, inventory: InventoryStore());
      if (location == '/checkout') {
        billing.add(const AddProductToCartEvent(_sugar, quantity: 2));
      }
      await tester.pump();
      final router = GoRouter(
        initialLocation: location,
        routes: [
          GoRoute(
              path: '/scan',
              builder: (_, __) => const Scaffold(body: Text('Scan page'))),
          GoRoute(
              path: '/manage',
              builder: (_, __) => const Scaffold(body: Text('Manage page'))),
          GoRoute(path: '/checkout', builder: (_, __) => const CheckoutPage()),
          GoRoute(
              path: '/shop/receipt',
              builder: (_, __) => const ReceiptLookPage()),
          GoRoute(
            path: '/sales/receipt/:id',
            builder: (_, state) => ReceiptPage(
              saleId: state.pathParameters['id']!,
              sale: state.extra as SaleTransaction?,
              sendBill: state.uri.queryParameters['send'] == '1',
            ),
          ),
          GoRoute(
            path: '/sales/return/:id',
            builder: (_, state) => ReturnPage(
              saleId: state.pathParameters['id']!,
              sale: state.extra as SaleTransaction?,
              service: service,
            ),
          ),
        ],
      );
      final shot = GlobalKey();
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: shop),
          BlocProvider.value(value: salesBloc),
          BlocProvider.value(value: billing),
          BlocProvider.value(
              value: ProductBloc(
            getProductsUseCase: GetProductsUseCase(products),
            addProductUseCase: AddProductUseCase(products),
            updateProductUseCase: UpdateProductUseCase(products),
            deleteProductUseCase: DeleteProductUseCase(products),
          )..add(LoadProducts())),
          if (customers != null) BlocProvider.value(value: customers),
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
      return (billing: billing, shot: shot);
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> scrollTo(WidgetTester tester, Finder finder) async {
      await tester.scrollUntilVisible(finder, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
    }

    for (final c in layoutCases) {
      testWidgets('add delivery, sell, send the bill: ${c.name}',
          (tester) async {
        final repo = _Repo();
        final opened = <Uri>[];
        WhatsApp.openLink = (uri) async {
          opened.add(uri);
          return true;
        };
        final (:billing, :shot) = await pump(tester, c, repo, '/checkout');

        await scrollTo(tester, find.byKey(const ValueKey('add-charge')));
        await tap(tester, find.byKey(const ValueKey('add-charge')));
        expectNoOverflow(tester, 'charge sheet');
        await tester.enterText(
            find.byKey(const ValueKey('charge-amount')), '2,000');
        await tester.pumpAndSettle();
        await screenshot(tester, shot, 'charge_sheet_${c.name}');
        await tap(tester, find.widgetWithText(AppButton, 'Add charge'));
        expect(billing.state.charges, const [SaleCharge('Delivery', 2000)]);

        // A charge in the cashier's own words.
        await scrollTo(tester, find.byKey(const ValueKey('add-charge')));
        await tap(tester, find.byKey(const ValueKey('add-charge')));
        await tap(tester, find.byKey(const ValueKey('charge-other')));
        await tester.enterText(
            find.byKey(const ValueKey('charge-name')), 'Kubeba');
        await tester.enterText(
            find.byKey(const ValueKey('charge-amount')), '500');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'own charge');
        await tap(tester, find.widgetWithText(AppButton, 'Add charge'));
        expect(billing.state.totalAmount, 12500);
        expectNoOverflow(tester, 'cart with charges');
        await scrollTo(tester, find.byKey(const ValueKey('charge-row-1')));
        await screenshot(tester, shot, 'charge_cart_${c.name}');

        // Tap the row to take it off again.
        await tap(tester, find.byKey(const ValueKey('charge-row-1')));
        await tap(tester, find.text('Remove charge'));
        expect(billing.state.totalAmount, 12000);

        billing.add(const CompleteSaleEvent());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('Scan page'), findsOneWidget);
        expect(find.text('Send bill'), findsOneWidget);
        await screenshot(tester, shot, 'bill_offer_${c.name}');
        await tester.tap(find.text('Send bill'), warnIfMissed: false);
        await tester.pumpAndSettle();

        expect(find.text('Send on WhatsApp'), findsWidgets);
        expectNoOverflow(tester, 'send sheet');
        await tester.enterText(
            find.byKey(const ValueKey('bill-phone')), '0712');
        await tester.pumpAndSettle();
        expect(find.text('Check the phone number'), findsOneWidget);
        await tester.enterText(
            find.byKey(const ValueKey('bill-phone')), '0712 345 678');
        await tester.pumpAndSettle();
        await screenshot(tester, shot, 'bill_sheet_${c.name}');
        await tap(tester, find.text('Open WhatsApp'));
        expect(opened.single.path, '/255712345678');
        expect(opened.single.queryParameters['text'],
            contains('Delivery: TZS 2,000'));

        // Back on the receipt, with the charge listed.
        expect(find.byKey(const ValueKey('bill-phone')), findsNothing);
        await scrollTo(tester, find.text('Delivery'));
        expectNoOverflow(tester, 'receipt');
        await screenshot(tester, shot, 'bill_receipt_${c.name}');
      });

      testWidgets('choose the receipt look: ${c.name}', (tester) async {
        final repo = _Repo();
        final printer = _Printer();
        final (billing: _, :shot) =
            await pump(tester, c, repo, '/shop/receipt', printer: printer);
        expectNoOverflow(tester, 'receipt look');
        await screenshot(tester, shot, 'look_classic_${c.name}');

        for (final l in [ReceiptLayout.compact, ReceiptLayout.bold]) {
          await tap(tester, find.byKey(ValueKey('layout-${l.name}')));
          expectNoOverflow(tester, l.name);
          await screenshot(tester, shot, 'look_${l.name}_${c.name}');
        }

        expect(find.text('Mama Asha'), findsOneWidget);
        await scrollTo(tester, find.byKey(const ValueKey('show-customer')));
        await tap(tester, find.byKey(const ValueKey('show-customer')));
        expect(find.text('Mama Asha'), findsNothing);
        await screenshot(tester, shot, 'look_parts_${c.name}');

        await scrollTo(tester, find.byKey(const ValueKey('test-print')));
        await tap(tester, find.byKey(const ValueKey('paper-80')));
        expect(HiveDatabase.settingsBox.get(ReceiptPaper.settingKey), 80);
        await tap(tester, find.byKey(const ValueKey('test-print')));
        expect(printer.printed.single.$2, 48);
        expect(printer.printed.single.$1.layout, ReceiptLayout.bold);
        expectNoOverflow(tester, 'paper');
        await screenshot(tester, shot, 'look_paper_${c.name}');

        await tester.tap(find.text('Save changes'));
        await tester.pumpAndSettle();
        expect(repo.shop.receiptLayout, 'bold');
        expect(repo.shop.receiptHidden, ['customer']);
        expect(repo.shop.name, 'Duka la Asha');
        expect(find.text('Manage page'), findsOneWidget);
        await tester.runAsync(
            () => HiveDatabase.settingsBox.delete('receipt_paper_mm'));
      });

      testWidgets('give the delivery money back: ${c.name}', (tester) async {
        final repo = _Repo([_sale]);
        final (billing: _, :shot) =
            await pump(tester, c, repo, '/sales/return/${_sale.id}');
        await tap(tester, find.text('Return all'));
        expect(find.textContaining('TZS 9,000'), findsWidgets);
        await scrollTo(tester, find.byKey(const ValueKey('with-charges')));
        await tap(tester, find.byKey(const ValueKey('with-charges')));
        expect(find.textContaining('TZS 11,000'), findsWidgets);
        expectNoOverflow(tester, 'return with charges');
        await screenshot(tester, shot, 'charge_return_${c.name}');
      });
    }

    testWidgets('a known customer\'s number is filled in and kept up to date',
        (tester) async {
      final opened = <Uri>[];
      WhatsApp.openLink = (uri) async {
        opened.add(uri);
        return opened.length > 1;
      };
      final customers = _Customers(Customer(
          id: 'c1',
          name: 'Mama Asha',
          phone: '0754 111 222',
          createdAt: DateTime(2026)));
      await pump(
          tester, layoutCases[1], _Repo([_sale]), '/sales/receipt/${_sale.id}',
          customers: customers);
      await tester.tap(find.byKey(const ValueKey('send-whatsapp')));
      await tester.pumpAndSettle();
      expect(find.text('0754 111 222'), findsOneWidget);
      expect(find.byKey(const ValueKey('bill-remember')), findsNothing);

      // WhatsApp missing: say so and stay.
      await tap(tester, find.text('Open WhatsApp'));
      expect(opened.single.path, '/255754111222');
      expect(find.text('Could not open WhatsApp. Is it installed?'),
          findsOneWidget);

      await tester.enterText(
          find.byKey(const ValueKey('bill-phone')), '0655 000 111');
      await tester.pumpAndSettle();
      expect(find.text('Save this number for Mama Asha'), findsOneWidget);
      await tap(tester, find.text('Open WhatsApp'));
      expect(opened.last.path, '/255655000111');
      expect(customers.state.customers.single.phone, '0655 000 111');
      expect(find.byKey(const ValueKey('bill-phone')), findsNothing);
    });
  });
}
