import 'package:audioplayers_platform_interface/audioplayers_platform_interface.dart';
import 'package:billing_app/config/routes/app_routes.dart';
import 'package:billing_app/core/data/day_box.dart';
import 'package:billing_app/core/l10n/l10n.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/utils/whatsapp.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/presentation/customers_cubit.dart';
import 'package:billing_app/features/help/help_topics.dart';
import 'package:billing_app/features/help/support.dart';
import 'package:billing_app/features/help/tips.dart';
import 'package:billing_app/features/inventory/presentation/inventory_cubit.dart';
import 'package:billing_app/features/onboarding/onboarding.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/settings/domain/repositories/printer_repository.dart';
import 'package:billing_app/features/settings/presentation/bloc/printer_bloc.dart';
import 'package:billing_app/features/shop/data/repositories/shop_repository_impl.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:billing_app/features/subscription/subscription.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import 'support/memory_expenses.dart';
import 'support/memory_products.dart';
import 'support/sync_harness.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

const _sugar = Product(
    id: 'p1', name: 'Sukari 1kg', barcode: '6201', price: 5000, stock: 50);

class _Sales implements SalesRepository {
  @override
  Future<List<SaleTransaction>> getAllSales() async => [];
  @override
  SalesQueries get queries => ListSales(() => []);

  @override
  Future<void> saveSale(SaleTransaction sale) async {}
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

/// A camera that is always on and never sees anything.
void _fakeCamera(WidgetTester tester) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('dev.steenbakker.mobile_scanner/scanner/method'),
    (call) async => switch (call.method) {
      'state' => 1,
      'request' => true,
      'start' => {
          'textureId': 1,
          'size': {'width': 720.0, 'height': 1280.0},
          'currentTorchState': 0,
          'numberOfCameras': 1,
        },
      _ => null,
    },
  );
  messenger.setMockStreamHandler(
    const EventChannel('dev.steenbakker.mobile_scanner/scanner/event'),
    MockStreamHandler.inline(onListen: (_, __) {}),
  );
}

class _Printer implements PrinterRepository {
  List<BluetoothInfo> devices = [];
  bool answers = true;
  String? mac;
  String? name;
  final List<String> tested = [];

  @override
  Future<List<BluetoothInfo>> scanDevices() async => devices;

  @override
  Future<bool> connect(String macAddress) async => answers;

  @override
  Future<bool> disconnect() async => true;

  @override
  String? getSavedPrinterMac() => mac;

  @override
  String? getSavedPrinterName() => name;

  @override
  Future<void> savePrinterData(String mac, String name) async {
    this.mac = mac;
    this.name = name;
  }

  @override
  Future<void> clearPrinterData() async => mac = name = null;

  @override
  Future<bool> testPrint(String shopName) async {
    if (answers) tested.add(shopName);
    return answers;
  }
}

Map<String, Object?> _subscription(
        {String whatsapp = '0712 345 678', String phone = '0755 000 111'}) =>
    {
      'shop_code': 'SP-AB12',
      'plan': 'Trezora',
      'on_trial': true,
      'ends_at': DateTime.now()
          .add(const Duration(days: 20))
          .toUtc()
          .toIso8601String(),
      'server_time': DateTime.now().toUtc().toIso8601String(),
      'contact': {'whatsapp': whatsapp, 'phone': phone},
    };

