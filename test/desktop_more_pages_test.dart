import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/desktop/desktop_sidebar.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/help/support.dart';
import 'package:billing_app/features/onboarding/onboarding.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:billing_app/features/subscription/subscription.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'support/desktop_app.dart';
import 'support/ui_harness.dart';

const _products = [
  Product(id: 'sugar', name: 'Sugar 1kg', barcode: '1', price: 3500),
];

Finder _key(String k) => find.byKey(ValueKey(k));

const _sizes = [
  (Size(1360, 820), false),
  (Size(1360, 820), true),
  (Size(1024, 620), false),
];

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_more_pages');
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
    onWindows = true;
    StaffSession.instance.reset();
    SyncService.autoSync = false;
  });
  tearDown(() {
    onWindows = false;
    SubscriptionStore.current.value = null;
  });

  for (final (size, dark) in _sizes) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';

    testWidgets('export: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/export');
      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(_key('export-contents'), findsOneWidget);
      expect(_key('export-download'), findsOneWidget);
      final before = tester
          .widget<Text>(_key('export-file-name'))
          .data;
      await tester.tap(_key('export-all'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(_key('export-file-name')).data,
          isNot(before));
      expectNoOverflow(tester, 'export');
      await screenshot(tester, app.shot, 'desktop_export_$name');
    });

    testWidgets('help: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      SubscriptionStore.current.value = Subscription.fromJson({
        'shop_code': 'SP-AB12',
        'plan': 'Trezora',
        'on_trial': true,
        'ends_at': DateTime.now()
            .add(const Duration(days: 20))
            .toUtc()
            .toIso8601String(),
        'server_time': DateTime.now().toUtc().toIso8601String(),
        'contact': {'whatsapp': '0712 345 678', 'phone': '0755 000 111'},
      });
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/help');
      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(_key('help-talk'), findsOneWidget);
      expect(_key('help-whatsapp'), findsOneWidget);
      expect(_key('help-topic-all'), findsOneWidget);
      expectNoOverflow(tester, 'help');
      await screenshot(tester, app.shot, 'desktop_help_$name');

      // One topic only, then its first question opens.
      final answers = find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_Answer');
      final all = answers.evaluate().length;
      await tester.ensureVisible(_key('help-topic-0'));
      await tester.pumpAndSettle();
      await tester.tap(_key('help-topic-0'));
      await tester.pumpAndSettle();
      expect(answers.evaluate().length, inInclusiveRange(1, all - 1));
      await tester.enterText(_key('help-search'), 'zzzz nothing');
      await tester.pumpAndSettle();
      expect(find.text('No answer found'), findsOneWidget);
      expectNoOverflow(tester, 'help search');
    });

    testWidgets('account signed out: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/account');
      expect(_key('account-title'), findsOneWidget);
      expect(_key('account-business'), findsOneWidget);
      expect(_key('account-submit'), findsOneWidget);
      expectNoOverflow(tester, 'account form');
      await screenshot(tester, app.shot, 'desktop_account_out_$name');
      await tester.ensureVisible(find.text('Sign in').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign in').first);
      await tester.pumpAndSettle();
      expect(find.text('Sign in to your account'), findsOneWidget);
      expectNoOverflow(tester, 'account sign in');
    });

    testWidgets('subscription: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final now = DateTime.now();
      SubscriptionStore.current.value = Subscription.fromJson({
        'shop_code': 'SP-AB12',
        'plan': 'Trezora',
        'on_trial': false,
        'paid_until': now.add(const Duration(days: 40)).toUtc().toIso8601String(),
        'ends_at': now.add(const Duration(days: 40)).toUtc().toIso8601String(),
        'server_time': now.toUtc().toIso8601String(),
        'price': {'currency': 'TZS', 'month': 20000, 'year': 200000},
        'pay_to': [
          {'network': 'M-Pesa', 'number': '0712 000 111', 'name': 'Trezora'},
          {'network': 'Mixx by Yas', 'number': '0655 000 222', 'name': 'Trezora'},
        ],
        'contact': {'whatsapp': '0712 345 678', 'phone': '0755 000 111'},
        'payments': [
          {
            'paid_on': now.subtract(const Duration(days: 20)).toIso8601String(),
            'amount': 20000,
            'months': 1,
            'method': 'mobile_money',
            'reference': 'QX12AB',
          },
        ],
      });
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/subscription');
      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(_key('subscription-headline'), findsOneWidget);
      expect(_key('subscription-price'), findsOneWidget);
      expect(_key('subscription-how'), findsOneWidget);
      expect(_key('subscription-whatsapp'), findsOneWidget);
      expect(_key('subscription-code'), findsOneWidget);
      expect(find.text('0712 000 111'), findsOneWidget);
      expectNoOverflow(tester, 'subscription');
      await screenshot(tester, app.shot, 'desktop_subscription_$name');
      await tester.ensureVisible(_key('subscription-payments'));
      await tester.pumpAndSettle();
      expect(find.text('TZS 20,000'), findsWidgets);
    });

    testWidgets('subscription, nothing yet: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      await pumpDesktopApp(tester,
          products: _products, initialLocation: '/subscription');
      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(find.text('No subscription details yet'), findsOneWidget);
      expectNoOverflow(tester, 'subscription empty');
    });

    testWidgets('about: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      SubscriptionStore.current.value = Subscription.fromJson({
        'shop_code': 'SP-AB12',
        'plan': 'Trezora',
        'on_trial': true,
        'ends_at': DateTime.now()
            .add(const Duration(days: 20))
            .toUtc()
            .toIso8601String(),
        'server_time': DateTime.now().toUtc().toIso8601String(),
      });
      AppInfo.read = () async => PackageInfo(
          appName: 'Trezora',
          packageName: 'tz.trezora',
          version: '1.0.0',
          buildNumber: '1');
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/about');
      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(_key('about-banner'), findsOneWidget);
      expect(_key('about-details'), findsOneWidget);
      expect(_key('about-records'), findsOneWidget);
      expect(find.text('SP-AB12'), findsOneWidget);
      expect(_key('about-version'), findsOneWidget);
      expect(find.text('Not signed in to an online account'), findsOneWidget);
      expectNoOverflow(tester, 'about');
      await screenshot(tester, app.shot, 'desktop_about_$name');
    });

    testWidgets('account from the menu: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      await HiveDatabase.settingsBox.put(Onboarding.doneKey, true);
      try {
        final app = await pumpDesktopApp(tester,
            products: _products, initialLocation: '/account');
        // Set up already: inside the frame, without its own Back.
        expect(find.byType(DesktopSidebar), findsOneWidget);
        expect(_key('account-back'), findsNothing);
        expect(_key('account-title'), findsOneWidget);
        expectNoOverflow(tester, 'account in frame');
        await screenshot(tester, app.shot, 'desktop_account_framed_$name');
      } finally {
        await HiveDatabase.settingsBox.delete(Onboarding.doneKey);
      }
    });

    testWidgets('account signed in: $name', (tester) async {
      setScreen(tester, size, 1);
      final settings = HiveDatabase.settingsBox;
      await settings.put('dark_mode', dark);
      await settings.putAll({
        'sync_auth_token': 'test-token',
        'sync_user_name': 'Asha',
        'sync_user_email': 'asha@example.com',
        'sync_business_name': 'Duka la Asha',
        'sync_last_synced': DateTime.now()
            .subtract(const Duration(minutes: 5))
            .toIso8601String(),
        SyncService.serverUrlKey: 'http://192.168.1.20:8000',
      });
      SyncService.client = MockClient((request) async {
        if (request.url.path.endsWith('/devices')) {
          return http.Response(
              jsonEncode({
                'devices': [
                  {'id': 1, 'name': 'This computer', 'current': true},
                  {
                    'id': 2,
                    'name': 'Tecno Spark 10',
                    'current': false,
                    'last_used_at': DateTime.now()
                        .subtract(const Duration(days: 1))
                        .toIso8601String(),
                  },
                ],
              }),
              200);
        }
        return http.Response('{}', 404);
      });
      try {
        final app = await pumpDesktopApp(tester,
            products: _products, initialLocation: '/account');
        expect(find.byType(DesktopPageHeader), findsOneWidget);
        expect(_key('account-sync'), findsOneWidget);
        expect(_key('account-last-synced'), findsOneWidget);
        expect(find.text('Duka la Asha'), findsWidgets);
        expect(find.text('Tecno Spark 10'), findsOneWidget);
        expect(_key('delete-account'), findsOneWidget);
        expectNoOverflow(tester, 'account signed in');
        await screenshot(tester, app.shot, 'desktop_account_in_$name');
      } finally {
        await settings.deleteAll([
          'sync_auth_token',
          'sync_user_name',
          'sync_user_email',
          'sync_business_name',
          'sync_last_synced',
        ]);
        SyncService.client = http.Client();
      }
    });
  }
}
