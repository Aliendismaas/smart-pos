import 'package:billing_app/core/l10n/l10n.dart';
import 'package:billing_app/core/services/phone_contacts.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/features/customers/data/customer_store.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/customers/presentation/customers_cubit.dart';
import 'package:billing_app/features/customers/presentation/pages/customers_page.dart';
import 'package:billing_app/features/customers/presentation/widgets/customer_sheets.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/repositories/sales_repository.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import 'package:billing_app/features/sales/presentation/bloc/sales_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

class _NoSales implements SalesRepository {
  @override
  Future<List<SaleTransaction>> getAllSales() async => const [];
  @override
  SalesQueries get queries => ListSales(() => const []);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

Map _row(String id, String? name, String? phone) =>
    {'id': id, 'name': name, 'phone': phone};

final _rows = [
  _row('3', 'juma fundi', '0712-345-678'),
  _row('1', 'Zawadi', '+255 653 000 111'),
  _row('1', 'Zawadi', '0653000111'),
  _row('1', 'Zawadi', '0754 000 222'),
  _row('2', 'Asha & Sons General Suppliers Morogoro', '(0621) 520 915'),
  _row('4', 'Salio', '*150*00#'),
  _row('5', 'Customer care', '100'),
  _row('6', null, '+255767000178'),
  _row('7', 'Mama Asha', '0655 111 222'),
  _row('8', 'No number', null),
];

void main() {
  tearDown(PhoneContacts.reset);

  group('reading', () {
    test('sorted, without codes, short numbers or repeats', () {
      final found = PhoneContacts.fromRows(_rows);
      expect([
        for (final c in found) '${c.name}: ${c.phone}'
      ], [
        '+255767000178: +255767000178',
        'Asha & Sons General Suppliers Morogoro: 0621 520 915',
        'juma fundi: 0712 345 678',
        'Mama Asha: 0655 111 222',
        'Zawadi: +255 653 000 111',
        'Zawadi: 0754 000 222',
      ]);
    });

    test('search finds names, and numbers however they are typed', () {
      const c =
          PhoneContact(contactId: '1', name: 'Zawadi', phone: '+255653000111');
      for (final q in ['', 'zaw', '0653', '+255653', '653 000', '0111']) {
        expect(c.matches(q), isTrue, reason: q);
      }
      for (final q in ['juma', '0754', 'juma 653', '0']) {
        expect(c.matches(q), isFalse, reason: q);
      }
    });
  });

  group('screens', () {
    setUpAll(loadAppFonts);
    late CustomersCubit customers;
    late GlobalKey shot;
    Customer? returned;

    Finder contact(String name) => find.ancestor(
        of: find.text(name),
        matching: find.byWidgetPredicate(
            (w) => w is InkWell && '${w.key}'.contains('contact-')));
    final search = find.byWidgetPredicate((w) =>
        w is TextField && w.decoration?.hintText == tr('Search contacts'));

    Future<void> open(WidgetTester tester,
        ({String name, Size size, bool dark, double scale}) c) async {
      setScreen(tester, c.size, c.scale);
      customers = CustomersCubit(CustomerStore());
      await customers.add('Mama Asha', phone: '+255655111222');
      returned = null;
      final router = GoRouter(initialLocation: '/customers', routes: [
        GoRoute(
          path: '/customers',
          builder: (_, __) => const CustomersPage(),
          routes: [
            GoRoute(
                path: ':id',
                builder: (_, s) =>
                    Scaffold(body: Text('page ${s.pathParameters['id']}'))),
          ],
        ),
        GoRoute(
          path: '/cart',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  returned = await showCustomerPicker(context),
              child: const Text('pick'),
            ),
          ),
        ),
      ]);
      shot = GlobalKey();
      await tester.pumpWidget(MultiBlocProvider(
        providers: [
          BlocProvider.value(value: customers),
          BlocProvider(
              create: (_) => SalesBloc(
                  saveSaleUseCase: SaveSaleUseCase(_NoSales()),
                  getAllSalesUseCase: GetAllSalesUseCase(_NoSales()))),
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
    }

    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    final fromContacts = find.byKey(const ValueKey('from-contacts'));
    final add = find.byKey(const ValueKey('add-contacts'));

    for (final c in layoutCases) {
      testWidgets('add several customers: ${c.name}', (tester) async {
        PhoneContacts.access = ({required ask}) async => ContactsAccess.allowed;
        PhoneContacts.readRows = () async => _rows;
        await open(tester, c);
        await tap(tester, find.byTooltip('Add customer'));
        expectNoOverflow(tester, 'form');
        await screenshot(tester, shot, 'contacts_form_${c.name}');
        await tap(tester, fromContacts);

        // Someone who is a customer already can't be added twice.
        await tap(tester, contact('Mama Asha'));
        expect(add.hitTestable(), findsNothing);

        await tap(tester, contact('juma fundi'));
        expect(find.text('Add 1 customer'), findsOneWidget);
        // Zawadi's other number replaces the first one.
        await tester.enterText(search, 'zawadi');
        await tester.pumpAndSettle();
        await tap(tester, contact('Zawadi').first);
        await tap(tester, contact('Zawadi').last);
        expect(find.text('Add 2 customers'), findsOneWidget);
        await tester.enterText(search, 'nobody');
        await tester.pumpAndSettle();
        expect(find.text('No contact matches "nobody".'), findsOneWidget);
        expectNoOverflow(tester, 'no match');
        await tester.enterText(search, '');
        await tester.pumpAndSettle();
        expectNoOverflow(tester, 'contacts');
        await screenshot(tester, shot, 'contacts_many_${c.name}');

        await tap(tester, add);
        expect(find.text('2 customers added'), findsOneWidget);
        expect(fromContacts, findsNothing);
        expect([for (final p in customers.state.customers) p.phone],
            ['0712 345 678', '+255655111222', '0754 000 222']);
        expectNoOverflow(tester, 'added');
      });
    }

    testWidgets('one customer: added and opened', (tester) async {
      PhoneContacts.access = ({required ask}) async => ContactsAccess.allowed;
      PhoneContacts.readRows = () async => _rows;
      await open(tester, layoutCases[1]);
      await tap(tester, find.byTooltip('Add customer'));
      await tap(tester, fromContacts);
      await tap(tester, contact('juma fundi'));
      await tap(tester, add);
      final juma =
          customers.state.customers.firstWhere((c) => c.name == 'juma fundi');
      expect(find.text('page ${juma.id}'), findsOneWidget);
    });

    testWidgets('from the cart: fills the form, or uses a known customer',
        (tester) async {
      PhoneContacts.access = ({required ask}) async => ContactsAccess.allowed;
      PhoneContacts.readRows = () async => _rows;
      await open(tester, layoutCases[1]);
      GoRouter.of(tester.element(find.byType(CustomersPage))).go('/cart');
      await tester.pumpAndSettle();

      Future<void> contacts() async {
        await tap(tester, find.text('pick'));
        await tap(tester, find.text('New customer'));
        await tap(tester, fromContacts);
      }

      await contacts();
      await screenshot(tester, shot, 'contacts_one');
      await tap(tester, contact('juma fundi'));
      expect(customers.state.customers, hasLength(1), reason: 'not yet saved');
      await screenshot(tester, shot, 'contacts_filled');
      await tester.enterText(
          find.widgetWithText(TextField, 'juma fundi'), 'Juma the carpenter');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Add customer'));
      expect(returned!.name, 'Juma the carpenter');
      expect(returned!.phone, '0712 345 678');

      await contacts();
      await tap(tester, contact('Mama Asha').last);
      expect(returned!.name, 'Mama Asha');
      expect(customers.state.customers, hasLength(2),
          reason: 'not added again');
    });

    testWidgets('access refused, then turned on in settings', (tester) async {
      var access = ContactsAccess.denied;
      final asked = <bool>[];
      PhoneContacts.access = ({required ask}) async {
        asked.add(ask);
        return access;
      };
      PhoneContacts.readRows = () async => _rows;
      await open(tester, layoutCases[0]);
      await tap(tester, find.byTooltip('Add customer'));
      await tap(tester, fromContacts);
      expect(find.text('Allow access to contacts'), findsOneWidget);
      expectNoOverflow(tester, 'denied');

      access = ContactsAccess.blocked;
      await tap(tester, find.text('Allow'));
      expect(find.text('Open settings'), findsOneWidget);
      expectNoOverflow(tester, 'blocked');
      await screenshot(tester, shot, 'contacts_blocked');

      access = ContactsAccess.allowed;
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
      expect(asked, [true, true, false]);
      expect(contact('juma fundi'), findsOneWidget);
    });

    testWidgets('reading fails, then works; and an empty phone',
        (tester) async {
      var fail = true;
      PhoneContacts.access = ({required ask}) async => ContactsAccess.allowed;
      PhoneContacts.readRows =
          () async => fail ? throw StateError('no') : const <Map>[];
      await open(tester, layoutCases[3]);
      await tap(tester, find.byTooltip('Add customer'));
      await tap(tester, fromContacts);
      expect(find.text('Could not read your contacts'), findsOneWidget);
      fail = false;
      await tap(tester, find.text('Try again'));
      expect(find.text('No contacts found'), findsOneWidget);
      expectNoOverflow(tester, 'empty');
    });
  });
}
