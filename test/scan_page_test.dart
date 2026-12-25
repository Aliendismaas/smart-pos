import 'package:audioplayers_platform_interface/audioplayers_platform_interface.dart';
import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/billing/presentation/pages/scan_page.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/repositories/product_repository.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';

import 'support/ui_harness.dart';

/// In-memory products, so adding a new product works like the real app.
class _Repos implements ProductRepository, SalesRepository {
  final List<Product> products;

  _Repos(List<Product> initial) : products = [...initial];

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

/// Stands in for the native audio plugin.
class _SilentAudio implements AudioplayersPlatformInterface {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    return switch (invocation.memberName) {
      #getEventStream => const Stream<AudioEvent>.empty(),
      #getCurrentPosition || #getDuration => Future<int?>.value(),
      _ => Future<void>.value(),
    };
  }
}

class _SilentGlobalAudio implements GlobalAudioplayersPlatformInterface {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #getGlobalEventStream) {
      return const Stream<GlobalAudioEvent>.empty();
    }
    return Future<void>.value();
  }
}

/// Stands in for the camera plugin.
void _fakeCamera() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('dev.steenbakker.mobile_scanner/scanner/method'),
    (call) async => switch (call.method) {
      'state' => 1,
      'start' => {
          'textureId': 1,
          'numberOfCameras': 1,
          'currentTorchState': 0,
          'size': {'width': 1280.0, 'height': 720.0},
        },
      _ => null,
    },
  );
  messenger.setMockStreamHandler(
    const EventChannel('dev.steenbakker.mobile_scanner/scanner/event'),
    MockStreamHandler.inline(onListen: (_, __) {}),
  );
}

const _products = [
  Product(id: '1', name: 'Cosmo', barcode: '6294015113075', price: 5000000000),
  Product(
      id: '2',
      name: 'Azam Premium Wheat Flour Extra Fine Baking Grade 2kg',
      barcode: '2098765432103',
      price: 125000),
];

