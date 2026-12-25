import 'dart:convert';
import 'dart:io';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/services/sync_service.dart';
import 'package:billing_app/core/sync/live_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Speaks enough of Reverb's (Pusher's) protocol for the app.
class _FakeReverb {
  late final HttpServer server;
  final sockets = <WebSocket>[];
  final heard = <Map>[];
  int connections = 0;

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      expect(request.uri.path, '/app/test-key');
      expect(request.uri.queryParameters['protocol'], '7');
      final ws = await WebSocketTransformer.upgrade(request);
      connections++;
      sockets.add(ws);
      ws.add(jsonEncode({
        'event': 'pusher:connection_established',
        'data': jsonEncode({'socket_id': '123.456', 'activity_timeout': 30}),
      }));
      ws.listen((m) {
        final msg = jsonDecode(m as String) as Map;
        heard.add(msg);
        if (msg['event'] == 'pusher:subscribe') {
          final data = msg['data'] as Map;
          expect(data['auth'], 'test-key:signed-123.456');
          ws.add(jsonEncode({
            'event': 'pusher_internal:subscription_succeeded',
            'channel': data['channel'],
            'data': '{}',
          }));
        }
      });
    });
  }

  void send(String event, Object data, {String channel = 'private-shop.7'}) {
    sockets.last.add(jsonEncode(
        {'event': event, 'channel': channel, 'data': jsonEncode(data)}));
  }

  Future<void> close() => server.close(force: true);
}

Future<void> _until(bool Function() ok, {String? why}) async {
  final end = DateTime.now().add(const Duration(seconds: 8));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('timed out: ${why ?? ''}');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  late Directory dir;
  late _FakeReverb reverb;
  var fetches = 0;
  var authAsked = 0;
  var refuse = false;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('live_sync_test');
    Hive.init(dir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName);
  });

  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  setUp(() async {
    reverb = _FakeReverb();
    await reverb.start();
    fetches = 0;
    authAsked = 0;
    refuse = false;
    LiveSync.tickEvery = const Duration(milliseconds: 30);
    LiveSync.pollWhileLive = const Duration(minutes: 5);
    LiveSync.pollWithoutLive = const Duration(minutes: 5);
    LiveSync.fetch = () => fetches++;
    final settings = HiveDatabase.settingsBox;
    await settings.put('sync_auth_token', '42|secret');
    await settings.put(SyncService.serverUrlKey, 'http://127.0.0.1:8000');
    await settings.put(SyncService.liveKey, {
      'key': 'test-key',
      'host': null, // so the server address's host is used
      'port': reverb.server.port,
      'scheme': 'http',
      'channel': 'private-shop.7',
    });
    SyncService.client = MockClient((request) async {
      expect(request.url.toString(),
          'http://127.0.0.1:8000/api/broadcasting/auth');
      expect(request.headers['Authorization'], 'Bearer 42|secret');
      final body = jsonDecode(request.body) as Map;
      expect(body['channel_name'], 'private-shop.7');
      authAsked++;
      if (refuse) return http.Response('{"message":"Forbidden"}', 403);
      return http.Response(
          jsonEncode({'auth': 'test-key:signed-${body['socket_id']}'}), 200);
    });
  });

  tearDown(() async {
    await LiveSync.stop();
    await reverb.close();
  });

  test('joins the shop channel and pulls when another device rings', () async {
    LiveSync.start();
    await _until(() => LiveSync.state.value == LiveState.live, why: 'live');
    expect(authAsked, 1);
    // Catching up once on joining.
    await _until(() => fetches == 1);

    reverb.send('changed', {'from': 99});
    await _until(() => fetches == 2, why: 'other device');

    // Our own change, and another shop's channel, are not news.
    reverb.send('changed', {'from': 42});
    reverb.send('changed', {'from': 99}, channel: 'private-shop.8');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(fetches, 2);

    // The server checks the line is alive.
    reverb.sockets.last.add(jsonEncode({'event': 'pusher:ping', 'data': {}}));
    await _until(() => reverb.heard.any((m) => m['event'] == 'pusher:pong'));
  });

  test('comes back after the connection drops', () async {
    LiveSync.start();
    await _until(() => LiveSync.state.value == LiveState.live);
    await reverb.sockets.last.close();
    await _until(() => LiveSync.state.value != LiveState.live);
    await _until(() => reverb.connections == 2 &&
        LiveSync.state.value == LiveState.live, why: 'reconnect');
  });

  test('a refused pass is no live connection; checks keep going', () async {
    refuse = true;
    LiveSync.pollWithoutLive = const Duration(milliseconds: 150);
    LiveSync.start();
    await _until(() => authAsked >= 1);
    await _until(() => fetches >= 2, why: 'checks without live');
    expect(LiveSync.state.value, isNot(LiveState.live));
  });

  test('without live updates on the server it checks every few seconds',
      () async {
    await HiveDatabase.settingsBox.put(SyncService.liveKey, null);
    LiveSync.pollWithoutLive = const Duration(milliseconds: 100);
    LiveSync.start();
    await _until(() => fetches >= 3);
    expect(reverb.connections, 0);
    expect(LiveSync.state.value, LiveState.off);
  });

  test('signed out or stopped: nothing runs', () async {
    LiveSync.start();
    await _until(() => LiveSync.state.value == LiveState.live);
    await HiveDatabase.settingsBox.delete('sync_auth_token');
    await _until(() => LiveSync.state.value == LiveState.off);
    final before = fetches;
    LiveSync.pollWithoutLive = const Duration(milliseconds: 50);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(fetches, before);
  });
}
