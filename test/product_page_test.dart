import 'dart:io';

import 'package:billing_app/config/routes/app_routes.dart';
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/services/label_service.dart';
import 'package:billing_app/core/sync/sync_collections.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/inventory/presentation/inventory_cubit.dart';
import 'package:billing_app/features/inventory/presentation/pages/stock_history_page.dart';
import 'package:billing_app/features/product/data/models/product_model.dart';
import 'package:billing_app/features/product/domain/entities/food_label.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/product/presentation/pages/food_label_page.dart';
import 'package:billing_app/features/product/presentation/pages/print_labels_page.dart';
import 'package:billing_app/features/product/presentation/pages/product_form_page.dart';
import 'package:billing_app/features/product/presentation/pages/product_list_page.dart';
import 'package:billing_app/features/product/presentation/pages/product_page.dart';
import 'package:billing_app/features/product/presentation/product_sales.dart';
import 'package:billing_app/features/product/presentation/widgets/print_product_label.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/settings/domain/repositories/printer_repository.dart';
import 'package:billing_app/features/settings/presentation/bloc/printer_bloc.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/memory_products.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

const _food = FoodLabel(
  veg: true,
  netQuantity: '250 g',
  shelfLifeDays: 5,
  ingredients: 'Wheat flour, sugar, butter, milk solids, eggs, baking powder',
  allergens: 'Wheat, milk, eggs',
  storage: 'Keep in a cool, dry place',
  nutrition: {'energy': 410.5, 'protein': 6, 'sodium': 120},
);

final _products = [
  const Product(
      id: 'cosmo',
      name: 'Cosmo',
      barcode: '6294015113075',
      price: 500,
      unit: 'Bottle'),
  Product(
      id: 'cake',
      name: 'Azam Premium Chocolate Celebration Cake Extra Large',
      barcode: '2000000000008',
      price: 1250000,
      costPrice: 900000,
      stock: 3,
      trackStock: true,
      reorderLevel: 4,
      wholesalePrice: 1100000,
      mrp: 1300000,
      packName: 'Box',
      packSize: 6,
      shelf: 'Fridge 2',
      category: 'Cakes & pastries',
      description: 'Made every morning. Order a day before for big parties.',
      addedAt: DateTime(2026, 12, 13, 9),
      foodLabel: _food),
];

SaleItem _item(String id, double qty, double price, {double perUnit = 1}) =>
    SaleItem(
        productId: id,
        productName: id,
        price: price,
        quantity: qty,
        total: qty * price,
        perUnit: perUnit);

final _sales = [
  for (var i = 0; i < 6; i++)
    SaleTransaction(
      id: 'sale$i-0000-0000',
      dateTime: DateTime(2026, 12, 14 + i, 10),
      items: [_item('cosmo', 2, 500), _item('cake', 1, 1000)],
      // Half of it given away as a discount.
      totalAmount: 1000,
      discountAmount: 1000,
    ),
  SaleTransaction(
    id: 'return-0000-0000',
    dateTime: DateTime(2026, 12, 20, 10),
    items: [_item('cosmo', -2, 500)],
    totalAmount: -1000,
    returnOfId: 'sale0-0000-0000',
  ),
];

class _Repos implements SalesRepository, ShopRepository, PrinterRepository {
  @override
  Future<List<SaleTransaction>> getAllSales() async => _sales;
  @override
  SalesQueries get queries => ListSales(() => _sales);

  @override
  Future<Either<Failure, Shop>> getShop() async => const Right(
      Shop(name: 'Duka la Mama Neema', phoneNumber: '0712 345 678'));

  @override
  String? getSavedPrinterName() => null;

  @override
  String? getSavedPrinterMac() => null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

/// Keeps what would be printed.
class _Printer extends LabelService {
  final jobs = <String>[];
  List<LabelRequest>? labels;
  FoodLabelRequest? food;

  @override
  Future<String?> printThermal(List<LabelRequest> requests,
      {required bool showPrice,
      required String? savedPrinterMac,
      bool qr = false}) async {
    labels = requests;
    jobs.add('thermal qr:$qr price:$showPrice');
    return null;
  }

