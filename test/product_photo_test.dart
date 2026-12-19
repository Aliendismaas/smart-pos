import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/widgets/ui/app_ui.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/repositories/product_repository.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/product/presentation/pages/product_form_page.dart';
import 'package:billing_app/features/product/presentation/photo_tools.dart';
import 'package:billing_app/features/product/presentation/product_catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';

import 'support/ui_harness.dart';

class _Repo implements ProductRepository {
  final products = <Product>[];

  @override
  Future<Either<Failure, List<Product>>> getProducts() async =>
      Right([...products]);

  @override
  Future<Either<Failure, void>> addProduct(Product product) async {
    products.add(product);
    return const Right(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

/// A 1×1 PNG.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUl'
    'EQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

/// A [w]×[h] transparent PNG with an opaque [box].
Future<List<int>> _cutout(int w, int h, Rect? box) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  if (box != null) canvas.drawRect(box, Paint()..color = Colors.red);
  final image = await recorder.endRecording().toImage(w, h);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

void main() {
  setUpAll(loadAppFonts);

  group('tidying a cut-out', () {
    testWidgets('the product is centred on a square with a margin',
        (tester) async {
      await tester.runAsync(() async {
        final png =
            await _cutout(400, 300, const Rect.fromLTWH(20, 40, 100, 200));
        final out = await PhotoTools.tidyCutout(Uint8List.fromList(png));
        expect(out, isNotNull);
        final image =
            (await (await ui.instantiateImageCodec(out!)).getNextFrame()).image;
        expect(image.width, image.height, reason: 'square');
        expect(image.width, 224, reason: '200 px tall + 12% margin');
        final rgba =
            (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        int alpha(int x, int y) => rgba.getUint8((y * image.width + x) * 4 + 3);
        expect(alpha(112, 112), 255, reason: 'product in the middle');
        expect(alpha(5, 112), 0, reason: 'clear at the side');
        expect(alpha(112, 3), 0, reason: 'margin above');
      });
    });

    testWidgets('big photos are made smaller', (tester) async {
      await tester.runAsync(() async {
        final png =
            await _cutout(1500, 1500, const Rect.fromLTWH(0, 0, 1500, 1500));
        final out = await PhotoTools.tidyCutout(Uint8List.fromList(png));
        final image =
            (await (await ui.instantiateImageCodec(out!)).getNextFrame()).image;
        expect(image.width, 800);
      });
    });

    testWidgets('nothing found means no cut-out', (tester) async {
      await tester.runAsync(() async {
        expect(
            await PhotoTools.tidyCutout(
                Uint8List.fromList(await _cutout(300, 300, null))),
            isNull);
        expect(
            await PhotoTools.tidyCutout(Uint8List.fromList(
                await _cutout(300, 300, const Rect.fromLTWH(0, 0, 5, 5)))),
            isNull,
            reason: 'a speck is not a product');
      });
    });
  });

  group('product form photo', () {
    late Directory dir;
    late String original;
    late String cutout;
    late CutoutResult result;
    late int removals;

    setUp(() {
      removals = 0;
      PhotoTools.removeBackground = (path) async {
        removals++;
        expect(path, original);
        return result;
      };
    });

    tearDown(() {
      PhotoTools.reset();
      ProductPhotos.resetPick();
    });

    Future<_Repo> pumpForm(WidgetTester tester,
        ({String name, Size size, bool dark, double scale}) c) async {
      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('photos');
        original = '${dir.path}/original.jpg';
        cutout = '${dir.path}/cutout.png';
        await File(original).writeAsBytes(_png);
        await File(cutout).writeAsBytes(_png);
      });
      result = CutoutResult.done(cutout);
      ProductPhotos.pick = (_) async => original;
      final repo = _Repo();
      final bloc = ProductBloc(
        getProductsUseCase: GetProductsUseCase(repo),
        addProductUseCase: AddProductUseCase(repo),
        updateProductUseCase: UpdateProductUseCase(repo),
        deleteProductUseCase: DeleteProductUseCase(repo),
      )..add(LoadProducts());
      final router = GoRouter(
        initialLocation: '/products',
        routes: [
          GoRoute(
            path: '/products',
            builder: (_, __) => const Scaffold(body: Text('Products stub')),
            routes: [
              GoRoute(path: 'add', builder: (_, __) => const ProductFormPage()),
              GoRoute(
                path: 'labels',
                builder: (_, __) => const Scaffold(body: Text('Labels stub')),
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(BlocProvider.value(
        value: bloc,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: c.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          routerConfig: router,
        ),
      ));
      await tester.pumpAndSettle();
      router.push('/products/add');
      await tester.pumpAndSettle();
      return repo;
    }

    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> addPhoto(WidgetTester tester) async {
      final change = find.byTooltip('Change photo');
      await tap(tester,
          change.evaluate().isEmpty ? find.byTooltip('Add photo') : change);
      await tap(tester, find.text('Choose from library'));
    }

    for (final c in layoutCases) {
      testWidgets('background removed, use original, save: ${c.name}',
          (tester) async {
        setScreen(tester, c.size, c.scale);
        final repo = await pumpForm(tester, c);

        await addPhoto(tester);
        expect(removals, 1, reason: 'removed straight away');
        expect(find.text('Background removed'), findsOneWidget);
        expectNoOverflow(tester, 'removed');

        await tap(tester, find.text('Use original'));
        expect(find.text('Original photo'), findsOneWidget);
        expectNoOverflow(tester, 'original');
        await tap(tester, find.text('Remove background'));
        expect(find.text('Background removed'), findsOneWidget);
        expect(removals, 1, reason: 'switching back needs no new work');

        await tester.enterText(find.byType(TextFormField).at(0), 'Sprite');
        await tester.enterText(find.byType(TextFormField).at(1), '1000');
        await tester.pumpAndSettle();
        await tap(tester, find.widgetWithText(AppButton, 'Save'));

        expect(repo.products.single.imagePath, cutout);
        await tester
            .runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
        expect(File(original).existsSync(), isFalse,
            reason: 'the version not chosen is deleted');
        expect(File(cutout).existsSync(), isTrue);

        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() async {
          try {
            await dir.delete(recursive: true);
          } catch (_) {} // Windows may still hold the image open.
        });
      });
    }

    testWidgets('saving the original deletes the cut-out', (tester) async {
      final c = layoutCases[1];
      setScreen(tester, c.size, c.scale);
      final repo = await pumpForm(tester, c);
      await addPhoto(tester);
      await tap(tester, find.text('Use original'));
      await tester.enterText(find.byType(TextFormField).at(0), 'Sprite');
      await tester.enterText(find.byType(TextFormField).at(1), '1000');
      await tester.pumpAndSettle();
      await tap(tester, find.widgetWithText(AppButton, 'Save'));
      expect(repo.products.single.imagePath, original);
      await tester
          .runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      expect(File(cutout).existsSync(), isFalse);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        try {
          await dir.delete(recursive: true);
        } catch (_) {} // Windows may still hold the image open.
      });
    });

    testWidgets('no product, not downloaded yet, and try again',
        (tester) async {
      final c = layoutCases.first;
      setScreen(tester, c.size, c.scale);
      await pumpForm(tester, c);

      result = const CutoutResult.failed(CutoutProblem.noProduct);
      await addPhoto(tester);
      expect(
          find.text('No product found to cut out. Keeping the photo as it is.'),
          findsOneWidget);
      expectNoOverflow(tester, 'no product');

      result = const CutoutResult.failed(CutoutProblem.notReady);
      await addPhoto(tester);
      expect(find.textContaining('still downloading'), findsOneWidget);
      expectNoOverflow(tester, 'not ready');

      result = CutoutResult.done(cutout);
      await tap(tester, find.text('Try again'));
      expect(find.text('Background removed'), findsOneWidget);

      // Removing the photo clears the note.
      await tap(tester, find.byTooltip('Change photo'));
      await tap(tester, find.text('Remove photo'));
      expect(find.text('Background removed'), findsNothing);
      expect(find.byTooltip('Add photo'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        try {
          await dir.delete(recursive: true);
        } catch (_) {} // Windows may still hold the image open.
      });
    });
  });
}
