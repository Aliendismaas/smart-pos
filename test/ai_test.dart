import 'dart:convert';
import 'dart:io';

import 'package:billing_app/core/data/day_box.dart';
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/l10n/l10n.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/sync/sync_collections.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/core/widgets/ui/app_ui.dart';
import 'package:billing_app/features/ai/ai_answers.dart';
import 'package:billing_app/features/ai/ai_chat.dart';
import 'package:billing_app/features/ai/ai_history.dart';
import 'package:billing_app/features/ai/ai_server.dart';
import 'package:billing_app/features/customers/domain/customer.dart';
import 'package:billing_app/features/expenses/domain/entities/expense.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/desktop_app.dart';
import 'support/ui_harness.dart';
import 'package:billing_app/features/sales/domain/sales_queries.dart';

const _products = [
  Product(
      id: 'sugar',
      name: 'Sugar 1kg',
      barcode: '1001',
      price: 3500,
      costPrice: 3000,
      stock: 40,
      trackStock: true),
  Product(
      id: 'rice',
      name: 'Rice 5kg',
      barcode: '1002',
      price: 16000,
      costPrice: 14000,
      stock: 3,
      reorderLevel: 5,
      trackStock: true),
  Product(
      id: 'oil',
      name: 'Cooking oil 1L',
      barcode: '1003',
      price: 6000,
      costPrice: 5200,
      stock: 0,
      trackStock: true),
];