  @override
  Future<String?> printFoodThermal(FoodLabelRequest request,
      {required String? savedPrinterMac}) async {
    food = request;
    jobs.add('food thermal');
    return 'No paper';
  }

  @override
  Future<bool> sharePdf(Uint8List bytes) async {
    jobs.add('share ${String.fromCharCodes(bytes.take(4))}');
    return true;
  }
}

typedef _App = ({
  GlobalKey shot,
  MemoryProductRepository repo,
  BillingBloc billing,
});

void main() {
  late Directory hiveDir;
  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('product_page');
    Hive.init(hiveDir.path);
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
      await Hive.openBox(name, bytes: Uint8List(0));
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  late _Printer printer;
  setUp(() {
    StaffSession.instance.reset();
    ProductLabelPrinter.service = printer = _Printer();
  });
  tearDown(() {
    StaffStore.clearMemory();
    StaffSession.instance.reset();
  });

  Future<_App> open(WidgetTester tester,
      [({String name, Size size, bool dark, double scale})? layout]) async {
    final c = layout ?? layoutCases[1];
    setScreen(tester, c.size, c.scale);
    final repo = MemoryProductRepository(_products);
    final repos = _Repos();
    final billing = BillingBloc(
      getProductByBarcodeUseCase: GetProductByBarcodeUseCase(repo),
      saveSaleUseCase: SaveSaleUseCase(repos),
      adjustStockUseCase: AdjustStockUseCase(repo),
    );
    final shot = GlobalKey();
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider(
            create: (_) => ProductBloc(
                  getProductsUseCase: GetProductsUseCase(repo),
                  addProductUseCase: AddProductUseCase(repo),
                  updateProductUseCase: UpdateProductUseCase(repo),
                  deleteProductUseCase: DeleteProductUseCase(repo),
                )..add(LoadProducts())),
        BlocProvider(
            create: (_) => SalesBloc(
                  saveSaleUseCase: SaveSaleUseCase(repos),
                  getAllSalesUseCase: GetAllSalesUseCase(repos),
                )..add(LoadDashboardEvent())),
        BlocProvider(
            lazy: false, // As in main.dart.
            create: (_) => ShopBloc(
                  getShopUseCase: GetShopUseCase(repos),
                  updateShopUseCase: UpdateShopUseCase(repos),
                )..add(LoadShopEvent())),
        BlocProvider(create: (_) => PrinterBloc(repository: repos)),
        BlocProvider(create: (_) => billing),
        BlocProvider(create: (_) => InventoryCubit(products: repo)),
      ],
      child: RepaintBoundary(
        key: shot,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: c.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          routerConfig: buildAppRouter(
              initialLocation: '/products',
              navigatorKey: GlobalKey<NavigatorState>()),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return (shot: shot, repo: repo, billing: billing);
  }

  /// Unmounts everything and lets message timers run out.
  Future<void> close(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Finder inPage(Finder f) =>
      find.descendant(of: find.byType(ProductPage), matching: f);

  Future<void> scrollTo(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(f, 200,
        scrollable: inPage(find.byType(Scrollable)).first);
    await tester.pumpAndSettle();
  }

  group('figures', () {
    test('units and money, after discounts and returns', () {
      final s = ProductSales.of('cosmo', _sales);
      expect(s.units, 10, reason: '6 × 2 sold, 2 came back');
      expect(s.revenue, 2000, reason: 'half price, less the return');
      expect(ProductSales.of('nothing', _sales).units, 0);
    });

    test('a box of 24 counts 24', () {
      final s = ProductSales.of('soda', [
        SaleTransaction(
          id: 'x',
          dateTime: DateTime(2026),
          items: [_item('soda', 2, 12000, perUnit: 24)],
          totalAmount: 24000,
        ),
      ]);
      expect(s.units, 48);
      expect(s.revenue, 24000);
    });
  });

  group('saved details', () {
    test('the phone keeps the date and the food label', () async {
      if (!Hive.isAdapterRegistered(0)) {
        Hive.registerAdapter(ProductModelAdapter());
      }
      var box = await Hive.openBox<ProductModel>('pp');
      await box.put('cake', ProductModel.fromEntity(_products[1]));
      await box.put('cosmo', ProductModel.fromEntity(_products[0]));
      await box.close();
      box = await Hive.openBox<ProductModel>('pp');
      expect(box.get('cake')!.toEntity(), _products[1]);
      expect(box.get('cosmo')!.toEntity(), _products[0]);
      await box.close();
    });

    test('they are sent to the server, and an empty label is none', () {
      final sent = productToSync(_products[1]);
      expect(sent['added_at'], '2026-12-13T09:00:00.000');
      expect(FoodLabel.fromMap(sent['food_label']), _food);
      expect(productToSync(_products[0])['food_label'], isNull);

      expect(
          _products[1].copyWith(foodLabel: const FoodLabel()).foodLabel, isNull);
      expect(_products[1].copyWith(stock: 1).foodLabel, _food);
      expect(FoodLabel.fromMap({'net_quantity': ''}), isNull);
      expect(FoodLabel.fromMap('x'), isNull);
    });
  });

  group('labels', () {
    final service = LabelService();
    final request = FoodLabelRequest(
      label: const LabelRequest(
          name: 'Chocolate cake',
          barcode: '2000000000008',
          price: 3500,
          copies: 9),
      details: _food,
      packedOn: DateTime(2026, 12, 29),
      packedBy: 'Duka la Mama Neema, 0712 345 678',
    );

    test('QR on the thermal printer holds the code', () {
      final bytes = service.thermalLabelBytes(
          const LabelRequest(name: 'Cosmo', barcode: 'COSMO-1', price: 500),
          showPrice: true,
          qr: true);
      final text = String.fromCharCodes(bytes);
      // GS ( k, 7 + 3 bytes, store the data; then print it.
      expect(text, contains('\x1D(k\x0A\x00\x31\x50\x30COSMO-1'));
      expect(text, contains('\x1D(k\x03\x00\x31\x51\x30'));
      expect(text, contains('TZS 500'));
    });

    test('food label on the thermal printer fits the paper', () {
      final text = String.fromCharCodes(service.thermalFoodBytes(request));
      expect(text, contains('Best before: 3 Jan 2027'));
      expect(text, contains('Packed on: 29 Dec 2026'));
      expect(text, contains('Net quantity: 250 g'));
      expect(text, contains('Energy (kcal)'));
      final plain = text
          .split('\n')
          .where((l) => !l.contains(RegExp(r'[\x00-\x1F]')))
          .toList();
      expect(plain, isNotEmpty);
      expect(plain.every((l) => l.length <= 32), isTrue);
    });

    test('PDFs: QR stickers, and food labels 8 to a page', () async {
      int pages(List<int> pdf) => RegExp(r'/Type\s*/Page\b')
          .allMatches(String.fromCharCodes(pdf))
          .length;
      final qr = await service.buildPdf([request.label],
          layout: LabelSheetLayout.stickers, showPrice: true, qr: true);
      expect(pages(qr), 1);
      final food = await service.buildFoodPdf(request);
      expect(pages(food), 2, reason: '9 labels');
      if (screenshotDir.isNotEmpty) {
        await File('$screenshotDir/qr.pdf').writeAsBytes(qr);
        await File('$screenshotDir/food.pdf').writeAsBytes(food);
      }
    });
  });

  for (final c in layoutCases) {
    testWidgets('pages fit: ${c.name}', (tester) async {
      final app = await open(tester, c);
      await tester.tap(find.text('Cosmo'));
      await tester.pumpAndSettle();
      expect(find.byType(ProductPage), findsOneWidget);
      expect(find.byType(ProductFormPage), findsNothing);
      expectNoOverflow(tester, 'simple');
      expect(find.text('Add to cart · TZS 500'), findsOneWidget);
      await screenshot(tester, app.shot, 'pp_simple_${c.name}');
      await scrollTo(tester, find.text('View all'));
      expectNoOverflow(tester, 'simple, bottom');
      await screenshot(tester, app.shot, 'pp_simple_end_${c.name}');
      await tester.tap(find.byTooltip('Back').last);
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('Celebration Cake'));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'full');
      await screenshot(tester, app.shot, 'pp_full_${c.name}');
      await scrollTo(tester, find.text('Added on'));
      expectNoOverflow(tester, 'full, details');
      expect(find.text('13 Dec 2026'), findsOneWidget);
      await screenshot(tester, app.shot, 'pp_full_details_${c.name}');

      await scrollTo(tester, find.text('Print food label'));
      await tester.tap(find.text('Print food label'));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'print food');
      await screenshot(tester, app.shot, 'pp_print_food_${c.name}');
      await tester.tapAt(const Offset(10, 30));
      await tester.pumpAndSettle();

      await tester.drag(
          inPage(find.byType(Scrollable)).first, const Offset(0, 120));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food label details'));
      await tester.pumpAndSettle();
      expect(find.byType(FoodLabelPage), findsOneWidget);
      expectNoOverflow(tester, 'food');
      await screenshot(tester, app.shot, 'pp_food_${c.name}');
      await tester.drag(
          find
              .descendant(
                  of: find.byType(FoodLabelPage),
                  matching: find.byType(Scrollable))
              .first,
          const Offset(0, -3000));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'food, bottom');
      await screenshot(tester, app.shot, 'pp_food_end_${c.name}');
      await close(tester);
    });
  }

  testWidgets('the numbers and actions are right', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    final app = await open(tester);
    await tester.tap(find.text('Cosmo'));
    await tester.pumpAndSettle();
    expect(inPage(find.text('10')), findsOneWidget, reason: 'units sold');
    expect(inPage(find.text('TZS 2,000')), findsOneWidget, reason: 'revenue');
    expect(inPage(find.text('—')), findsNWidgets(4),
        reason: 'no stock, cost, margin or stock value');
    expect(inPage(find.text('Added on')), findsNothing, reason: 'not known');

    await tester.tap(find.text('Add to cart · TZS 500'));
    await tester.pumpAndSettle();
    expect(app.billing.state.cartItems.single.product.id, 'cosmo');

    await tester.tap(find.text('Copy code'));
    await tester.pumpAndSettle();
    expect(copied, '6294015113075');
    expect(find.text('Copied 6294015113075'), findsOneWidget);

    await tester.tap(find.text('Print QR'));
    await tester.pumpAndSettle();
    await screenshot(tester, app.shot, 'pp_print_qr');
    await tester.tap(find.byTooltip('One more'));
    await tester.tap(find.text('Show price on label'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Print on Bluetooth printer'));
    await tester.pumpAndSettle();
    expect(printer.jobs, ['thermal qr:true price:true']);
    expect(printer.labels!.single.copies, 2);
    expect(find.text('Sent 2 labels to the printer'), findsOneWidget);

    await tester.tap(find.text('Print label'));
    await tester.pumpAndSettle();
    expect(find.byType(PrintLabelsPage), findsOneWidget);
    await tester.tap(find.byTooltip('Back').last);
    await tester.pumpAndSettle();

    // Five of seven are shown; the rest are in the stock history.
    await scrollTo(tester, find.text('View all'));
    expect(inPage(find.text('Returned')), findsOneWidget);
    expect(inPage(find.text('Sold')), findsNWidgets(4));
    await tester.tap(find.text('View all'));
    await tester.pumpAndSettle();
    final history = find.byType(StockHistoryPage);
    expect(history, findsOneWidget);
    expect(
        find.descendant(of: history, matching: find.text('cake')), findsNothing,
        reason: 'only this product');
    await close(tester);
  });

  testWidgets('editing and the food label come back to the page',
      (tester) async {
    final app = await open(tester);
    await tester.tap(find.textContaining('Celebration Cake'));
    await tester.pumpAndSettle();
    expect(inPage(find.text('TZS 350,000')), findsOneWidget, reason: 'margin');
    expect(inPage(find.text('TZS 2,700,000')), findsOneWidget,
        reason: 'stock value at cost');

    await tester.tap(find.byTooltip('Edit product'));
    await tester.pumpAndSettle();
    expect(find.byType(ProductFormPage), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextFormField, '1250000').first, '1500000');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.byType(ProductPage), findsOneWidget);
    expect(find.text('Add to cart · TZS 1,500,000'), findsOneWidget);
    expect(find.text('Product updated successfully'), findsOneWidget,
        reason: 'said once');
    final saved = app.repo.items['cake']!;
    expect(saved.foodLabel, _food, reason: 'the form keeps them');
    expect(saved.addedAt, _products[1].addedAt);

    await scrollTo(tester, find.text('Food label details'));
    expect(find.text('250 g · Keeps 5 days'), findsOneWidget);
    await tester.tap(find.text('Food label details'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, '250 g'), '300 g');
    await tester.tap(find.text('Vegetarian')); // Off again.
    final sugars = find.byKey(const ValueKey('nutrient-sugars'));
    await tester.ensureVisible(sugars);
    await tester.enterText(sugars, '1.2.3');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Not valid'), findsOneWidget);
    await tester.enterText(sugars, '24.5');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(FoodLabelPage), findsNothing);
    final label = app.repo.items['cake']!.foodLabel!;
    expect(label.netQuantity, '300 g');
    expect(label.veg, isNull);
    expect(label.nutrition['sugars'], 24.5);
    expect(label.nutrition['energy'], 410.5);
    expect(app.repo.items['cake']!.price, 1500000);
    expect(find.text('300 g · Keeps 5 days'), findsOneWidget);

    // A printer problem is shown.
    await scrollTo(tester, find.text('Print food label'));
    await tester.tap(find.text('Print food label'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Best before'), findsOneWidget);
    await tester.tap(find.text('Print on Bluetooth printer'));
    await tester.pumpAndSettle();
    expect(find.text('No paper'), findsOneWidget);
    expect(printer.food!.packedBy, 'Duka la Mama Neema, 0712 345 678');
    await close(tester);
  });

  testWidgets('deleting goes back to the list', (tester) async {
    final app = await open(tester);
    // From the page.
    await tester.tap(find.text('Cosmo'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete product'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(app.repo.items, hasLength(2));
    await tester.tap(find.byTooltip('Delete product'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(app.repo.items.keys, ['cake']);
    expect(find.byType(ProductPage), findsNothing);
    expect(find.byType(ProductListPage), findsOneWidget);

    // Let the "deleted" message go; it covers the bottom of the form.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // From the form on top of the page: past both.
    await tester.tap(find.textContaining('Celebration Cake'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit product'));
    await tester.pumpAndSettle();
    final delete = find.text('Delete product');
    await Scrollable.ensureVisible(tester.element(delete), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(delete);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(app.repo.items, isEmpty);
    expect(find.byType(ProductFormPage), findsNothing);
    expect(find.byType(ProductPage), findsNothing);
    expect(find.byType(ProductListPage), findsOneWidget);
    await close(tester);
  });

  testWidgets('a cashier sells, and cannot change or delete', (tester) async {
    final session = StaffSession.instance;
    await session.store.save(
        StaffMember.create(name: 'Asha', role: StaffRole.owner, pin: '1234'));
    final juma = StaffMember.create(
        name: 'Juma', role: StaffRole.cashier, pin: '2222');
    await session.store.save(juma);
    session.signInAs(juma);
    expect(permissionFor('/products/view/cosmo'), Permission.manageProducts);

    final app = await open(tester);
    await tester.tap(find.text('Cosmo'));
    await tester.pumpAndSettle();
    expect(find.byType(ProductPage), findsNothing);
    expect(app.billing.state.cartItems.single.product.id, 'cosmo');

    await tester.longPress(find.text('Cosmo'));
    await tester.pumpAndSettle();
    expect(find.text('Send to a customer'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Print label'), findsNothing);
    expect(find.text('Delete'), findsNothing);
    await tester.tap(find.text('Add to cart'));
    await tester.pumpAndSettle();
    expect(app.billing.state.cartItems.single.quantity, 2);
    await close(tester);
  });
}
