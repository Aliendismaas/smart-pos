import 'dart:typed_data';

import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/presentation/customers_cubit.dart';
import 'package:billing_app/features/end_of_day/data/day_book.dart';
import 'package:billing_app/features/end_of_day/presentation/end_of_day_summary.dart';
import 'package:billing_app/features/end_of_day/presentation/pages/end_of_day_page.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:billing_app/features/shop/domain/entities/shop.dart';
import 'package:billing_app/features/shop/domain/repositories/shop_repository.dart';
import 'package:billing_app/features/shop/domain/usecases/shop_usecases.dart';
import 'package:billing_app/features/shop/presentation/bloc/shop_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/memory_expenses.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

class _Repos implements SalesRepository, ShopRepository {
  final List<SaleTransaction> sales;

  _Repos(this.sales);

  @override
  Future<List<SaleTransaction>> getAllSales() async => sales;

  @override

  SalesQueries get queries => ListSales(() => sales);

  @override
  Future<Either<Failure, Shop>> getShop() async =>
      const Right(Shop(name: 'Corner Store'));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

final _now = DateTime(2026, 12, 9, 15);
final _today = DateTime(2026, 12, 9);

SaleItem _item(String name, double price, int qty, {double cost = 0}) =>
    SaleItem(
      productId: name,
      productName: name,
      price: price,
      quantity: qty.toDouble(),
      total: price * qty,
      costPrice: cost,
    );

final _sales = [
  SaleTransaction(
    id: 's1',
    dateTime: DateTime(2026, 12, 9, 14, 32),
    items: [_item('Sprite', 1000, 2, cost: 600)],
    totalAmount: 2000,
  ),
  SaleTransaction(
    id: 's2',
    dateTime: DateTime(2026, 12, 9, 9, 5),
    items: [
      _item('Azam Flour 2kg', 125000, 1, cost: 100000),
      _item('Cocacola', 700, 3),
    ],
    totalAmount: 127000,
    discountAmount: 100,
    paymentMethod: 'Mobile Money',
  ),
  // Yesterday: not part of today's close.
  SaleTransaction(
    id: 's3',
    dateTime: DateTime(2026, 12, 8, 18),
    items: [_item('Soda', 800, 1)],
    totalAmount: 800,
  ),
];

/// Scrolls the page until [finder] is built and on screen.
Future<void> _show(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isNotEmpty) {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    return;
  }
  // Not built: it may be above. Start from the top and scroll down.
  await tester.fling(find.byType(ListView).first, const Offset(0, 4000), 4000);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(finder, 200,
      scrollable: find
          .descendant(
              of: find.byType(ListView), matching: find.byType(Scrollable))
          .first);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _show(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('end of day maths', () {
    test('sales, payments and profit for the day', () {
      final s = EndOfDaySummary.compute(_sales, _today);
      expect(s.netSales, 129000);
      expect(s.orders, 2);
      expect(s.itemsSold, 6);
      expect(s.discounts, 100);
      expect(s.cashSales, 2000);
      expect(s.payments.map((p) => p.method),
          ['Cash', 'Mobile money', 'Card', 'Bank transfer', 'Pay later']);
      // Sprite 2,000 − 1,200; flour scaled for the discount − 100,000;
      // Cocacola has no cost and is left out.
      expect(s.profit, closeTo(800 + 125000 * 127000 / 127100 - 100000, 0.01));
      expect(s.unitsWithoutCost, 3);

      final none = EndOfDaySummary.compute([_sales[2]], DateTime(2026, 12, 8));
      expect(none.profit, isNull);
      expect(none.unitsWithoutCost, 1);
    });

    test('drawer record: expected, counted and storage', () {
      final record = DayRecord(
        day: _now,
        openingFloat: 20000,
        moves: [
          CashMove.create(isIn: true, amount: 3000, reason: 'Change'),
          CashMove.create(isIn: false, amount: 5000, reason: 'Supplier'),
        ],
        noteCounts: const {10000: 2},
      );
      final summary = EndOfDaySummary.compute(_sales, _today);
      expect(summary.expectedCash(record), 20000 + 2000 + 3000 - 5000);
      expect(record.counted, 20000);
      expect(DayRecord(day: _now).counted, isNull);
      expect(record.copyWith(countByNotes: false).counted, isNull);
      expect(record.copyWith(countByNotes: false, enteredTotal: 19500).counted,
          19500);

      final back = DayRecord.fromMap(_now, record.toMap());
      expect(back.day, _today);
      expect(back.openingFloat, 20000);
      expect(back.moves.map((m) => (m.isIn, m.amount, m.reason)),
          [(true, 3000, 'Change'), (false, 5000, 'Supplier')]);
      expect(back.noteCounts, {10000: 2});
      expect(back.isClosed, isFalse);

      final closed = record.copyWith(
          close: DayClose(
              closedAt: _now, expected: 20000, counted: 19500, note: 'Hi'));
      final closedBack = DayRecord.fromMap(_now, closed.toMap());
      expect(closedBack.close!.difference, -500);
      expect(closedBack.close!.note, 'Hi');
      expect(closedBack.copyWith(reopen: true).isClosed, isFalse);
    });

    test('report and difference wording', () {
      expect(differenceLabel(0), 'Balanced');
      expect(differenceLabel(-500), 'Short by TZS 500');
      expect(differenceLabel(1000), 'Over by TZS 1,000');

      final report = endOfDayReport(
        record: DayRecord(
            day: _now, openingFloat: 10000, noteCounts: const {5000: 2}),
        summary: EndOfDaySummary.compute(_sales, _today),
        shopName: 'Corner Store',
      );
      expect(report, contains('End of day · Wed, 9 Dec 2026'));
      expect(report, contains('Corner Store'));
      expect(report, contains('Net sales: TZS 129,000'));
      expect(report, contains('Mobile money: TZS 127,000'));
      expect(report, isNot(contains('Card:')));
      expect(report, contains('Expected in drawer: TZS 12,000'));
      expect(report, contains('Short by TZS 2,000'));
    });
  });

  group('screen', () {
    setUpAll(loadAppFonts);

    for (final c in layoutCases) {
      testWidgets('end of day works and fits: ${c.name}', (tester) async {
        setScreen(tester, c.size, c.scale);
        final box = await tester.runAsync(
            () => Hive.openBox('day_book_${c.name}', bytes: Uint8List(0)));
        final store = DayBookStore(box);
        final repos = _Repos(_sales);
        final sales = SalesBloc(
          saveSaleUseCase: SaveSaleUseCase(repos),
          getAllSalesUseCase: GetAllSalesUseCase(repos),
        );
        final shop = ShopBloc(
          getShopUseCase: GetShopUseCase(repos),
          updateShopUseCase: UpdateShopUseCase(repos),
        )..add(LoadShopEvent());
        final router = GoRouter(
          initialLocation: '/eod',
          routes: [
            GoRoute(
              path: '/eod',
              builder: (_, __) => EndOfDayPage(now: _now, store: store),
            ),
          ],
        );
        final shot = GlobalKey();
        await tester.pumpWidget(MultiBlocProvider(
          providers: [
            BlocProvider.value(value: sales),
            BlocProvider.value(value: shop),
            BlocProvider(create: (_) => CustomersCubit(CustomerStore())),
            BlocProvider(create: (_) => memoryExpenseBloc()),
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
        expectNoOverflow(tester, 'top');

        // Summary.
        expect(find.text('Net sales today'), findsOneWidget);
        expect(find.text('TZS 129,000'), findsOneWidget);
        expect(find.text('Not closed'), findsOneWidget);
        expect(find.text('25,702'), findsOneWidget);
        expect(find.text('Profit leaves out 3 items without a cost price.'),
            findsOneWidget);
        await screenshot(tester, shot, 'eod_top_${c.name}');

        // Opening float.
        await _tap(tester, find.text('Opening float'));
        expect(find.text('Cash in the drawer when the day started'),
            findsOneWidget);
        await tester.enterText(find.byType(TextField).last, '20,000');
        await tester.pump();
        await tester.tap(find.text('Save float'));
        await tester.pumpAndSettle();
        expect(find.text('TZS 22,000'), findsWidgets);

        // Cash out with a suggested reason.
        await _tap(tester, find.text('Cash out'));
        expectNoOverflow(tester, 'cash out sheet');
        await screenshot(tester, shot, 'eod_cash_out_${c.name}');
        await tester.enterText(
            find.ancestor(
                of: find.text('Amount'), matching: find.byType(TextField)),
            '5000');
        await tester.tap(find.text('Paid a supplier'));
        await tester.pump();
        await tester.tap(find.text('Take cash out'));
        await tester.pumpAndSettle();
        expect(find.text('Paid a supplier'), findsOneWidget);
        expect(find.text('TZS 17,000'), findsWidgets);
        await _show(tester, find.text('Expected in drawer'));
        expectNoOverflow(tester, 'drawer');
        await screenshot(tester, shot, 'eod_drawer_${c.name}');

        // Count notes: 10,000 + 5,000 + 2,000 = expected.
        await _tap(tester, find.byTooltip('One more 10,000 note'));
        await _show(tester, find.byTooltip('One more 5,000 note'));
        await tester.tap(find.byTooltip('One more 5,000 note'));
        await _show(tester, find.byTooltip('One more 2,000 note'));
        await tester.tap(find.byTooltip('One more 2,000 note'));
        await tester.pumpAndSettle();
        await _show(tester, find.text('Balanced'));
        expect(find.text('Balanced'), findsOneWidget);
        await screenshot(tester, shot, 'eod_count_${c.name}');
        await _tap(tester, find.byTooltip('One more 1,000 note'));
        await _show(tester, find.text('Over by TZS 1,000'));

        // Typing the total instead.
        await _tap(tester, find.text('Enter total'));
        await tester.enterText(
            find.ancestor(
                of: find.text('Cash in the drawer'),
                matching: find.byType(TextField)),
            '16,500');
        await tester.pumpAndSettle();
        await _show(tester, find.text('Short by TZS 500'));
        expectNoOverflow(tester, 'short');

        // Close the day with a note.
        await tester.tap(find.text('Close day'));
        await tester.pumpAndSettle();
        expect(find.text('Close the day?'), findsOneWidget);
        expect(find.text('Short by TZS 500'), findsWidgets);
        expectNoOverflow(tester, 'close sheet');
        await screenshot(tester, shot, 'eod_close_sheet_${c.name}');
        await tester.enterText(
            find.ancestor(
                of: find.text('Note (optional)'),
                matching: find.byType(TextField)),
            'Gave change twice');
        await tester.tap(find.text('Close day').last);
        await tester.pumpAndSettle();

        final saved = store.load(_today);
        expect(saved.isClosed, isTrue);
        expect(saved.close!.counted, 16500);
        expect(saved.close!.expected, 17000);
        expect(saved.close!.note, 'Gave change twice');
        expect(saved.moves.single.reason, 'Paid a supplier');

        await _show(tester, find.text('Closed at 15:00'));
        expect(find.text('Gave change twice'), findsOneWidget);
        expect(find.text('Share report'), findsOneWidget);
        expectNoOverflow(tester, 'closed');
        await screenshot(tester, shot, 'eod_closed_${c.name}');

        // Reopen.
        await _tap(tester, find.text('Reopen day'));
        expect(store.load(_today).isClosed, isFalse);
        expect(find.text('Close day'), findsOneWidget);

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() async {
          await sales.close();
          await shop.close();
          await box!.close();
        });
      });
    }
  });
}
