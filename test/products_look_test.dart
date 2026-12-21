import 'dart:io';
import 'dart:ui' as ui;

import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/repositories/product_repository.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/product/presentation/pages/product_list_page.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';

import 'support/ui_harness.dart';

class _Catalog implements ProductRepository, SalesRepository {
  final List<Product> products;

  _Catalog(this.products);

  @override
  Future<Either<Failure, List<Product>>> getProducts() async =>
      Right([...products]);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

/// A tall bottle shape: on nothing (a cut-out) or on a table (a photo).
Future<List<int>> _bottle({required bool cutOut}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  if (!cutOut) {
    canvas.drawRect(const Rect.fromLTWH(0, 0, 400, 400),
        Paint()..color = const Color(0xFF8FA3A0));
  }
  final paint = Paint()..color = const Color(0xFF1F9D57);
  canvas.drawRRect(
      RRect.fromLTRBR(140, 110, 260, 390, const Radius.circular(24)), paint);
  canvas.drawRect(const Rect.fromLTWH(175, 10, 50, 110), paint);
  final image = await recorder.endRecording().toImage(400, 400);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

void main() {
  setUpAll(loadAppFonts);

  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('look'));
  tearDown(() {
    StaffStore.clearMemory();
    StaffSession.instance.reset();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {} // Windows may still hold an image open.
  });

  Future<(BillingBloc, ProductBloc, GlobalKey)> pumpPage(WidgetTester tester,
      ({String name, Size size, bool dark, double scale}) c) async {
    setScreen(tester, c.size, c.scale);
    final cutOut = '${dir.path}/cosmo.png';
    final photo = '${dir.path}/water.jpg';
    await tester.runAsync(() async {
      await File(cutOut).writeAsBytes(await _bottle(cutOut: true));
      await File(photo).writeAsBytes(await _bottle(cutOut: false));
    });
    final repo = _Catalog([
      const Product(
          id: '1', name: 'Cocoa', barcode: '1', price: 500, category: 'Food'),
      Product(
          id: '2',
          name: 'Cosmo',
          barcode: '2',
          price: 500,
          unit: 'Bottle',
          imagePath: cutOut),
      Product(
          id: '3',
          name: 'Afya Drinking Water 250 ml',
          barcode: '3',
          price: 300,
          unit: 'Bottle',
          stock: 118,
          trackStock: true,
          category: 'Drinks',
          imagePath: photo),
      const Product(
          id: '4',
          name: 'Cocacola',
          barcode: '4',
          price: 1250000,
          trackStock: true,
          category: 'Drinks'),
      const Product(
          id: '5',
          name: 'Azam Premium Wheat Flour Extra Fine Baking Grade 2kg',
          barcode: '5',
          price: 1250000,
          stock: 3,
          trackStock: true,
          unit: 'Kg',
          category: 'Food',
          shelf: 'B2'),
      const Product(
          id: '6',
          name: 'Dettol',
          barcode: '6',
          price: 2500,
          category: 'Cosmetics'),
    ]);
    final products = ProductBloc(
      getProductsUseCase: GetProductsUseCase(repo),
      addProductUseCase: AddProductUseCase(repo),
      updateProductUseCase: UpdateProductUseCase(repo),
      deleteProductUseCase: DeleteProductUseCase(repo),
    )..add(LoadProducts());
    final billing = BillingBloc(
      getProductByBarcodeUseCase: GetProductByBarcodeUseCase(repo),
      saveSaleUseCase: SaveSaleUseCase(repo),
      adjustStockUseCase: AdjustStockUseCase(repo),
    );
    final shot = GlobalKey();
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider.value(value: products),
        BlocProvider.value(value: billing),
      ],
      child: RepaintBoundary(
        key: shot,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: c.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          routerConfig: GoRouter(
            initialLocation: '/products',
            routes: [
              GoRoute(
                  path: '/products',
                  builder: (_, __) => const ProductListPage()),
              GoRoute(
                path: '/products/view/:id',
                builder: (_, state) =>
                    Scaffold(body: Text('View ${state.pathParameters['id']}')),
              ),
            ],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await _images(tester);
    return (billing, products, shot);
  }

  Future<void> close(
      WidgetTester tester, BillingBloc billing, ProductBloc products) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await products.close();
      await billing.close();
    });
  }

  for (final c in layoutCases) {
    testWidgets('list and grid with photos fit: ${c.name}', (tester) async {
      final (billing, products, shot) = await pumpPage(tester, c);
      expectNoOverflow(tester, 'list');
      expect(find.text('118 Bottle in stock'), findsOneWidget);
      expect(find.text('per piece'), findsWidgets);
      expect(find.byTooltip('Add Cocoa to cart'), findsNothing,
          reason: 'the owner opens the product instead');
      await screenshot(tester, shot, 'look_list_${c.name}');

      await tester.tap(find.byTooltip('Grid view'));
      await tester.pumpAndSettle();
      await _images(tester);
      expectNoOverflow(tester, 'grid');
      expect(find.text('3 Kg left'), findsOneWidget);
      expect(find.text('TZS 300 / bottle', findRichText: true), findsOneWidget);
      await screenshot(tester, shot, 'look_grid_${c.name}');

      // The button already chosen changes nothing.
      await tester.tap(find.byTooltip('Grid view'));
      await tester.pumpAndSettle();
      expect(find.text('3 Kg left'), findsOneWidget);

      await tester.tap(find.text('Cocacola'));
      await tester.pumpAndSettle();
      expect(find.text('View 4'), findsOneWidget);
      await close(tester, billing, products);
    });

    testWidgets('a cashier taps a product to sell it: ${c.name}',
        (tester) async {
      final session = StaffSession.instance;
      await session.store.save(
          StaffMember.create(name: 'Asha', role: StaffRole.owner, pin: '1234'));
      final juma = StaffMember.create(
          name: 'Juma', role: StaffRole.cashier, pin: '2222');
      await session.store.save(juma);
      session.signInAs(juma);

      final (billing, products, shot) = await pumpPage(tester, c);
      expectNoOverflow(tester, 'cashier list');
      expect(find.byTooltip('Add product'), findsNothing);
      await screenshot(tester, shot, 'look_cashier_list_${c.name}');
      await tester.tap(find.byTooltip('Add Cocoa to cart'));
      await tester.pumpAndSettle();
      expect(billing.state.cartItems.single.product.name, 'Cocoa');

      await tester.tap(find.byTooltip('Grid view'));
      await tester.pumpAndSettle();
      await _images(tester);
      expectNoOverflow(tester, 'cashier grid');
      await screenshot(tester, shot, 'look_cashier_grid_${c.name}');
      await tester.tap(find.byTooltip('Add Cocoa to cart'));
      await tester.pumpAndSettle();
      expect(billing.state.cartItems.single.quantity, 2);
      await close(tester, billing, products);
    });
  }
}

/// Lets real image files finish loading.
Future<void> _images(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester
        .runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
    await tester.pump();
  }
}
