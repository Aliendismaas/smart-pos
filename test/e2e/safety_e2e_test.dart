// The recycle bin, phones list and account deletion against a real server:
//   flutter test test/e2e --dart-define=SYNC_E2E_URL=http://127.0.0.1:8077
// Use a throwaway database: it makes an account and closes it.
import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/features/product/data/repositories/product_repository_impl.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/safety/activity_log.dart';
import 'package:billing_app/features/safety/recycle_bin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/sync_harness.dart';

const serverUrl = String.fromEnvironment('SYNC_E2E_URL');

void main() {
  test('data safety through the real server', () async {
    SyncService.client = http.Client();
    SyncService.autoSync = false;
    final email = 'safe${DateTime.now().millisecondsSinceEpoch}@example.com';
    final products = ProductRepositoryImpl();
    final a = await TestPhone.create('safe_a');
    final b = await TestPhone.create('safe_b');
    addTearDown(() async {
      SyncService.deviceName = 'Smart POS phone';
      await a.destroy();
      await b.destroy();
    });
    Future<SyncResult> signIn() => SyncService.connect(
        serverUrl: serverUrl, email: email, password: 'secret12');
    Future<void> sync() async {
      final r = await SyncService.performSync();
      expect(r.success, isTrue, reason: r.message);
    }

    // A deletes, B restores, A has it again with its stock.
    await a.open();
    SyncService.deviceName = 'Phone A';
    var r = await SyncService.register(
        serverUrl: serverUrl,
        businessName: 'Safe Duka',
        name: 'Asha',
        email: email,
        password: 'secret12');
    expect(r.success, isTrue, reason: r.message);
    await products.addProduct(const Product(
        id: 'safe-sugar',
        name: 'Sugar',
        barcode: '200000000017',
        price: 3500,
        stock: 12.5,
        trackStock: true));
    await products.deleteProduct('safe-sugar');
    await sync();

    await b.open();
    SyncService.deviceName = 'Phone B';
    r = await signIn();
    expect(r.success, isTrue, reason: r.message);
    expect(HiveDatabase.productBox.isEmpty, isTrue);
    expect(ActivityLog.all().map((e) => e.kind),
        containsAll([ActivityKind.productAdded, ActivityKind.deleted]));
    await RecycleBin.restore(RecycleBin.items().single);
    await sync();

    await a.open();
    SyncService.deviceName = 'Phone A';
    await sync();
    expect(HiveDatabase.productBox.get('safe-sugar')!.stock, 12.5);
    expect(RecycleBin.items(), isEmpty);

    // A signs B out; B's unsent change still arrives after signing in.
    final listed = await SyncService.phones();
    expect(listed.result.success, isTrue, reason: listed.result.message);
    expect({for (final p in listed.phones) p.name: p.current},
        {'Phone A': true, 'Phone B': false});
    r = await SyncService.signOutPhone(
        listed.phones.firstWhere((p) => !p.current).id);
    expect(r.success, isTrue, reason: r.message);

    await b.open();
    await products.deleteProduct('safe-sugar');
    expect((await SyncService.performSync()).success, isFalse);
    expect(SyncService.isPaused, isTrue);
    expect((await signIn()).success, isTrue);
    await a.open();
    await sync();
    expect(HiveDatabase.productBox.isEmpty, isTrue);
    expect(RecycleBin.items(), hasLength(1));

    // Closing the account, and signing in again to keep it.
    expect((await SyncService.closeAccount(password: 'wrong')).message,
        'Wrong password.');
    r = await SyncService.closeAccount(password: 'secret12');
    expect(r.success, isTrue, reason: r.message);
    expect(SyncService.closingOn!.difference(DateTime.now()).inDays,
        inInclusiveRange(29, 30));
    await b.open();
    expect((await SyncService.performSync()).success, isFalse);
    r = await signIn();
    expect(r.success, isTrue, reason: r.message);
    expect(r.deletionCancelled, isTrue);
  }, skip: serverUrl.isEmpty ? 'Set SYNC_E2E_URL to run' : false);
}