SaleTransaction _sale(String id, String product, double qty, double price,
        double cost, DateTime at,
        {String? customer, String method = 'Cash'}) =>
    SaleTransaction(
      id: id,
      dateTime: at,
      items: [
        SaleItem(
          productId: product,
          productName: _products.firstWhere((p) => p.id == product).name,
          price: price,
          quantity: qty,
          total: price * qty,
          costPrice: cost,
        ),
      ],
      totalAmount: price * qty,
      discountAmount: 0,
      paymentMethod: method,
      customerId: customer,
    );

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  final now = DateTime.now();
  final day = DateTime(now.year, now.month, 1, 10);
  final sales = [
    _sale('s1', 'sugar', 10, 3500, 3000, day),
    _sale('s2', 'rice', 2, 16000, 14000, day),
    _sale('s3', 'sugar', 2, 3500, 3000, day,
        customer: 'c1', method: SaleTransaction.payLater),
    _sale('s4', 'rice', 1, 16000, 14000, day,
        customer: 'c2', method: SaleTransaction.payLater),
  ];
  final expenses = [
    Expense(
      id: 'e1',
      title: 'Rent',
      description: '',
      amount: 10000,
      dateTime: day,
      category: 'Rent',
      type: 'unplanned',
      frequency: 'none',
    ),
  ];

  AiShopData data({bool computer = false}) => AiShopData(
        customers: [
          Customer(
              id: 'c1',
              name: 'Mama Asha',
              phone: '0712',
              createdAt: DateTime(2026)),
          Customer(
              id: 'c2', name: 'Juma', phone: '0713', createdAt: DateTime(2026)),
        ],
        payments: [
          DebtPayment(
              id: 'p1',
              customerId: 'c2',
              amount: 6000,
              time: day,
              method: 'Cash'),
        ],
        sales: ListSales(() => sales),
        expenses: expenses,
        moves: const [],
        products: _products,
        now: now,
        onComputer: computer,
      );

  group('Trezora AI answers', () {
    test('typed questions find their topic, in English and Swahili', () {
      expect(AiTopic.match('Who owes me money?'), AiTopic.owes);
      expect(AiTopic.match('nani ana deni?'), AiTopic.owes);
      expect(AiTopic.match('what is running low'), AiTopic.low);
      expect(AiTopic.match('bidhaa zinaisha'), AiTopic.low);
      expect(AiTopic.match('best sellers this month'), AiTopic.best);
      expect(AiTopic.match('Faida ya mwezi huu'), AiTopic.profit);
      expect(AiTopic.match('how do I make a bill?'), AiTopic.bill);
      expect(AiTopic.match('What will the weather be?'), isNull);
    });

    test('who owes: largest first, with what is left after payments', () {
      final a = AiAnswers.answer(AiTopic.owes, data());
      expect(a.rows.map((r) => r.title), ['Juma', 'Mama Asha']);
      expect(a.rows.first.value, 'TZS 10,000');
      expect(a.rows.last.value, 'TZS 7,000');
      expect(a.text, '2 customers owe you TZS 17,000 in total.');
      expect(a.rows.first.route, '/customers/c2');
    });

    test('running low: out of stock first, then low', () {
      final a = AiAnswers.answer(AiTopic.low, data());
      expect(a.rows.map((r) => r.title), ['Cooking oil 1L', 'Rice 5kg']);
      expect(a.rows.first.warn, isTrue);
      expect(a.moreRoute, '/inventory/alerts');
    });

    test('best sellers and profit use this month', () {
      final best = AiAnswers.answer(AiTopic.best, data());
      expect(best.rows.first.title, 'Rice 5kg');
      expect(best.rows.first.value, 'TZS 48,000');
      final profit = AiAnswers.answer(AiTopic.profit, data());
      // 90,000 sales − 78,000 cost − 10,000 rent.
      expect(profit.rows.last.value, 'TZS 2,000');
      expect(profit.text, contains('TZS 2,000'));
    });

    test('a bill: steps for the phone or the computer', () {
      final phone = AiAnswers.answer(AiTopic.bill, data());
      final computer = AiAnswers.answer(AiTopic.bill, data(computer: true));
      expect(phone.steps, isTrue);
      expect(phone.rows, hasLength(3));
      expect(computer.rows.first.title, contains('Ctrl+N'));
    });

    test('cashiers do not get it', () {
      expect(permissionFor('/ai'), Permission.viewReports);
    });
  });

  group('History', () {
    setUp(DayBox.clearMemory);

    const owes = AiAnswer(
      topic: AiTopic.owes,
      text: '1 customer owes you TZS 30,000 in total.',
      rows: [
        AiRow('Asha',
            subtitle: 'Owing since 2 Dec',
            value: 'TZS 30,000',
            warn: true,
            route: '/customers/a1'),
      ],
      moreLabel: 'Open customers',
      moreRoute: '/customers',
    );

    test('a chat comes back as it was saved', () async {
      final started = DateTime(2027, 1, 1, 8, 13);
      await AiHistory.save(
        'c1',
        [
          const AiMessage.question('Who owes me money?'),
          AiMessage.answer(owes),
          const AiMessage.question('Which day sells best?'),
          AiMessage.answer(const AiAnswer(
              text: 'Saturday.', suggestions: ['Which day is slowest?'])),
          const AiMessage.needsServer('No internet connection.'),
          const AiMessage.working('Thinking…'),
        ],
        started: started,
        now: started.add(const Duration(minutes: 1)),
      );
      final chat = AiHistory.byId('c1')!;
      expect(chat.title, 'Who owes me money?');
      expect(chat.started, started);
      expect(chat.updated, started.add(const Duration(minutes: 1)));
      expect(chat.messages, hasLength(5), reason: 'not the one still working');
      expect(chat.messages.first.mine, isTrue);
      final a = chat.messages[1].answer!;
      expect(a.topic, AiTopic.owes);
      expect(a.followUps, isNotEmpty);
      expect(a.rows.single.title, 'Asha');
      expect(a.rows.single.subtitle, 'Owing since 2 Dec');
      expect(a.rows.single.warn, isTrue);
      expect(a.rows.single.route, '/customers/a1');
      expect((a.moreLabel, a.moreRoute), ('Open customers', '/customers'));
      expect(chat.messages[3].answer!.suggestions, ['Which day is slowest?']);
      expect(chat.messages[3].answer!.topic, isNull);
      expect(chat.messages[4].needsServer, isTrue);
    });

    test('links from another device are checked again', () async {
      await DayBox.put('q:c2', {
        'id': 'c2',
        'started': '2027-01-01T08:00:00Z',
        'messages': [
          {'text': 'Hi', 'mine': true},
          {
            'text': 'Look',
            'answer': {
              'rows': [
                {'title': 'Elsewhere', 'route': 'https://evil.example'},
              ],
              'more': {'label': 'Go', 'route': '/../settings'},
            },
          },
          {'mine': true},
          'not a message',
        ],
      });
      final chat = AiHistory.byId('c2')!;
      expect(chat.title, 'Hi', reason: 'no title: the first question');
      expect(chat.messages, hasLength(2));
      expect(chat.messages.last.answer!.rows.single.route, isNull);
      expect(chat.messages.last.answer!.moreRoute, isNull);
      await DayBox.put('q:c3', {'id': 'c3', 'messages': 'x'});
      expect(AiHistory.byId('c3'), isNull);
      expect(AiHistory.all().map((c) => c.id), ['c2']);
    });

    test('a long chat keeps its newest messages, within the server limit',
        () async {
      final long = 'Habari ya duka/bei — ${'x' * 1400}';
      await AiHistory.save(
        'big',
        [
          for (var i = 0; i < 60; i++)
            i.isEven
                ? AiMessage.question('Q$i $long')
                : AiMessage.answer(AiAnswer(text: 'A$i $long')),
        ],
        started: DateTime(2027),
      );
      final saved = DayBox.get('q:big')!;
      expect(AiHistory.serverSize(saved), lessThanOrEqualTo(64000));
      final chat = AiHistory.byId('big')!;
      expect(chat.messages.length, lessThan(60));
      expect(chat.messages.last.text, startsWith('A59 '));
      expect(chat.messages.first.mine, isTrue);
    });

    test('the newest 50 chats are kept', () async {
      for (var i = 0; i < 52; i++) {
        await AiHistory.save('c$i', [AiMessage.question('Q$i')],
            started: DateTime(2027), now: DateTime(2027, 1, 1, 0, i));
      }
      final chats = AiHistory.all();
      expect(chats, hasLength(AiHistory.keep));
      expect(chats.first.id, 'c51');
      expect(AiHistory.byId('c0'), isNull);
      expect(AiHistory.byId('c1'), isNull);
    });

    test('chats sync as ai_chats', () {
      expect(SyncCollections.byName('ai_chats'), isNotNull);
      expect(SyncCollections.forBoxKey(HiveDatabase.dayBookBoxName, 'q:c1'),
          ('ai_chats', 'c1'));
    });

    test('an answer saves the chat; New chat starts another', () async {
      AiChat.reset();
      AiChat.thinking = Duration.zero;
      final chat = AiChat.current;
      chat.ask('Who owes me money?', (_) => owes,
          topic: AiTopic.owes, offline: '');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final first = chat.id!;
      expect(AiHistory.byId(first)!.messages, hasLength(2));
      chat.clear();
      expect(chat.id, isNull);
      chat.ask('Who owes me money?', (_) => owes,
          topic: AiTopic.owes, offline: '');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(chat.id, isNot(first));
      expect(AiHistory.all(), hasLength(2));
      chat.open(AiHistory.byId(first)!);
      expect(chat.id, first);
      expect(chat.messages, hasLength(2));
    });
  });

  group('screens', () {
    late Directory hiveDir;

    setUpAll(() async {
      await loadAppFonts();
      hiveDir = await Directory.systemTemp.createTemp('ai_test');
      Hive.init(hiveDir.path);
      for (final name in [
        HiveDatabase.settingsBoxName,
        HiveDatabase.inventoryBoxName,
        HiveDatabase.safetyBoxName,
      ]) {
        await Hive.openBox(name, bytes: Uint8List(0));
      }
    });

    tearDownAll(() async {
      await Hive.close();
      await hiveDir.delete(recursive: true);
    });

    setUp(() {
      AiChat.reset();
      DayBox.clearMemory();
      AiChat.thinking = const Duration(milliseconds: 300);
      StaffSession.instance.reset();
    });
    tearDown(() {
      onWindows = false;
      L10n.use(AppLanguage.en);
    });

    for (final computer in [true, false]) {
      testWidgets('trezora ai in Swahili: ${computer ? 'desktop' : 'phone'}',
          (tester) async {
        onWindows = computer;
        L10n.use(AppLanguage.sw);
        setScreen(tester,
            computer ? const Size(1024, 620) : const Size(360, 760), 1);
        await HiveDatabase.settingsBox.put('dark_mode', false);
        final app = await pumpDesktopApp(tester,
            products: _products, sales: sales, expenses: expenses);
        await tester.ensureVisible(_key('ai-card'));
        await tester.pumpAndSettle();
        expect(find.text('Uliza kuhusu duka lako'), findsOneWidget);
        expectNoOverflow(tester, 'home sw');
        await screenshot(tester, app.shot,
            'ai_home_card_sw_${computer ? 'desktop' : 'phone'}');
        await tester.tap(_key('ai-card'));
        await tester.pumpAndSettle();
        expect(find.text('ungependa kujua nini?'), findsOneWidget);
        expectNoOverflow(tester, 'welcome sw');
        await screenshot(tester, app.shot,
            'ai_welcome_sw_${computer ? 'desktop' : 'phone'}');
        await tester.ensureVisible(_key('ai-suggest-low'));
        await tester.pumpAndSettle();
        await tester.tap(_key('ai-suggest-low'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(find.text('Fungua tahadhari za stoku'), findsOneWidget);
        // Typed in Swahili.
        await tester.enterText(_key('ai-input'), 'Nitatengenezaje bili?');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(find.text('Bili inachukua hatua tatu:'), findsOneWidget);
        expectNoOverflow(tester, 'chat sw');
        await screenshot(tester, app.shot,
            'ai_chat_sw_${computer ? 'desktop' : 'phone'}');
      });
    }

    for (final (size, computer, dark) in const [
      (Size(1360, 820), true, false),
      (Size(1024, 620), true, true),
      (Size(390, 844), false, false),
      (Size(360, 760), false, true),
    ]) {
      final name =
          '${computer ? 'desktop' : 'phone'}_${size.width.toInt()}_${dark ? 'dark' : 'light'}';
      testWidgets('trezora ai: $name', (tester) async {
        onWindows = computer;
        setScreen(tester, size, 1);
        await HiveDatabase.settingsBox.put('dark_mode', dark);
        final app = await pumpDesktopApp(tester,
            products: _products, sales: sales, expenses: expenses);

        // In from the card on Home, or the side menu on a computer.
        await tester.ensureVisible(_key('ai-card'));
        await tester.pumpAndSettle();
        if (!computer) {
          expect(_key('home-invoices'), findsOneWidget);
          expectNoOverflow(tester, 'home $name');
          await screenshot(tester, app.shot, 'ai_home_card_$name');
        }
        await tester.tap(_key('ai-card'));
        await tester.pumpAndSettle();
        expect(app.router.state.uri.path, '/ai');
        expect(_key('ai-welcome'), findsOneWidget);
        expect(find.text('what do you want to know?'), findsOneWidget);
        for (final t in AiTopic.values) {
          expect(_key('ai-suggest-${t.name}'), findsOneWidget);
        }
        expectNoOverflow(tester, 'welcome $name');
        await screenshot(tester, app.shot, 'ai_welcome_$name');

        // A suggestion: "working" first, then the answer.
        await tester.ensureVisible(_key('ai-suggest-profit'));
        await tester.pumpAndSettle();
        await tester.tap(_key('ai-suggest-profit'));
        await tester.pump();
        expect(_key('ai-working'), findsOneWidget);
        expect(find.text("Working out this month's profit…"), findsOneWidget);
        await screenshot(tester, app.shot, 'ai_working_$name');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(_key('ai-working'), findsNothing);
        expect(find.textContaining('Your profit in'), findsOneWidget);
        expect(_key('ai-follow-owes'), findsOneWidget);

        // Typed: one it knows, and one only the server can answer.
        await tester.ensureVisible(_key('ai-follow-owes'));
        await tester.pumpAndSettle();
        await tester.tap(_key('ai-follow-owes'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(find.text('Juma'), findsNothing,
            reason: 'customers are not in this app instance');
        expect(find.textContaining('Nobody owes you'), findsOneWidget);
        await tester.enterText(_key('ai-input'), 'Will it rain tomorrow?');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(find.textContaining('Turn on your online account'), findsOneWidget);
        expectNoOverflow(tester, 'chat $name');
        await screenshot(tester, app.shot, 'ai_chat_$name');

        // The ⋮ menu.
        await tester.tap(_key('ai-more'));
        await tester.pumpAndSettle();
        expect(_key('ai-plans'), findsOneWidget);
        expect(_key('ai-help'), findsOneWidget);
        await screenshot(tester, app.shot, 'ai_menu_$name');
        // Esc closes the menu, not the page.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(_key('ai-plans'), findsNothing);
        expect(app.router.state.uri.path, '/ai');

        // New chat starts over; the old one is gone.
        await tester.tap(_key('ai-new-chat'));
        await tester.pumpAndSettle();
        expect(_key('ai-welcome'), findsOneWidget);
        expect(AiChat.current.isEmpty, isTrue);

        // History keeps it: it opens again from there.
        if (computer) {
          await tester.tap(_key('ai-history-button'));
        } else {
          await tester.tap(_key('ai-more'));
          await tester.pumpAndSettle();
          await tester.tap(_key('ai-history-open'));
        }
        await tester.pumpAndSettle();
        final saved = AiHistory.all().single;
        expect(saved.title, 'Profit this month?');
        expect(_key('ai-history-${saved.id}'), findsOneWidget);
        expect(
            find.descendant(
                of: _key('ai-history'), matching: find.text('Today')),
            findsOneWidget);
        expectNoOverflow(tester, 'history $name');
        await screenshot(tester, app.shot, 'ai_history_$name');
        await tester.tap(_key('ai-history-${saved.id}'));
        await tester.pumpAndSettle();
        expect(_key('ai-history'), findsNothing);
        expect(AiChat.current.id, saved.id);
        expect(find.textContaining('Your profit in'), findsOneWidget);
        expect(find.textContaining('Turn on your online account'), findsOneWidget);

        // Esc goes back.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(app.router.state.uri.path, '/home');
      });
    }

    testWidgets('deleting chats from History', (tester) async {
      onWindows = false;
      setScreen(tester, const Size(390, 844), 1);
      await HiveDatabase.settingsBox.put('dark_mode', true);
      final app = await pumpDesktopApp(tester,
          products: _products,
          sales: sales,
          expenses: expenses,
          initialLocation: '/ai');
      await tester.pumpAndSettle();

      Future<void> suggest(String topic) async {
        await tester.ensureVisible(_key('ai-suggest-$topic'));
        await tester.pumpAndSettle();
        await tester.tap(_key('ai-suggest-$topic'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
      }

      Future<void> openHistory() async {
        await tester.tap(_key('ai-more'));
        await tester.pumpAndSettle();
        await tester.tap(_key('ai-history-open'));
        await tester.pumpAndSettle();
      }

      // Nothing yet.
      await openHistory();
      expect(_key('ai-history-empty'), findsOneWidget);
      await tester.tap(find.byType(SheetCloseButton));
      await tester.pumpAndSettle();

      await suggest('profit');
      await tester.tap(_key('ai-new-chat'));
      await tester.pumpAndSettle();
      await suggest('low');
      final open = AiChat.current.id!;
      final chats = AiHistory.all();
      expect(chats.map((c) => c.id).first, open, reason: 'newest first');
      final other = chats.last.id;

      await openHistory();
      expectNoOverflow(tester, 'history two chats');
      await screenshot(tester, app.shot, 'ai_history_two_chats');
      await tester.tap(_key('ai-history-delete-$other'));
      await tester.pumpAndSettle();
      expect(AiHistory.byId(other), isNull);
      expect(_key('ai-history-$other'), findsNothing);
      expect(AiChat.current.id, open, reason: 'the open chat stays');

      // Deleting the open chat clears the screen.
      await tester.tap(_key('ai-history-delete-$open'));
      await tester.pumpAndSettle();
      expect(AiChat.current.isEmpty, isTrue);
      expect(_key('ai-history-empty'), findsOneWidget);
      await tester.tap(find.byType(SheetCloseButton));
      await tester.pumpAndSettle();

      // Clear all asks first.
      await suggest('best');
      await openHistory();
      await tester.tap(_key('ai-history-clear'));
      await tester.pumpAndSettle();
      expect(find.text('Delete all chats?'), findsOneWidget);
      await tester.tap(find.widgetWithText(AppButton, 'Keep'));
      await tester.pumpAndSettle();
      expect(AiHistory.all(), hasLength(1));
      await tester.tap(_key('ai-history-clear'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppButton, 'Clear all'));
      await tester.pumpAndSettle();
      expect(AiHistory.all(), isEmpty);
      expect(_key('ai-history-empty'), findsOneWidget);
      expect(AiChat.current.isEmpty, isTrue);
    });

    group('online', () {
      final sent = <Map>[];
      late http.Response Function(Map body) reply;

      setUp(() async {
        sent.clear();
        await HiveDatabase.settingsBox.put('sync_auth_token', '1|t');
        SyncService.client = MockClient((request) async {
          expect(request.url.path, '/api/ai/chat');
          expect(request.headers['Authorization'], 'Bearer 1|t');
          final body = jsonDecode(request.body) as Map;
          sent.add(body);
          return reply(body);
        });
      });
      tearDown(() async {
        await HiveDatabase.settingsBox.delete('sync_auth_token');
        SyncService.client = http.Client();
      });

      http.Response json(Object body, [int status = 200]) =>
          http.Response(jsonEncode(body), status,
              headers: {'content-type': 'application/json'});

      Future<GoKey> open(WidgetTester tester) async {
        setScreen(tester, const Size(1360, 820), 1);
        onWindows = true;
        await HiveDatabase.settingsBox.put('dark_mode', false);
        final app = await pumpDesktopApp(tester,
            products: _products, sales: sales, expenses: expenses,
            initialLocation: '/ai');
        await tester.pumpAndSettle();
        return app;
      }

      Future<void> type(WidgetTester tester, String q) async {
        await tester.enterText(_key('ai-input'), q);
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pumpAndSettle();
      }

      testWidgets('typed questions go to the server; suggestions stay here',
          (tester) async {
        reply = (_) => json({
              'text': 'Saturday is your best day, with TZS 120,000.',
              'rows': [
                {'title': 'Rice 5kg', 'subtitle': '', 'value': 'TZS 48,000',
                  'warn': false, 'route': '/products/view/rice'},
                {'title': 'Elsewhere', 'subtitle': '', 'value': '',
                  'warn': false, 'route': 'https://evil.example'},
              ],
              'steps': false,
              'more': {'label': 'Open reports', 'route': '/dashboard'},
              'follow_ups': ['Which day is slowest?'],
            });
        final app = await open(tester);

        await type(tester, 'Which day sells best?');
        expect(find.text('Saturday is your best day, with TZS 120,000.'),
            findsOneWidget);
        expect(sent.single['question'], 'Which day sells best?');
        expect(sent.single['language'], 'en');
        expect(sent.single['device'], 'computer');
        expect(sent.single['history'], isEmpty);
        expect(_key('ai-next-0'), findsOneWidget);
        expectNoOverflow(tester, 'server answer');
        await screenshot(tester, app.shot, 'ai_online_answer');

        // A follow-up sends the chat so far.
        await tester.tap(_key('ai-next-0'));
        await tester.pumpAndSettle();
        expect(sent, hasLength(2));
        expect(sent.last['question'], 'Which day is slowest?');
        expect((sent.last['history'] as List).map((t) => t['role']),
            ['user', 'assistant']);

        // A suggested question is answered on this device, free.
        await tester.ensureVisible(find.byKey(const ValueKey('ai-new-chat')));
        await tester.tap(_key('ai-new-chat'));
        await tester.pumpAndSettle();
        await tester.tap(_key('ai-suggest-low'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(sent, hasLength(2));
        expect(find.text('Open stock alerts'), findsOneWidget);
      });

      testWidgets('server trouble: answered here when it can be',
          (tester) async {
        reply = (_) => json({'reason': 'unavailable'}, 503);
        await open(tester);

        await type(tester, 'what is running low');
        expect(find.text('Open stock alerts'), findsOneWidget);

        await type(tester, 'Which day sells best?');
        expect(find.textContaining('not available right now'), findsOneWidget);
      });

      testWidgets('no plan and the daily limit say so', (tester) async {
        reply = (_) => json({'reason': 'plan'}, 402);
        final app = await open(tester);

        await type(tester, 'Which day sells best?');
        expect(find.textContaining('needs an active plan'), findsOneWidget);
        await tester.tap(find.text('See plans'));
        await tester.pumpAndSettle();
        expect(app.router.state.uri.path, '/subscription');
      });

      testWidgets('a daily limit message', (tester) async {
        reply = (_) => json({'reason': 'daily_limit'}, 429);
        await open(tester);
        await type(tester, 'Which day sells best?');
        expect(find.textContaining('all the questions for today'),
            findsOneWidget);
      });
    });
  });

  test('answers from the server are checked again in the app', () {
    final a = AiServer.parse({
      'text': 'Hi',
      'rows': [
        {'title': 'A', 'route': '/customers/c1'},
        {'title': 'B', 'route': '/customers/../../admin'},
        {'title': 'C', 'route': 'javascript:alert(1)'},
        {'title': ''},
      ],
      'more': {'label': 'Go', 'route': '/settings'},
      'follow_ups': ['One', 'Two', 'Three', 'Four'],
    })!;
    expect(a.rows.map((r) => r.route), ['/customers/c1', null, null]);
    expect(a.moreRoute, isNull);
    expect(a.suggestions, hasLength(3));
    expect(a.topic, isNull);
    expect(AiServer.parse({'text': '  '}), isNull);
  });
}