void main() {
  late _Printer printer;

  setUp(() {
    DayBox.clearMemory();
    StaffStore.clearMemory();
    StaffSession.instance.reset();
    SubscriptionStore.current.value = null;
    printer = _Printer();
    AppInfo.read = () async => PackageInfo(
        appName: 'Trezora',
        packageName: 'tz.example.pos',
        version: '1.2.0',
        buildNumber: '7');
  });
  tearDown(() {
    Support.reset();
    WhatsApp.resetOpenLink();
    SubscriptionStore.current.value = null;
  });

  testWidgets('the icon on About is packed into the app', (tester) async {
    final icon = await tester.runAsync(
        () => rootBundle.load('assets/images/icon/about_icon.png'));
    expect(icon!.lengthInBytes, greaterThan(1000));
  });

  group('help', () {
    test('every question is different, and every button has a screen', () {
      final answers = [for (final t in HelpTopic.all()) ...t.answers];
      expect({for (final a in answers) a.question}, hasLength(answers.length));
      final router = buildAppRouter(
          initialLocation: '/home', navigatorKey: GlobalKey<NavigatorState>());
      addTearDown(router.dispose);
      for (final a in answers) {
        if (a.route == null) continue;
        expect(
            router.configuration.findMatch(Uri.parse(a.route!)).isError, isFalse,
            reason: a.route);
        expect(a.canOpen, isTrue);
      }
    });

    test('search looks for every word, in any order', () {
      final answer = HelpTopic.all().first.answers.first;
      expect(answer.matches('barcode CAMERA'), isTrue);
      expect(answer.matches('barcode printer'), isFalse);
    });

    test('a message for support says which shop, version and phone', () async {
      SubscriptionStore.current.value = Subscription.fromJson(_subscription());
      final text = await Support.message('Duka la Neema');
      expect(
          text,
          startsWith('Hello, I need help with Trezora.\n\n'
              'Shop: Duka la Neema (SP-AB12)\nApp version: 1.2.0 (7)\nPhone: '));
      expect(text, endsWith('\n\nMy problem: '));
      // Nothing known: no empty lines about it.
      SubscriptionStore.current.value = null;
      AppInfo.read = () async => throw StateError('no version');
      final bare = await Support.message('');
      expect(bare, isNot(contains('Shop:')));
      expect(bare, isNot(contains('version')));
    });

    test('a number that is not a WhatsApp number is not offered', () {
      SubscriptionStore.current.value =
          Subscription.fromJson(_subscription(whatsapp: 'ask us', phone: ''));
      expect(Support.hasContact, isFalse);
    });
  });

  group('on a phone', () {
    late TestPhone phone;

    setUp(() async {
      SyncService.autoSync = false;
      phone = await TestPhone.create('help');
      await phone.open(inMemory: true);
    });
    tearDown(() => phone.destroy());

    test('tips start with a new shop and close one by one', () async {
      expect(Tip.values.where(Tips.shows), isEmpty,
          reason: 'a shop from before tips');
      await Onboarding.markDone();
      expect(Tip.values.where(Tips.shows), Tip.values);
      await Tips.close(Tip.cart);
      await Tips.close(Tip.cart);
      expect(Tips.shows(Tip.cart), isFalse);
      expect(Tips.shows(Tip.sales), isTrue);
      await Tips.start();
      expect(Tips.shows(Tip.cart), isTrue);
    });
  });

  group('screens', () {
    setUpAll(loadAppFonts);
    setUp(() {
      AudioplayersPlatformInterface.instance = _SilentAudio();
      GlobalAudioplayersPlatformInterface.instance = _SilentGlobalAudio();
    });
    late GlobalKey shot;
    late TestPhone phone;
    late GoRouter router;

    Finder key(String k) => find.byKey(ValueKey(k));

    Future<void> see(WidgetTester tester, Finder f) async {
      if (f.evaluate().isEmpty) {
        await tester.drag(
            find.byType(Scrollable).hitTestable().last, const Offset(0, 5000));
        await tester.pumpAndSettle();
      }
      if (f.evaluate().isEmpty) {
        await tester.scrollUntilVisible(f, 200,
            scrollable: find
                .byWidgetPredicate((w) =>
                    w is Scrollable && w.axisDirection == AxisDirection.down)
                .last);
      }
      await tester.ensureVisible(f.first);
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, Finder f) async {
      await see(tester, f);
      await tester.tap(f.first);
      await tester.pumpAndSettle();
    }

    Future<void> clearSnacks(WidgetTester tester) async {
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .clearSnackBars();
      await tester.pumpAndSettle();
    }

    Future<void> open(WidgetTester tester,
        ({String name, Size size, bool dark, double scale}) c, String path,
        {Future<void> Function()? before}) async {
      setScreen(tester, c.size, c.scale);
      _fakeCamera(tester);
      await tester.runAsync(() async {
        SyncService.autoSync = false;
        phone = await TestPhone.create('help');
        await phone.open(inMemory: true);
        await ShopRepositoryImpl().updateShop(const Shop(name: 'Duka la Neema'));
        await before?.call();
      });
      final sales = _Sales();
      final products = MemoryProductRepository(const [_sugar]);
      final shopRepo = ShopRepositoryImpl();
      shot = GlobalKey();
      router = buildAppRouter(
          initialLocation: path, navigatorKey: GlobalKey<NavigatorState>());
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
                    saveSaleUseCase: SaveSaleUseCase(sales),
                    getAllSalesUseCase: GetAllSalesUseCase(sales),
                  )..add(LoadDashboardEvent())),
          BlocProvider(
              create: (_) => ShopBloc(
                    getShopUseCase: GetShopUseCase(shopRepo),
                    updateShopUseCase: UpdateShopUseCase(shopRepo),
                  )..add(LoadShopEvent())),
          BlocProvider(
              create: (_) => BillingBloc(
                    getProductByBarcodeUseCase:
                        GetProductByBarcodeUseCase(products),
                    saveSaleUseCase: SaveSaleUseCase(sales),
                    adjustStockUseCase: AdjustStockUseCase(products),
                  )..add(const AddProductToCartEvent(_sugar))),
          BlocProvider(create: (_) => InventoryCubit(products: products)),
          BlocProvider(create: (_) => CustomersCubit(CustomerStore())),
          BlocProvider(create: (_) => memoryExpenseBloc()),
          BlocProvider(create: (_) => PrinterBloc(repository: printer)),
        ],
        child: RepaintBoundary(
          key: shot,
          child: ValueListenableBuilder(
            valueListenable: L10n.language,
            builder: (context, _, __) => MaterialApp.router(
              debugShowCheckedModeBanner: false,
              theme: c.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              routerConfig: router,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> finish(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(phone.destroy);
    }

    for (final c in layoutCases) {
      testWidgets('help: ${c.name}', (tester) async {
        final links = <Uri>[];
        Future<bool> keep(Uri uri) async {
          links.add(uri);
          return true;
        }

        WhatsApp.openLink = keep;
        Support.openLink = keep;
        await open(tester, c, '/manage');
        await tap(tester, key('manage-help'));
        expectNoOverflow(tester, 'closed');
        const question = 'How do I sell on credit?';
        await tap(tester, find.text(question));
        expect(find.textContaining('then choose Pay later'), findsOneWidget);
        await see(tester, key('help-show-me'));
        expectNoOverflow(tester, 'open');
        await screenshot(tester, shot, 'help_${c.name}');

        // Not connected yet: no number to call.
        await see(tester, find.textContaining('Our number shows here'));
        SubscriptionStore.current.value =
            Subscription.fromJson(_subscription());
        await tester.pumpAndSettle();
        await see(tester, key('help-call'));
        expectNoOverflow(tester, 'contact');
        await screenshot(tester, shot, 'help_contact_${c.name}');
        await tap(tester, key('help-whatsapp'));
        await tap(tester, key('help-call'));
        expect(links.first.path, '/255712345678');
        expect(links.first.queryParameters['text'],
            contains('Duka la Neema (SP-AB12)'));
        expect('${links.last}', 'tel:0755000111');

        await tap(tester, key('help-tips'));
        expect(Tips.shows(Tip.cart), isTrue);
        await clearSnacks(tester);

        await see(tester, key('help-search'));
        await tester.enterText(
            find.descendant(
                of: key('help-search'), matching: find.byType(TextField)),
            'zzz');
        await tester.pumpAndSettle();
        expect(find.text('No answer found'), findsOneWidget);
        expectNoOverflow(tester, 'nothing found');
        await tester.enterText(
            find.descendant(
                of: key('help-search'), matching: find.byType(TextField)),
            'stock arrived');
        await tester.pumpAndSettle();
        await tap(tester, find.text('New stock has arrived'));
        await tap(tester, key('help-show-me'));
        expect(router.state.uri.path, '/inventory/receive');
        await finish(tester);
      });

      testWidgets('about: ${c.name}', (tester) async {
        await open(tester, c, '/manage');
        SubscriptionStore.current.value =
            Subscription.fromJson(_subscription());
        await tap(tester, key('manage-about'));
        expect(find.text('1.2.0 (7)'), findsOneWidget);
        expect(key('about-rate'), findsNothing, reason: 'not on Google Play');
        expectNoOverflow(tester, 'about');
        await tester.runAsync(() => precacheImage(
            tester.widget<Image>(find.byType(Image)).image,
            tester.element(find.byType(Image))));
        await tester.pumpAndSettle();
        await screenshot(tester, shot, 'about_${c.name}');
        await see(tester, find.textContaining('are kept on this phone'));
        expectNoOverflow(tester, 'about end');
        await tap(tester, key('about-licences'));
        expect(find.byType(LicensePage), findsOneWidget);
        await finish(tester);
      });

      testWidgets('printer: ${c.name}', (tester) async {
        await open(tester, c, '/settings');
        expect(find.text('No printer yet'), findsOneWidget);
        expectNoOverflow(tester, 'none');
        await tap(tester, key('printer-find'));
        expect(find.text('No paired devices found.'), findsOneWidget);
        await clearSnacks(tester);
        printer.devices = [
          BluetoothInfo(name: 'MTP-II', macAdress: 'AA:1'),
          BluetoothInfo(name: 'Galaxy Buds', macAdress: 'AA:2'),
        ];
        await tap(tester, key('printer-find'));
        await see(tester, key('printer-AA:2'));
        expectNoOverflow(tester, 'found');
        await screenshot(tester, shot, 'printer_found_${c.name}');

        printer.answers = false;
        await tap(tester, key('printer-AA:2'));
        expect(find.text('Failed to connect to printer'), findsOneWidget);
        expect(printer.mac, isNull);
        await clearSnacks(tester);
        printer.answers = true;
        await tap(tester, key('printer-AA:1'));
        expect(printer.mac, 'AA:1');
        await clearSnacks(tester);
        await see(tester, key('printer-test'));
        expectNoOverflow(tester, 'connected');
        await screenshot(tester, shot, 'printer_${c.name}');
        await tap(tester, key('printer-test'));
        expect(printer.tested, ['Duka la Neema']);
        expect(find.text('Test page sent to the printer'), findsOneWidget);
        await clearSnacks(tester);
        printer.answers = false;
        await tap(tester, key('printer-test'));
        expect(find.textContaining('did not answer'), findsOneWidget);
        await clearSnacks(tester);
        await tap(tester, key('printer-forget'));
        expectNoOverflow(tester, 'forget');
        await tester.tap(find.text('Forget').last);
        await tester.pumpAndSettle();
        expect(printer.mac, isNull);
        await see(tester, find.text('No printer yet'));
        await finish(tester);
      });

      testWidgets('tips: ${c.name}', (tester) async {
        await open(tester, c, '/sales', before: Tips.start);
        for (final (tip, path) in [
          (Tip.sales, '/sales'),
          (Tip.cart, '/checkout'),
          (Tip.customers, '/customers'),
          (Tip.inventory, '/inventory'),
          (Tip.endOfDay, '/end-of-day'),
        ]) {
          router.go(path);
          await tester.pumpAndSettle();
          await see(tester, key('tip-${tip.name}'));
          expect(find.text(tip.title), findsOneWidget, reason: path);
          expectNoOverflow(tester, path);
          await screenshot(tester, shot, 'tip_${tip.name}_${c.name}');
          await tap(tester, key('tip-close-${tip.name}'));
          expect(key('tip-${tip.name}'), findsNothing, reason: path);
          expectNoOverflow(tester, '$path closed');
        }
        expect(Tip.values.where(Tips.shows), isEmpty);
        await finish(tester);
      });
    }

    testWidgets('a cashier gets answers but no buttons to closed screens',
        (tester) async {
      await open(tester, layoutCases[1], '/help', before: () async {
        final store = StaffSession.instance.store;
        await store.save(
            StaffMember.create(name: 'Neema', role: StaffRole.owner, pin: '1'));
        final till = StaffMember.create(
            name: 'Juma', role: StaffRole.cashier, pin: '2');
        await store.save(till);
        StaffSession.instance.signInAs(till);
      });
      await tap(tester, find.text('How much profit did I make?'));
      expect(find.textContaining('Open Profit & loss.'), findsOneWidget);
      expect(key('help-show-me'), findsNothing);
      await finish(tester);
    });

    testWidgets('once on Google Play the app can be rated', (tester) async {
      AppInfo.onPlayStore = true;
      final links = <Uri>[];
      Support.openLink = (uri) async {
        links.add(uri);
        return true;
      };
      await open(tester, layoutCases[1], '/about');
      await tap(tester, key('about-rate'));
      expect('${links.single}', 'market://details?id=tz.example.pos');
      await finish(tester);
    });
  });
}
