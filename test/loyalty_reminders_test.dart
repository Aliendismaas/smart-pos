import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/features/invoices/presentation/invoices_cubit.dart';
import 'package:billing_app/features/invoices/data/invoice_service.dart';
import 'package:billing_app/config/routes/app_routes.dart';
import 'package:billing_app/core/data/day_box.dart';
import 'package:billing_app/core/l10n/l10n.dart';
import 'package:billing_app/core/services/receipt_doc.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/utils/whatsapp.dart';
import 'package:billing_app/features/billing/presentation/bloc/billing_bloc.dart';
import 'package:billing_app/features/catalogue/catalogue.dart';
import 'package:billing_app/features/catalogue/catalogue_pdf.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/debt_reminder.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/customers/presentation/customers_cubit.dart';
import 'package:billing_app/features/expenses/domain/entities/expense.dart';
import 'package:billing_app/features/home/presentation/pages/home_tab_page.dart';
import 'package:billing_app/features/inventory/domain/expiry.dart';
import 'package:billing_app/features/inventory/domain/purchase_order.dart';
import 'package:billing_app/features/inventory/domain/stock_move.dart';
import 'package:billing_app/features/inventory/presentation/inventory_cubit.dart';
import 'package:billing_app/features/invoices/invoice_pdf.dart';
import 'package:billing_app/features/loyalty/loyalty.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/product/presentation/bloc/product_bloc.dart';
import 'package:billing_app/features/reminders/reminder_service.dart';
import 'package:billing_app/features/reminders/reminder_watcher.dart';
import 'package:billing_app/features/reminders/reminders.dart';
import 'package:billing_app/features/safety/activity_log.dart';
import 'package:billing_app/features/sales/data/repositories/sales_repository_impl.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_points.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/sale_returns.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/shop/data/repositories/shop_repository_impl.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/widgets.dart' as pw;

import 'support/memory_expenses.dart';
import 'support/memory_products.dart';
import 'support/sync_harness.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

final _now = DateTime(2026, 12, 18, 9);
final _asha = Customer(
    id: 'c1',
    name: 'Asha Mollel',
    phone: '0754 111 222',
    createdAt: DateTime(2026));
final _juma = Customer(id: 'c2', name: 'Juma', createdAt: DateTime(2026));

const _rules = LoyaltyRules(on: true, spend: 1000, value: 10);
const _sugar = Product(
    id: 'p1',
    name: 'Sukari 1kg',
    barcode: '6201',
    price: 5000,
    stock: 50,
    category: 'Sugar & salt');

class _Repo implements SalesRepository {
  final List<SaleTransaction> sales;

  _Repo([List<SaleTransaction> initial = const []]) : sales = [...initial];

  @override
  Future<List<SaleTransaction>> getAllSales() async => [...sales];

  @override

  SalesQueries get queries => ListSales(() => [...sales]);

  @override
  Future<void> saveSale(SaleTransaction sale) async => sales.add(sale);
}

