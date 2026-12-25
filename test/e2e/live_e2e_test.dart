// Live updates through the real server code and a real Reverb. Runs only
// when SYNC_E2E_URL points at a throwaway server whose Reverb is running:
//   flutter test test/e2e --dart-define=SYNC_E2E_URL=http://127.0.0.1:8077
import 'dart:convert';

import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/sync/live_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/sync_harness.dart';

const serverUrl = String.fromEnvironment('SYNC_E2E_URL');

Future<void> _until(bool Function() ok, String why) async {
  final end = DateTime.now().add(const Duration(seconds: 20));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('timed out: $why');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  late TestPhone a;

  setUp(() async {
    SyncService.autoSync = false;
    SyncService.client = http.Client();
    a = await TestPhone.create('live_e2e_a');
  });
  tearDown(() async {
    await LiveSync.stop();
    await a.destroy();
  });

  test('a change from another device arrives within seconds', () async {
    final email = 'live${DateTime.now().microsecondsSinceEpoch}@example.test';
    await a.open();
    final r = await SyncService.register(
        serverUrl: serverUrl,
        businessName: 'Duka la Asha',
        name: 'Asha',
        email: email,
        password: 'secret12');
    expect(r.success, isTrue, reason: r.message);
    expect((await SyncService.performSync()).success, isTrue);
    expect(SyncService.liveInfo, isNotNull, reason: 'server has Reverb on');

    var fetches = 0;
    LiveSync.fetch = () => fetches++;
    LiveSync.pollWhileLive = const Duration(minutes: 5);
    LiveSync.pollWithoutLive = const Duration(minutes: 5);
    LiveSync.start();
    await _until(() => LiveSync.state.value == LiveState.live, 'live');
    await _until(() => fetches == 1, 'catch-up on joining');

    // The office computer signs in and adds a product.
    final login = await http.post(Uri.parse('$serverUrl/api/login'),
        headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
        body: jsonEncode({'email': email, 'password': 'secret12', 'device_name': 'Office PC'}));
    expect(login.statusCode, 200, reason: login.body);
    final pcToken = (jsonDecode(login.body) as Map)['token'] as String;
    final push = await http.post(Uri.parse('$serverUrl/api/sync/push'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'Authorization': 'Bearer $pcToken',
        },
        body: jsonEncode({
          'operations': [
            {
              'id': 'op-live-1',
              'table': 'products',
              'action': 'upsert',
              'data': {'id': 'p-live', 'name': 'Soap', 'barcode': '77', 'price': 1500},
            }
          ]
        }));
    expect(push.statusCode, 200, reason: push.body);
    await _until(() => fetches == 2, 'doorbell from the other device');

    // This phone's own change rings too, but it skips its own.
    final own = await http.post(Uri.parse('$serverUrl/api/sync/push'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'Authorization': 'Bearer ${SyncService.token}',
        },
        body: jsonEncode({
          'operations': [
            {
              'id': 'op-live-2',
              'table': 'products',
              'action': 'upsert',
              'data': {'id': 'p-live2', 'name': 'Salt', 'barcode': '78', 'price': 800},
            }
          ]
        }));
    expect(own.statusCode, 200, reason: own.body);
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(fetches, 2);
  }, skip: serverUrl.isEmpty ? 'needs SYNC_E2E_URL' : false);
}