Future<void> _typeCode(WidgetTester tester, String code) async {
  await tester.tap(find.byTooltip('Type a barcode'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), code);
  await tester.pump();
  await tester.tap(find.text('Find product'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    AudioplayersPlatformInterface.instance = _SilentAudio();
    GlobalAudioplayersPlatformInterface.instance = _SilentGlobalAudio();
    _fakeCamera();
    await loadAppFonts();
  });

  testWidgets('Windows: a USB scanner sells, with no camera', (tester) async {
    onWindows = true;
    addTearDown(() => onWindows = false);
    setScreen(tester, const Size(1360, 820), 1);
    final repos = _Repos(_products);
    final productBloc = ProductBloc(
      getProductsUseCase: GetProductsUseCase(repos),
      addProductUseCase: AddProductUseCase(repos),
      updateProductUseCase: UpdateProductUseCase(repos),
      deleteProductUseCase: DeleteProductUseCase(repos),
    )..add(LoadProducts());
    final billing = BillingBloc(
      getProductByBarcodeUseCase: GetProductByBarcodeUseCase(repos),
      saveSaleUseCase: SaveSaleUseCase(repos),
      adjustStockUseCase: AdjustStockUseCase(repos),
    );
    await tester.pumpWidget(MultiBlocProvider(
      providers: [
        BlocProvider.value(value: productBloc),
        BlocProvider.value(value: billing),
      ],
      child: MaterialApp(theme: AppTheme.lightTheme, home: const ScanPage()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Scan with your barcode scanner'), findsOneWidget);

    Future<void> scan(String code) async {
      for (final d in code.split('')) {
        await tester.sendKeyEvent(
            LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + int.parse(d)),
            character: d);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    await scan('2098765432103');
    await scan('2098765432103');
    expect(billing.state.cartItems.single.quantity, 2);
    await scan('999888777');
    expect(find.textContaining('999888777'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final c in layoutCases) {
    testWidgets('scan screen works and fits: ${c.name}', (tester) async {
      setScreen(tester, c.size, c.scale);

      final repos = _Repos(_products);
      final productBloc = ProductBloc(
        getProductsUseCase: GetProductsUseCase(repos),
        addProductUseCase: AddProductUseCase(repos),
        updateProductUseCase: UpdateProductUseCase(repos),
        deleteProductUseCase: DeleteProductUseCase(repos),
      )..add(LoadProducts());
      final billing = BillingBloc(
        getProductByBarcodeUseCase: GetProductByBarcodeUseCase(repos),
        saveSaleUseCase: SaveSaleUseCase(repos),
        adjustStockUseCase: AdjustStockUseCase(repos),
      );

      final appRouter = GoRouter(
        initialLocation: '/scan',
        routes: [
          GoRoute(path: '/scan', builder: (_, __) => const ScanPage()),
          GoRoute(
            path: '/checkout',
            builder: (_, __) => const Scaffold(body: Text('Checkout page')),
          ),
          GoRoute(
            path: '/products/add',
            builder: (_, state) =>
                Scaffold(body: Text('Add product page ${state.extra}')),
          ),
        ],
      );
      final shot = GlobalKey();
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: productBloc),
          BlocProvider.value(value: billing),
        ],
        child: RepaintBoundary(
          key: shot,
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: c.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            routerConfig: appRouter,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'ready');
      expect(find.text('Ready to scan'), findsOneWidget);
      expect(find.text('View cart'), findsNothing);
      await screenshot(tester, shot, 'scan_ready_${c.name}');

      // A known code (typed, same path as the camera) is added to the cart.
      await _typeCode(tester, '6294015113075');
      expectNoOverflow(tester, 'added');
      expect(find.text('Added to cart'), findsOneWidget);
      expect(find.text('View cart'), findsOneWidget);
      expect(find.text('TZS 5,000,000,000'), findsNWidgets(2));

      await tester.tap(find.byTooltip('One more'));
      await tester.pumpAndSettle();
      expect(find.text('2 items'), findsOneWidget);
      expect(find.text('TZS 10,000,000,000'), findsOneWidget);

      // An unknown code offers to add it as a new product.
      await _typeCode(tester, '60015334');
      expectNoOverflow(tester, 'unknown');
      expect(find.text('New product'), findsOneWidget);
      expect(find.text('60015334'), findsOneWidget);
      await screenshot(tester, shot, 'scan_cards_${c.name}');

      await tester.tap(find.text('New product'));
      await tester.pumpAndSettle();
      expectNoOverflow(tester, 'quick add');
      await screenshot(tester, shot, 'scan_quick_add_${c.name}');
      await tester.enterText(find.byType(TextField).at(0), 'Cocoa');
      await tester.enterText(find.byType(TextField).at(1), '1,500');
      await tester.pump();
      await tester.tap(find.text('Save and add to cart'));
      await tester.pumpAndSettle();

      // Saved to the product list and sold straight away.
      expect(repos.products.where((p) => p.barcode == '60015334').single.name,
          'Cocoa');
      expect(find.text('New product'), findsNothing);
      expect(find.text('Cocoa'), findsOneWidget);
      expect(find.text('3 items'), findsOneWidget);

      // At 1 the minus removes the item; the card goes away.
      await tester.tap(find.byTooltip('Remove item'));
      await tester.pumpAndSettle();
      expect(find.text('Cocoa'), findsNothing);
      expect(find.text('Ready to scan'), findsOneWidget);
      expect(find.text('2 items'), findsOneWidget);

      // "More details" opens the full form with the scanned code.
      await _typeCode(tester, '11111777887');
      await tester.tap(find.text('New product'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('More details'));
      await tester.pumpAndSettle();
      expect(find.text('Add product page 11111777887'), findsOneWidget);
      appRouter.pop();
      await tester.pumpAndSettle();

      // Camera controls switch state.
      await tester.tap(find.byTooltip('Turn torch on'));
      await tester.pump();
      expect(find.byTooltip('Turn torch off'), findsOneWidget);
      await tester.tap(find.byTooltip('Pause scanner'));
      await tester.pumpAndSettle();
      expect(find.text('Scanner paused'), findsOneWidget);
      expectNoOverflow(tester, 'paused');
      await tester.tap(find.text('Resume'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('View cart'));
      await tester.pumpAndSettle();
      expect(find.text('Checkout page'), findsOneWidget);
      appRouter.pop();
      await tester.pumpAndSettle();

      // A held sale shows a card that brings it back.
      billing.add(HoldCartEvent());
      await tester.pumpAndSettle();
      expect(find.text('View cart'), findsNothing);
      expect(find.text('1 held sale'), findsOneWidget);
      expectNoOverflow(tester, 'held card');
      await screenshot(tester, shot, 'scan_held_${c.name}');
      await tester.tap(find.text('1 held sale'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resume sale'));
      await tester.pumpAndSettle();
      expect(find.text('Checkout page'), findsOneWidget);
      expect(billing.state.cartItems.single.quantity, 2);
      expect(billing.state.heldCarts, isEmpty);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await productBloc.close();
        await billing.close();
      });
    });
  }
}
