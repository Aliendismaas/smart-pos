import 'dart:io';
import 'dart:ui' as ui;

import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/repositories/product_repository.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/product/presentation/pages/print_labels_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

/// To also save screenshots (with real fonts) run:
///   flutter test test/product_pages_test.dart --dart-define=SCREENSHOT_DIR=<dir>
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

// The catalog from the reported screenshots, including the huge price.
const _products = [
  Product(id: '1', name: 'Nivea Men', barcode: '6001087357005', price: 5000),
  Product(
      id: '2',
      name: 'Afya Drinking Water 250 ml',
      barcode: '6203003251491',
      price: 300),
  Product(
      id: '3', name: 'Mchele Kilo 1', barcode: '2012345678903', price: 3000),
  Product(id: '4', name: 'Cosmo', barcode: '6294015113075', price: 5000000000),
  Product(
      id: '5',
      name: 'Sprite',
      barcode: '5449000000996',
      price: 1000,
      stock: 9,
      trackStock: true),
  Product(
      id: '6',
      name: 'Cocacola',
      barcode: '90338052',
      price: 700,
      stock: 0,
      trackStock: true),
  Product(
      id: '7',
      name: 'Azam Premium Wheat Flour Extra Fine Baking Grade 2kg',
      barcode: '2098765432103',
      price: 125000,
      stock: 3,
      trackStock: true),
];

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

Future<ProductBloc> _pump(WidgetTester tester, GlobalKey shot, Widget page,
    {required Size size, required bool dark, required double scale}) async {
  tester.view
    ..physicalSize = size * 3
    ..devicePixelRatio = 3
    ..padding = const FakeViewPadding(top: 24 * 3, bottom: 16 * 3);
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  final catalog = _Catalog(_products);
  final bloc = ProductBloc(
    getProductsUseCase: GetProductsUseCase(catalog),
    addProductUseCase: AddProductUseCase(catalog),
    updateProductUseCase: UpdateProductUseCase(catalog),
    deleteProductUseCase: DeleteProductUseCase(catalog),
  )..add(LoadProducts());

  await tester.pumpWidget(BlocProvider.value(
    value: bloc,
    child: RepaintBoundary(
      key: shot,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: dark ? Brightness.dark : Brightness.light,
          fontFamily: _screenshotDir.isEmpty ? null : 'Roboto',
        ),
        home: page,
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return bloc;
}

void _expectNoOverflow(WidgetTester tester, String where) {
  final error = tester.takeException();
  if (error != null) debugPrint(error.toString());
  expect(error, isNull, reason: 'overflow at $where');
}

void main() {
  setUpAll(() async {
    if (_screenshotDir.isNotEmpty) await _loadRealFonts();
  });

  final cases = [
    (name: 'small', size: const Size(320, 640), dark: false, scale: 1.0),
    (name: 'phone_light', size: const Size(360, 800), dark: false, scale: 1.0),
    (name: 'phone_dark', size: const Size(360, 800), dark: true, scale: 1.0),
    (name: 'large_text', size: const Size(360, 800), dark: false, scale: 1.3),
  ];

  for (final c in cases) {
    testWidgets('print labels fits: ${c.name}', (tester) async {
      final shot = GlobalKey();
      final bloc = await _pump(
          tester, shot, const PrintLabelsPage(preselectedIds: ['4']),
          size: c.size, dark: c.dark, scale: c.scale);
      _expectNoOverflow(tester, 'labels');

      // Opened for a product: all products shown, that one ticked.
      final list = find
          .descendant(
              of: find.byType(ListView), matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(find.text('1 copy'), 100,
          scrollable: list);
      await tester.ensureVisible(find.byTooltip('One more'));
      await tester.pumpAndSettle();
      expect(find.text('1 copy'), findsOneWidget);
      expect(find.text('PDF · 1 label'), findsOneWidget);

      await tester.tap(find.byTooltip('One more'));
      await tester.pumpAndSettle();
      expect(find.text('2 copies'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Sprite'), 100,
          scrollable: list);
      await tester.ensureVisible(find.text('Sprite'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sprite'));
      await tester.pumpAndSettle();
      expect(find.text('PDF · 3 labels'), findsOneWidget);

      await tester.tap(find.text('Counter sheet'));
      await tester.pumpAndSettle();
      expect(find.text('Reprint labels when prices change'), findsOneWidget);
      _expectNoOverflow(tester, 'selected');
      await _screenshot(tester, shot, 'labels_${c.name}');

      // Only in-store codes: Mchele and Azam start with 20.
      await tester.tap(find.text('In-store codes'));
      await tester.pumpAndSettle();
      expect(find.text('Mchele Kilo 1'), findsOneWidget);
      expect(find.text('Cosmo'), findsNothing);

      // Removing every copy clears the selection.
      await tester.tap(find.text('All products'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select all'));
      await tester.pumpAndSettle();
      expect(find.text('Clear'), findsOneWidget);
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('Select products'), findsOneWidget);
      _expectNoOverflow(tester, 'cleared');

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(bloc.close);
    });
  }
}