BillingBloc _billing(SalesRepository repo) {
  final products = MemoryProductRepository(const [_sugar]);
  return BillingBloc(
    getProductByBarcodeUseCase: GetProductByBarcodeUseCase(products),
    saveSaleUseCase: SaveSaleUseCase(repo),
    adjustStockUseCase: AdjustStockUseCase(products),
  );
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

SaleTransaction _sale(double total,
        {String id = 's1',
        double discount = 0,
        SalePoints? points,
        String method = 'Cash',
        String customer = 'c1',
        DateTime? time,
        double quantity = 2}) =>
    SaleTransaction(
      id: id,
      dateTime: time ?? _now,
      items: [
        SaleItem(
            productId: 'p1',
            productName: 'Sukari 1kg',
            price: (total + discount) / quantity,
            quantity: quantity,
            total: total + discount,
            costPrice: 0),
      ],
      totalAmount: total,
      discountAmount: discount,
      paymentMethod: method,
      customerId: customer,
      customerName: 'Asha Mollel',
      points: points,
    );

/// Keeps what would be on the phone.
class _FakeNotifier implements ReminderNotifier {
  bool says = true;
  bool launched = false;
  List<ReminderNote> planned = [];
  final List<ReminderNote> shown = [];
  int plans = 0;
  VoidCallback? onTap;

  @override
  Future<bool> allowed() async => says;

  @override
  Future<bool> ask() async => says;

  @override
  Future<void> plan(List<ReminderNote> notes) async {
    plans++;
    planned = notes;
  }

  @override
  Future<void> showNow(ReminderNote note) async => shown.add(note);

  @override
  Future<bool> start(VoidCallback onTap) async {
    this.onTap = onTap;
    return launched;
  }
}

void main() {
  late _FakeNotifier notifier;

  setUp(() {
    DayBox.clearMemory();
    ReminderSettings.clearMemory();
    ReminderService.reset();
    StaffStore.clearMemory();
    StaffSession.instance.reset();
    notifier = _FakeNotifier();
    ReminderService.notifier = notifier;
  });
  tearDown(() => ReminderService.now = DateTime.now);

  group('points', () {
    test('come from money spent on items', () {
      expect(_rules.pointsFor(5999, 'Cash'), 5);
      expect(_rules.pointsFor(999, 'Cash'), 0);
      expect(_rules.pointsFor(5000, SaleTransaction.payLater), 0);
      expect(
          _rules
              .copyWith(onCredit: true)
              .pointsFor(5000, SaleTransaction.payLater),
          5);
      expect(_rules.copyWith(on: false).pointsFor(5000, 'Cash'), 0);
      expect(_rules.copyWith(spend: 0.1).pointsFor(0.3, 'Cash'), 3);
    });

    test('that can be used stop at the balance, the cart and the minimum', () {
      expect(_rules.usable(80, 5000), 80);
      expect(_rules.usable(800, 5000), 500);
      expect(_rules.usable(800, 5005), 501);
      expect(_rules.usable(80, 0), 0);
      expect(_rules.usable(-5, 5000), 0);
      expect(_rules.copyWith(minimum: 100).usable(80, 5000), 0);
      expect(_rules.copyWith(minimum: 100).usable(100, 5000), 100);
    });

    test('checkout: use some, earn on the rest', () async {
      await LoyaltyStore.saveRules(_rules);
      final repo = _Repo();
      final bloc = _billing(repo)
        ..add(const AddProductToCartEvent(_sugar, quantity: 2))
        ..add(const UsePointsEvent(50));
      await _settle();
      expect(bloc.state.pointsDiscount, 0, reason: 'no customer yet');

      bloc
        ..add(SetCustomerEvent(_asha))
        ..add(const ApplyDiscountEvent(10))
        ..add(const UsePointsEvent(150));
      await _settle();
      expect(bloc.state.itemsPayable, 9000);
      expect(bloc.state.pointsDiscount, 1500);
      expect(bloc.state.totalAmount, 7500);

      bloc.add(const CompleteSaleEvent(pointsBalance: 200));
      await bloc.stream.firstWhere((s) => s.saleCompleted);
      final sale = repo.sales.single;
      expect(sale.totalAmount, 7500);
      expect(sale.discountAmount, 2500);
      expect(sale.plainDiscount, 1000);
      expect(sale.subtotal, 10000);
      expect(
          sale.points,
          const SalePoints(
              earned: 7, used: 150, value: 1500, balance: 200 - 150 + 7));

      bloc.add(ClearCartEvent());
      await _settle();
      expect(bloc.state.pointsToUse, 0);
      await bloc.close();
    });

    test('checkout: a smaller cart uses fewer points', () async {
      await LoyaltyStore.saveRules(_rules);
      final repo = _Repo();
      final bloc = _billing(repo)
        ..add(const AddProductToCartEvent(_sugar, quantity: 2))
        ..add(SetCustomerEvent(_asha))
        ..add(const UsePointsEvent(800));
      await _settle();
      expect(bloc.state.totalAmount, 2000);
      bloc.add(UpdateQuantityEvent(bloc.state.cartItems.single.key, 1));
      await _settle();
      expect(bloc.state.pointsUsed, 500);
      expect(bloc.state.totalAmount, 0);
      bloc.add(const CompleteSaleEvent(pointsBalance: 800));
      await bloc.stream.firstWhere((s) => s.saleCompleted);
      expect(repo.sales.single.points,
          const SalePoints(used: 500, value: 5000, balance: 300));
      await bloc.close();
    });

    test('checkout: never more than the customer has', () async {
      await LoyaltyStore.saveRules(_rules);
      final repo = _Repo();
      final bloc = _billing(repo)
        ..add(const AddProductToCartEvent(_sugar, quantity: 2))
        ..add(SetCustomerEvent(_asha))
        ..add(const UsePointsEvent(100));
      await _settle();
      // Used on another phone meanwhile.
      bloc.add(const CompleteSaleEvent(pointsBalance: 30));
      final s = await bloc.stream.firstWhere((s) => s.error != null);
      expect(s.error, 'Asha Mollel has only 30 points now');
      await _settle();
      expect(repo.sales, isEmpty);
      expect(bloc.state.pointsUsed, 30);

      // Another customer, or a held cart, doesn't take them along.
      bloc.add(HoldCartEvent());
      await _settle();
      expect(bloc.state.pointsToUse, 0);
      expect(bloc.state.heldCarts.single.total, 10000 - 300);
      bloc.add(ResumeHeldCartEvent(bloc.state.heldCarts.single.id));
      await _settle();
      expect(bloc.state.totalAmount, 10000 - 300);
      bloc.add(SetCustomerEvent(_juma));
      await _settle();
      expect(bloc.state.pointsUsed, 0);
      await bloc.close();
    });

    test('no customer or no rules: the sale says nothing about points',
        () async {
      final repo = _Repo();
      final bloc = _billing(repo)
        ..add(const AddProductToCartEvent(_sugar))
        ..add(SetCustomerEvent(_asha))
        ..add(const CompleteSaleEvent());
      await bloc.stream.firstWhere((s) => s.saleCompleted);
      expect(repo.sales.single.points, isNull);
      await bloc.close();
    });

    test('balances add up sales and points given by hand', () async {
      await LoyaltyStore.saveRules(_rules);
      await LoyaltyStore.give(_asha, 20, note: 'Holiday');
      await LoyaltyStore.give(_asha, -5);
      await LoyaltyStore.give(_juma, 3);
      final sales = [
        _sale(5000, points: const SalePoints(earned: 5)),
        _sale(3000,
            id: 's2',
            discount: 100,
            points: const SalePoints(earned: 3, used: 10, value: 100)),
      ];
      expect(LoyaltyStore.balances(sales, LoyaltyStore.entries()),
          {'c1': 20 - 5 + 5 + 3 - 10, 'c2': 3});
      expect(LoyaltyStore.balanceOf('c1', sales), 13);

      // New rules change nothing already given.
      await LoyaltyStore.saveRules(_rules.copyWith(spend: 5000, value: 50));
      expect(LoyaltyStore.balanceOf('c1', sales), 13);
    });

    test('returns undo their share, and all of it in the end', () {
      final sale = _sale(8500,
          discount: 500,
          quantity: 3,
          points: const SalePoints(earned: 8, used: 50, value: 500));
      final all = <SaleTransaction>[sale];
      var change = 0;
      var value = 0.0;
      for (var i = 0; i < 3; i++) {
        final r = SaleReturns.build(
            sale: sale,
            quantities: const {0: 1},
            refundMethod: 'Cash',
            all: all,
            id: 'r$i')!;
        expect(r.points!.earned, lessThan(0));
        expect(r.points!.used, lessThan(0));
        change += r.points!.change;
        value += r.points!.value;
        all.add(r);
      }
      expect(change, -(8 - 50));
      expect(value, -500);
      expect(all.fold<double>(0, (s, t) => s + t.totalAmount), 0);
      expect(LoyaltyStore.balances(all, const []), {'c1': 0});
    });

    test('a receipt shows points apart from the discount', () {
      final sale = _sale(7500,
          discount: 2500,
          points: const SalePoints(
              earned: 7, used: 150, value: 1500, balance: 57));
      final doc = ReceiptDoc.of(sale, const Shop(name: 'Duka'));
      expect(doc.discount, 1000);
      expect(doc.pointsValue, 1500);
      expect(doc.subtotal - doc.discount - doc.pointsValue, doc.total);
      expect(doc.details, contains(('Points earned', '7')));
      expect(doc.details, contains(('Your points now', '57')));
      final text = doc.toMessage();
      expect(text, contains('Discount: -TZS 1,000'));
      expect(text, contains('Points used (150): -TZS 1,500'));

      final refund = SaleReturns.build(
          sale: sale,
          quantities: const {0: 2},
          refundMethod: 'Cash',
          all: [sale],
          id: 'r')!;
      final back = ReceiptDoc.of(refund, const Shop());
      expect(back.details, contains(('Points taken back', '7')));
      expect(back.details, contains(('Points given back', '150')));
    });
  });

  group('debts', () {
    CustomerAccount account(List<SaleTransaction> sales,
            {List<DebtPayment> payments = const [], Customer? customer}) =>
        CustomerAccount.build([customer ?? _asha], payments, sales)['c1']!;
    SaleTransaction credit(double total, int day, [String? id]) =>
        _sale(total,
            id: id ?? 'd$day',
            method: SaleTransaction.payLater,
            time: DateTime(2026, 12, day, 15));
    DebtPayment paid(double amount) => DebtPayment(
        id: 'p$amount',
        customerId: 'c1',
        amount: amount,
        method: 'Cash',
        time: _now);

    test('are as old as the oldest sale not paid yet', () {
      final sales = [credit(5000, 2), credit(3000, 9), credit(2000, 16)];
      expect(account(sales).owingSince!.day, 2);
      expect(account(sales, payments: [paid(4000)]).owingSince!.day, 2);
      expect(account(sales, payments: [paid(5000)]).owingSince!.day, 9);
      expect(account(sales, payments: [paid(8000)]).owingSince!.day, 16);
      expect(account(sales, payments: [paid(10000)]).owingSince, isNull);
      final back = SaleReturns.build(
          sale: sales.first,
          quantities: const {0: 2},
          refundMethod: SaleTransaction.payLater,
          all: sales,
          id: 'r')!;
      expect(account([...sales, back]).owingSince!.day, 9);
    });

    test('a promise is kept on the customer and ends with the debt', () {
      final asha = _asha.copyWith(promised: DateTime(2026, 12, 20));
      expect(Customer.fromMap(asha.toMap()), asha);
      expect(Customer.fromMap(_asha.toMap()).promised, isNull);
      expect(asha.copyWith(name: 'Asha M').promised, DateTime(2026, 12, 20));
      expect(asha.copyWith(clearPromised: true).promised, isNull);
      expect(account([credit(5000, 2)], customer: asha).promise,
          DateTime(2026, 12, 20));
      // Paid, then bought again later: the old promise isn't about this.
      final old = _asha.copyWith(promised: DateTime(2026, 12, 5));
      expect(
          account([credit(5000, 2), credit(1000, 16)],
                  customer: old, payments: [paid(5000)])
              .promise,
          isNull);
    });

    test('the WhatsApp message says how much and how to pay', () async {
      final links = <Uri>[];
      WhatsApp.openLink = (uri) async {
        links.add(uri);
        return true;
      };
      addTearDown(WhatsApp.resetOpenLink);
      await DebtReminder.send(
          account([credit(5000, 2)]),
          const Shop(
              name: 'Duka la Neema', lipaNumbers: {'M-Pesa': '5123456'}));
      expect(links.single.path, '/255754111222');
      final text = links.single.queryParameters['text']!;
      expect(text, startsWith('Hello Asha Mollel,\n'));
      expect(text, contains('Duka la Neema'));
      expect(text, contains('*TZS 5,000*'));
      expect(text, contains('5123456'));
    });
  });

  group('reminders', () {
    const settings = ReminderSettings(on: true);

    ReminderData data({Customer? customer}) {
      const milk = Product(
          id: 'p2',
          name: 'Maziwa',
          barcode: '2',
          price: 1500,
          stock: 10,
          trackStock: true);
      return ReminderData(
        accounts: CustomerAccount.build([
          customer ?? _asha,
          _juma,
        ], const [], [
          _sale(5000,
              method: SaleTransaction.payLater, time: DateTime(2026, 12, 2)),
          _sale(2000,
              id: 's9',
              customer: 'c2',
              method: SaleTransaction.payLater,
              time: DateTime(2026, 12, 16)),
        ]),
        products: [
          milk,
          const Product(
              id: 'p3',
              name: 'Unga',
              barcode: '3',
              price: 1,
              stock: 0,
              trackStock: true),
        ],
        expiry: ExpiryBook.compute([
          milk
        ], [
          StockMove(
            id: 'm1',
            time: DateTime(2026, 12),
            productId: 'p2',
            productName: 'Maziwa',
            quantity: 10,
            kind: StockMoveKind.received,
            expiry: DateTime(2026, 12, 25),
          ),
        ], const []),
        orders: [
          OrderProgress.of(
              PurchaseOrder(
                id: 'o1',
                number: 'PO-0001',
                supplierName: 'Azam',
                date: DateTime(2026, 12, 10),
                expected: DateTime(2026, 12, 20),
                lines: const [
                  OrderLine(
                      productId: 'p2',
                      productName: 'Maziwa',
                      quantity: 5,
                      unitCost: 1),
                ],
              ),
              const []),
        ],
        expenses: [
          Expense(
              id: 'e1',
              title: 'Pango',
              description: '',
              amount: 200000,
              dateTime: DateTime(2026, 11, 3),
              category: 'Rent',
              type: 'recurring',
              frequency: 'monthly'),
        ],
        expiryDays: 3,
      );
    }

    List<String> titles(ReminderKind kind, DateTime day,
            [ReminderData? d, ReminderSettings s = settings]) =>
        [for (final i in (d ?? data()).of(kind, day, s)) i.title];

    test('each kind shows on its days', () {
      expect(titles(ReminderKind.debts, _now), ['Asha Mollel']);
      expect(titles(ReminderKind.debts, DateTime(2026, 12, 23)),
          ['Asha Mollel', 'Juma']);
      expect(
          titles(ReminderKind.debts, _now, null,
              settings.copyWith(debtDays: 30)),
          isEmpty);

      final promised =
          data(customer: _asha.copyWith(promised: DateTime(2026, 12, 20)));
      expect(titles(ReminderKind.debts, _now, promised), isEmpty);
      var item = promised
          .of(ReminderKind.debts, DateTime(2026, 12, 20, 8), settings)
          .single;
      expect(item.detail, 'Owes TZS 5,000 · promised to pay today');
      expect(item.urgent, isFalse);
      item = promised
          .of(ReminderKind.debts, DateTime(2026, 12, 21, 8), settings)
          .single;
      expect(item.detail, endsWith('promised to pay on 20 Dec'));
      expect(item.urgent, isTrue);

      expect(titles(ReminderKind.stock, _now), ['Unga']);
      expect(titles(ReminderKind.expiry, _now), isEmpty);
      expect(titles(ReminderKind.expiry, DateTime(2026, 12, 22)), ['Maziwa']);
      expect(
          data()
              .of(ReminderKind.expiry, DateTime(2026, 12, 26), settings)
              .single
              .urgent,
          isTrue);
      expect(titles(ReminderKind.orders, DateTime(2026, 12, 19)), isEmpty);
      expect(titles(ReminderKind.orders, DateTime(2026, 12, 20)), ['Azam']);
      expect(titles(ReminderKind.expenses, _now), ['Pango']);
      expect(titles(ReminderKind.expenses, DateTime(2027, 1, 2)), isEmpty);
    });

    test('one note a day, each written for its own day', () {
      final notes = ReminderService.notes(data(), settings, _now);
      expect(notes, hasLength(ReminderService.daysAhead));
      // 08:00 has passed today.
      expect(notes.first.at, DateTime(2026, 12, 19, 8));
      expect(notes.last.at, DateTime(2027, 1, 1, 8));
      expect(notes.first.lines, [
        '1 customer to ask for payment: TZS 5,000',
        '1 product needs restocking',
        '1 monthly expense to add',
      ]);
      expect(notes[4].lines, [
        '2 customers to ask for payment: TZS 7,000',
        '1 product needs restocking',
        '1 batch expired or expires soon',
        '1 order should arrive',
        '1 monthly expense to add',
      ]);
      expect('$notes', isNot(contains('Asha')));

      expect(
          ReminderService.notes(data(), settings.copyWith(hour: 20), _now)
              .first
              .at,
          DateTime(2026, 12, 18, 20));
      expect(
          ReminderService.notes(data(), settings.copyWith(on: false), _now),
          isEmpty);
      expect(
          ReminderService.notes(
              data(),
              settings.copyWith(off: {...ReminderKind.values}),
              _now),
          isEmpty);
      expect(
          ReminderService.notes(const ReminderData(), settings, _now), isEmpty);
    });

    test('plans again only when something changed', () async {
      ReminderService.now = () => _now;
      await settings.save();
      await ReminderService.refresh(data());
      await ReminderService.refresh(data());
      expect(notifier.plans, 1);
      expect(notifier.planned, isNotEmpty);
      await settings.copyWith(off: {ReminderKind.stock}).save();
      await ReminderService.refresh(data());
      expect(notifier.plans, 2);
      expect(notifier.planned.first.lines, hasLength(2));
      await settings.copyWith(on: false).save();
      await ReminderService.refresh(data());
      expect(notifier.planned, isEmpty);
    });
  });

  group('catalogue', () {
    final products = [
      _sugar,
      const Product(
          id: 'p2',
          name: 'Unga',
          barcode: '2',
          price: 2000,
          wholesalePrice: 1800,
          unit: 'Kg',
          packName: 'Bag',
          packSize: 25,
          stock: 0,
          trackStock: true),
    ];
    const shop = Shop(
        name: 'Duka la Neema',
        phoneNumber: '0712 345 678',
        addressLine1: 'Kariakoo');

    test('as a message', () {
      expect(
          Catalogue.message(products, shop,
              const CatalogueOptions(note: 'Tunaleta bure')),
          '*Duka la Neema*\n'
          'Tunaleta bure\n'
          '\n'
          '*Sugar & salt*\n'
          '• Sukari 1kg – TZS 5,000\n'
          '\n'
          '*Other products*\n'
          '• Unga – TZS 2,000 / Kg – Bag of 25: TZS 50,000 – Out of stock\n'
          '\n'
          'Order on 0712 345 678\n'
          'Kariakoo');
      expect(
          Catalogue.message(products, shop,
              const CatalogueOptions(prices: CataloguePrices.wholesale)),
          contains('• Unga – TZS 1,800 / Kg – Bag of 25: TZS 45,000'));
      expect(
          Catalogue.message(products, shop,
              const CatalogueOptions(prices: CataloguePrices.none)),
          isNot(contains('TZS')));
    });

    test('as a PDF, with cut-out, missing and broken photos', () async {
      InvoicePdf.theme = () async => pw.ThemeData.withFont(
            base: pw.Font.ttf(ByteData.sublistView(
                File('assets/fonts/Inter-Regular.ttf').readAsBytesSync())),
            bold: pw.Font.ttf(ByteData.sublistView(
                File('assets/fonts/Inter-Bold.ttf').readAsBytesSync())),
          );
      final dir = await Directory.systemTemp.createTemp('catalogue');
      addTearDown(() => dir.deleteSync(recursive: true));
      final photo = img.Image(width: 900, height: 600, numChannels: 4);
      img.fillCircle(photo,
          x: 450, y: 300, radius: 250, color: img.ColorRgba8(220, 120, 30, 255));
      final good = File('${dir.path}/a.png')
        ..writeAsBytesSync(img.encodePng(photo));
      final broken = File('${dir.path}/b.jpg')..writeAsStringSync('no photo');
      final many = [
        for (var i = 0; i < 61; i++)
          Product(
            id: 'x$i',
            name: 'Bidhaa yenye jina refu kidogo namba $i',
            barcode: '$i',
            price: 1000.0 + i,
            category: i < 30 ? 'Drinks' : '',
            imagePath: switch (i % 4) {
              0 => good.path,
              1 => broken.path,
              2 => '${dir.path}/gone.jpg',
              _ => null,
            },
          ),
      ];
      final bytes = await CataloguePdf.build(
          many, shop, const CatalogueOptions(note: 'Tunaleta bure mjini'),
          now: _now);
      expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
      expect(bytes.length, lessThan(2000000));
      final list = await CataloguePdf.build(
          many, shop, const CatalogueOptions(photos: false),
          now: _now);
      expect(list.length, lessThan(bytes.length));
      const out = String.fromEnvironment('SCREENSHOT_DIR');
      if (out.isNotEmpty) {
        File('$out/catalogue.pdf').writeAsBytesSync(bytes);
        File('$out/price_list.pdf').writeAsBytesSync(list);
      }
    });
  });

  group('on a real phone', () {
    late FakeSyncServer server;
    late TestPhone a;
    late TestPhone b;

    setUp(() async {
      server = FakeSyncServer();
      SyncService.client = server.client;
      SyncService.autoSync = false;
      a = await TestPhone.create('points_a');
      b = await TestPhone.create('points_b');
      await a.open();
    });
    tearDown(() async {
      await a.destroy();
      await b.destroy();
    });

    Future<void> sync() async {
      final r = await SyncService.performSync();
      expect(r.success, isTrue, reason: r.message);
    }

    test('two phones agree on points, rules and promises', () async {
      final sales = SalesRepositoryImpl();
      Future<int> balance() async =>
          LoyaltyStore.balanceOf('c1', await sales.getAllSales());

      await CustomerStore()
          .saveCustomer(_asha.copyWith(promised: DateTime(2026, 12, 20)));
      await LoyaltyStore.saveRules(_rules);
      await LoyaltyStore.give(_asha, 100);
      final sale = _sale(4500,
          discount: 500,
          points:
              const SalePoints(earned: 4, used: 50, value: 500, balance: 54));
      await sales.saveSale(sale);
      await a.open();
      expect((await sales.getAllSales()).single.points, sale.points);
      expect(await balance(), 54);
      var r = await SyncService.register(
          serverUrl: 'http://x',
          businessName: 'Duka',
          name: 'Asha',
          email: 'a@b.c',
          password: 'secret12');
      expect(r.success, isTrue, reason: r.message);
      await sync();

      await b.open();
      r = await SyncService.connect(
          serverUrl: 'http://x', email: 'a@b.c', password: 'secret12');
      expect(r.success, isTrue, reason: r.message);
      expect(LoyaltyStore.rules, _rules);
      expect(
          CustomerStore().customers().single.promised, DateTime(2026, 12, 20));
      expect((await sales.getAllSales()).single.points, sale.points);
      expect(await balance(), 54);
      await sales.saveSale(SaleReturns.build(
          sale: sale,
          quantities: const {0: 2},
          refundMethod: 'Cash',
          all: [sale])!);
      await LoyaltyStore.give(_asha, -10);
      expect(await balance(), 90);
      await sync();

      await a.open();
      await sync();
      expect(await balance(), 90);
    });

    test('the log says who changed points, not that points were a discount',
        () async {
      final sales = SalesRepositoryImpl();
      await LoyaltyStore.saveRules(_rules);
      await LoyaltyStore.give(_asha, 5, note: 'Zawadi');
      await LoyaltyStore.give(_asha, -5);
      await sales.saveSale(_sale(4500,
          discount: 500, points: const SalePoints(used: 50, value: 500)));
      expect(ActivityLog.all().map((e) => e.kind).toSet(), {
        ActivityKind.loyaltyChanged,
        ActivityKind.pointsGiven,
        ActivityKind.pointsTaken,
      });
      await sales.saveSale(_sale(4000,
          id: 's2',
          discount: 1000,
          points: const SalePoints(used: 50, value: 500)));
      expect(
          ActivityLog.all()
              .singleWhere((e) => e.kind == ActivityKind.discount)
              .amount,
          500);
    });

    test('settings stay on the phone', () async {
      const s = ReminderSettings(
          on: true,
          hour: 6,
          minute: 30,
          off: {ReminderKind.orders},
          debtDays: 14);
      await s.save();
      await const CatalogueOptions(
              prices: CataloguePrices.wholesale, photos: false, note: 'Hi')
          .save();
      await a.open();
      expect(ReminderSettings.current, s);
      expect(
          CatalogueOptions.load(),
          const CatalogueOptions(
              prices: CataloguePrices.wholesale, photos: false, note: 'Hi'));
    });
  });

  group('screens', () {
    setUpAll(loadAppFonts);
    late GlobalKey shot;
    late TestPhone phone;
    late _Repo repo;
    final today = DateTime.now();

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

    Finder key(String k) => find.byKey(ValueKey(k));
    Finder field(String k) =>
        find.descendant(of: key(k), matching: find.byType(TextField));

    Future<void> clearSnacks(WidgetTester tester) async {
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .clearSnackBars();
      await tester.pumpAndSettle();
    }

    Future<void> open(WidgetTester tester,
        ({String name, Size size, bool dark, double scale}) c, String path,
        {List<SaleTransaction> sales = const [],
        bool watch = false,
        Future<void> Function()? before}) async {
      setScreen(tester, c.size, c.scale);
      await tester.runAsync(() async {
        SyncService.autoSync = false;
        phone = await TestPhone.create('points');
        await phone.open(inMemory: true);
        await ShopRepositoryImpl().updateShop(const Shop(
            name: 'Duka la Neema',
            phoneNumber: '0712 345 678',
            lipaNumbers: {'M-Pesa': '5123456'}));
        await CustomerStore().saveCustomer(_asha);
        await before?.call();
      });
      repo = _Repo(sales);
      final products = MemoryProductRepository(const [
        _sugar,
        Product(
            id: 'p2',
            name: 'Mchele wa Mbeya 5kg',
            barcode: '6202',
            price: 16000,
            stock: 0,
            trackStock: true,
            category: 'Rice & flour'),
        Product(
            id: 'p3',
            name: 'Maji 500ml',
            barcode: '6203',
            price: 600,
            wholesalePrice: 450,
            category: 'Drinks'),
      ]);
      final shopRepo = ShopRepositoryImpl();
      shot = GlobalKey();
      final router = buildAppRouter(
          initialLocation: path, navigatorKey: GlobalKey<NavigatorState>());
      Widget app = RepaintBoundary(
        key: shot,
        child: ValueListenableBuilder(
          valueListenable: L10n.language,
          builder: (context, _, __) => MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: c.dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            routerConfig: router,
          ),
        ),
      );
      if (watch) app = ReminderWatcher(router: router, child: app);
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
                    saveSaleUseCase: SaveSaleUseCase(repo),
                    getAllSalesUseCase: GetAllSalesUseCase(repo),
                  )..add(LoadDashboardEvent())),
          BlocProvider(
              create: (_) => ShopBloc(
                    getShopUseCase: GetShopUseCase(shopRepo),
                    updateShopUseCase: UpdateShopUseCase(shopRepo),
                  )..add(LoadShopEvent())),
          BlocProvider(create: (_) => _billing(repo)),
          BlocProvider(create: (_) => InventoryCubit(products: products)),
          BlocProvider(create: (_) => CustomersCubit(CustomerStore())),
          BlocProvider(create: (_) => memoryExpenseBloc()),
          // Home's Invoices card, as in main.dart.
          BlocProvider(
              create: (_) => InvoicesCubit(
                  InvoiceService(sales: repo, products: products))),
        ],
        child: app,
      ));
      await tester.pumpAndSettle();
    }

    Future<void> finish(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(phone.destroy);
    }

    for (final c in layoutCases) {
      testWidgets('loyalty: ${c.name}', (tester) async {
        await open(tester, c, '/loyalty', sales: [
          _sale(40000,
              id: 'old',
              points: const SalePoints(earned: 40),
              time: today.subtract(const Duration(days: 3))),
        ]);
        expectNoOverflow(tester, 'off');
        await tap(tester, key('loyalty-on'));
        await see(tester, key('loyalty-example'));
        expect(
            find.textContaining('gets 50 points, worth TZS 500. You give back '
                '1%'),
            findsOneWidget);
        await tester.enterText(field('loyalty-value'), '200');
        await tester.pumpAndSettle();
        expect(find.textContaining('That is a lot.'), findsOneWidget);
        await tester.enterText(field('loyalty-value'), '20');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'rules');
        await screenshot(tester, shot, 'loyalty_rules_${c.name}');
        await tester.tap(key('loyalty-save'));
        await tester.pumpAndSettle();
        await clearSnacks(tester);
        expect(LoyaltyStore.rules, _rules.copyWith(value: 20));
        expect(key('loyalty-save'), findsNothing);

        // The customer: 40 points, 10 more by hand.
        await tap(tester, find.text('Asha Mollel'));
        await see(tester, key('customer-points'));
        expect(find.text('Worth TZS 800'), findsOneWidget);
        await tap(tester, key('customer-points'));
        await tester.enterText(field('give-points-field'), '10');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'give');
        await screenshot(tester, shot, 'loyalty_give_${c.name}');
        await tap(tester, key('give-points-save'));
        await clearSnacks(tester);
        await see(tester, key('customer-points'));
        expect(find.text('Worth TZS 1,000'), findsOneWidget);
        await tap(tester, key('customer-points'));
        await tap(tester, find.text('Take off'));
        await tester.enterText(field('give-points-field'), '51');
        await tester.pumpAndSettle();
        expect(find.text("They don't have that many."), findsOneWidget);
        expectNoOverflow(tester, 'take');
        await finish(tester);
      });

      testWidgets('paying with points: ${c.name}', (tester) async {
        await open(tester, c, '/home', sales: [
          _sale(40000,
              id: 'old',
              points: const SalePoints(earned: 40),
              time: today.subtract(const Duration(days: 3))),
        ], before: () async {
          await LoyaltyStore.saveRules(_rules);
        });
        final context = tester.element(find.byType(HomeTabPage));
        context.read<BillingBloc>()
          ..add(const AddProductToCartEvent(_sugar, quantity: 2))
          ..add(SetCustomerEvent(_asha));
        await tester.pumpAndSettle();
        GoRouter.of(context).go('/checkout');
        await tester.pumpAndSettle();
        await see(tester, key('points-tile'));
        expect(find.text('40 points'), findsOneWidget);
        expect(find.text('+10 with this sale'), findsOneWidget);
        await tap(tester, key('use-points'));
        expect(find.text('Takes TZS 400 off'), findsOneWidget);
        await tester.enterText(field('use-points-field'), '41');
        await tester.pumpAndSettle();
        expect(find.text('At most 40 on this sale.'), findsOneWidget);
        await tester.enterText(field('use-points-field'), '30');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'use');
        await screenshot(tester, shot, 'points_use_${c.name}');
        await tap(tester, key('use-points-apply'));
        expect(find.text('+9 with this sale'), findsOneWidget);
        await see(tester, find.text('Points used (30)'));
        expectNoOverflow(tester, 'checkout');
        await screenshot(tester, shot, 'points_checkout_${c.name}');
        await tester.tap(find.textContaining('· Save').last);
        await tester.pump();
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        final sale = repo.sales.last;
        expect(sale.totalAmount, 9700);
        expect(
            sale.points,
            const SalePoints(
                earned: 9, used: 30, value: 300, balance: 40 - 30 + 9));
        await finish(tester);
      });

      testWidgets('catalogue: ${c.name}', (tester) async {
        final texts = <(String, String?)>[];
        CatalogueShare.message =
            (text, photo) async => texts.add((text, photo));
        addTearDown(CatalogueShare.reset);
        await open(tester, c, '/catalogue');
        expectNoOverflow(tester, 'catalogue');
        await screenshot(tester, shot, 'catalogue_${c.name}');
        await see(tester, find.text('2 products to send'));
        await tap(tester, key('catalogue-hide-out'));
        await see(tester, key('catalogue-p2'));
        await see(tester, find.text('3 products to send'));
        await tap(tester, key('catalogue-p2'));
        await see(tester, find.text('2 products to send'));
        await tap(tester, find.text('Drinks'));
        await tap(tester, find.text('Wholesale'));
        await see(tester, find.text('1 product to send'));
        expectNoOverflow(tester, 'one category');
        await tester.enterText(key('catalogue-note'), 'Karibu');
        await tester.pumpAndSettle();
        await tester.tap(key('catalogue-text'));
        await tester.pumpAndSettle();
        expect(
            texts.single.$1,
            startsWith('*Duka la Neema*\nKaribu\n\n*Drinks*\n'
                '• Maji 500ml – TZS 450\n'));
        await tap(tester, find.text('Untick all'));
        await tester.tap(key('catalogue-text'), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(texts, hasLength(1), reason: 'nothing to send');
        await finish(tester);
      });

      testWidgets('reminders: ${c.name}', (tester) async {
        final links = <Uri>[];
        WhatsApp.openLink = (uri) async {
          links.add(uri);
          return true;
        };
        addTearDown(WhatsApp.resetOpenLink);
        await open(tester, c, '/home', sales: [
          _sale(25000,
              id: 'owed',
              method: SaleTransaction.payLater,
              time: today.subtract(const Duration(days: 12))),
        ]);
        await tap(tester, find.byTooltip('Reminders'));
        await see(tester, find.text('Owes TZS 25,000 · for 12 days'));
        await see(tester, find.text('Out of stock'));
        expectNoOverflow(tester, 'list');
        await screenshot(tester, shot, 'reminders_${c.name}');
        await tap(tester, find.byTooltip('Remind on WhatsApp'));
        expect(links.single.path, '/255754111222');

        // Not allowed by the phone, then allowed.
        notifier.says = false;
        await tap(tester, key('reminders-turn-on'));
        expect(find.text('Notifications are blocked'), findsOneWidget);
        expectNoOverflow(tester, 'blocked');
        await tester.tap(find.text('Not now'));
        await tester.pumpAndSettle();
        expect(ReminderSettings.current.on, isFalse);
        notifier.says = true;
        await tap(tester, key('reminders-turn-on'));
        expect(ReminderSettings.current.on, isTrue);
        expect(notifier.planned, hasLength(ReminderService.daysAhead));
        expect(key('reminders-turn-on'), findsNothing);
        await clearSnacks(tester);

        await tap(tester, find.byTooltip('Reminder settings'));
        expectNoOverflow(tester, 'settings');
        await screenshot(tester, shot, 'reminder_settings_${c.name}');
        await tap(tester, key('reminders-stock'));
        expect(notifier.planned.first.lines,
            ['1 customer to ask for payment: TZS 25,000']);
        await tap(tester, key('reminders-debt-days'));
        await tester.tap(find.text('14 days').last);
        await tester.pumpAndSettle();
        // Nothing tomorrow; the debt is 14 days old the day after.
        expect(notifier.planned.length, greaterThan(10));
        expect(
            notifier.planned.first.at.isAfter(DateTime(
                today.year, today.month, today.day + 1, 23)),
            isTrue);
        await tap(tester, key('reminders-test'));
        expect(notifier.shown.single.lines, ['Nothing to do now']);
        await clearSnacks(tester);
        expectNoOverflow(tester, 'settings end');
        await screenshot(tester, shot, 'reminder_settings_end_${c.name}');
        await tap(tester, key('reminders-on'));
        expect(notifier.planned, isEmpty);
        await finish(tester);
      });

      testWidgets('a promised day: ${c.name}', (tester) async {
        await open(tester, c, '/customers/c1', sales: [
          _sale(25000,
              id: 'owed',
              method: SaleTransaction.payLater,
              time: today.subtract(const Duration(days: 12))),
        ]);
        expect(find.text('Remind on WhatsApp'), findsOneWidget);
        await see(tester, key('promise'));
        expectNoOverflow(tester, 'customer');
        await screenshot(tester, shot, 'customer_owes_${c.name}');
        await tap(tester, key('promise'));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        final promised = CustomerStore().customers().single.promised!;
        expect((promised.month, promised.day), (today.month, today.day));
        await tap(tester, key('promise'));
        await tester.tap(find.text('No date').last);
        await tester.pumpAndSettle();
        expect(CustomerStore().customers().single.promised, isNull);
        await finish(tester);
      });
    }

    testWidgets('the watcher plans after changes and opens from a tap',
        (tester) async {
      await open(tester, layoutCases[1], '/home', watch: true,
          before: () async {
        await const ReminderSettings(on: true).save();
      });
      await tester.pump(const Duration(seconds: 6));
      await tester.pump();
      expect(notifier.planned, isNotEmpty);
      final plans = notifier.plans;
      await tester.pump(const Duration(seconds: 20));
      expect(notifier.plans, plans);

      await const ReminderSettings(on: true, hour: 5).save();
      await tester.pump(const Duration(seconds: 6));
      await tester.pump();
      expect(notifier.planned.first.at.hour, 5);

      notifier.onTap!();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Reminder settings'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('a notification waits for the PIN', (tester) async {
      notifier.launched = true;
      late StaffMember boss;
      await open(tester, layoutCases[1], '/home', watch: true,
          before: () async {
        boss =
            StaffMember.create(name: 'Neema', role: StaffRole.owner, pin: '1234');
        await StaffSession.instance.store.save(boss);
      });
      expect(find.byTooltip('Reminder settings'), findsNothing);
      StaffSession.instance.signInAs(boss);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Reminder settings'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('a cashier sees debts and stock, not the settings',
        (tester) async {
      await open(tester, layoutCases[1], '/home', sales: [
        _sale(25000,
            id: 'owed',
            method: SaleTransaction.payLater,
            time: today.subtract(const Duration(days: 12))),
      ], before: () async {
        await LoyaltyStore.saveRules(_rules);
        final store = StaffSession.instance.store;
        await store.save(
            StaffMember.create(name: 'Neema', role: StaffRole.owner, pin: '1'));
        final till = StaffMember.create(
            name: 'Juma', role: StaffRole.cashier, pin: '2');
        await store.save(till);
        StaffSession.instance.signInAs(till);
      });
      await tap(tester, find.byTooltip('Reminders'));
      expect(find.text('Customers who owe you'), findsOneWidget);
      expect(find.byTooltip('Reminder settings'), findsNothing);
      expect(key('reminders-turn-on'), findsNothing);
      expect(permissionFor('/loyalty'), Permission.manageShop);
      expect(permissionFor('/reminders/settings'), Permission.manageStock);
      expect(permissionFor('/reminders'), isNull);
      expect(permissionFor('/catalogue'), isNull);
      await finish(tester);
    });
  });
}
