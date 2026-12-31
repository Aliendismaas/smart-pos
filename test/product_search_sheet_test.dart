import 'dart:io';
import 'dart:ui' as ui;

import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/billing/presentation/widgets/product_search_sheet.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/repositories/product_repository.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

/// To also save screenshots (with real fonts) run:
///   flutter test test/product_search_sheet_test.dart --dart-define=SCREENSHOT_DIR=<dir>
const _screenshotDir = String.fromEnvironment('SCREENSHOT_DIR');

class _Catalog implements ProductRepository {
  final List<Product> products;
  _Catalog(this.products);

  @override
  Future<Either<Failure, List<Product>>> getProducts() async => Right(products);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

class _NoSales implements SalesRepository {
  @override
  SalesQueries get queries => ListSales.empty;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

Future<void> _loadRealFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final dir = '$root/bin/cache/artifacts/material_fonts';
  Future<ByteData> read(String f) async =>
      ByteData.sublistView(await File('$dir/$f').readAsBytes());
  await (FontLoader('Roboto')
        ..addFont(read('roboto-regular.ttf'))
        ..addFont(read('roboto-medium.ttf'))
        ..addFont(read('roboto-bold.ttf'))
        ..addFont(read('roboto-black.ttf')))
      .load();
  await (FontLoader('MaterialIcons')
        ..addFont(read('materialicons-regular.otf')))
      .load();
}

Future<void> _screenshot(
    WidgetTester tester, GlobalKey key, String name) async {
  if (_screenshotDir.isEmpty) return;
  await tester.runAsync(() async {
    final render =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$_screenshotDir/$name.png')
        .writeAsBytes(png!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    if (_screenshotDir.isNotEmpty) await _loadRealFonts();
  });

  for (final dark in [false, true]) {
    testWidgets(
        'search sheet: add, increase, decrease and remove '
        '(${dark ? 'dark' : 'light'})', (tester) async {
      tester.view
        ..physicalSize = const Size(360, 800) * 3
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final catalog = _Catalog(const [
        Product(
            id: '1', name: 'Tomatoes', barcode: '2000000000008', price: 200),
        Product(
            id: '2', name: 'Sugar 1kg', barcode: '111', price: 3500, stock: 2),
        Product(id: '3', name: 'Bread', barcode: '222', price: 1500),
        Product(id: '4', name: 'Book', barcode: '333', price: 2000, stock: 9),
        Product(
            id: '5',
            name: 'Cocacola',
            barcode: '444',
            price: 700,
            stock: 0,
            trackStock: true),
      ]);
      final productBloc = ProductBloc(
        getProductsUseCase: GetProductsUseCase(catalog),
        addProductUseCase: AddProductUseCase(catalog),
        updateProductUseCase: UpdateProductUseCase(catalog),
        deleteProductUseCase: DeleteProductUseCase(catalog),
      )..add(LoadProducts());
      final billingBloc = BillingBloc(
        getProductByBarcodeUseCase: GetProductByBarcodeUseCase(catalog),
        saveSaleUseCase: SaveSaleUseCase(_NoSales()),
        adjustStockUseCase: AdjustStockUseCase(catalog),
      );

      ProductSearchResult? result;
      final shot = GlobalKey();
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: productBloc),
          BlocProvider.value(value: billingBloc),
        ],
        child: RepaintBoundary(
          key: shot,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              brightness: dark ? Brightness.dark : Brightness.light,
              fontFamily: _screenshotDir.isEmpty ? null : 'Roboto',
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async =>
                      result = await showProductSearchSheet(context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // All products listed; stock shown only when tracked.
      expect(find.text('Bread'), findsOneWidget);
      expect(find.text('Low · 2 left'), findsOneWidget);
      expect(find.text('9 in stock'), findsOneWidget);
      expect(find.text('Out of stock'), findsOneWidget);

      // Tapping the row adds one; the + button turns into a stepper.
      await tester.tap(find.text('Book'));
      await tester.tap(find.text('Sugar 1kg'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sugar 1kg'));
      await tester.pumpAndSettle();
      await _screenshot(
          tester, shot, 'search_sheet_${dark ? 'dark' : 'light'}');

      await tester.enterText(find.byType(TextField), 'tom');
      await tester.pumpAndSettle();
      expect(find.text('Tomatoes'), findsOneWidget);
      expect(find.text('Bread'), findsNothing);

      double tomatoes() => billingBloc.state.cartItems
          .where((i) => i.product.id == '1')
          .fold(0.0, (sum, i) => sum + i.quantity);

      await tester.tap(find.byTooltip('Add Tomatoes'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('One more'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('One more'));
      await tester.pumpAndSettle();
      expect(tomatoes(), 3);
      expect(find.text('3'), findsOneWidget);

      // The reported bug: quantity must be able to go back down.
      await tester.tap(find.byTooltip('One less'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('One less'));
      await tester.pumpAndSettle();
      expect(tomatoes(), 1);

      // At 1 the minus becomes "remove".
      await tester.tap(find.byTooltip('Remove item'));
      await tester.pumpAndSettle();
      expect(tomatoes(), 0);
      expect(find.byTooltip('Add Tomatoes'), findsOneWidget);

      // Book 1 + Sugar 2 remain: 2,000 + 7,000.
      expect(find.text('3 items'), findsOneWidget);
      expect(find.text('TZS 9,000'), findsOneWidget);

      // Unknown name offers to create the product.
      await tester.enterText(find.byType(TextField), 'mangoes');
      await tester.pumpAndSettle();
      expect(find.text('No product matches "mangoes"'), findsOneWidget);
      await tester.tap(find.text('Add new product'));
      await tester.pumpAndSettle();
      expect(result, ProductSearchResult.addNewProduct);
      expect(tester.takeException(), isNull);

      // Closing blocs needs real async, not the widget test's fake clock.
      await tester.runAsync(() async {
        await productBloc.close();
        await billingBloc.close();
      });
    });
  }
}
