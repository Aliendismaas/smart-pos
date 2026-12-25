import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../services/sync_service.dart';
import '../utils/on_web.dart';

/// How live updates are doing, for the "Live" mark in the menu.
enum LiveState { off, connecting, live }

/// Keeps a shop's phones and computers up to date while they are open.
///
/// The server rings a doorbell (Laravel Reverb, Pusher's protocol) on the
/// shop's private channel whenever a device sends changes; the others pull
/// at once. The doorbell carries no data, so a missed one loses nothing:
/// a check every [pollWhileLive] catches up, and every [pollWithoutLive]
/// when there is no live connection (server without Reverb, network down,
/// a browser).
abstract final class LiveSync {
  static final state = ValueNotifier<LiveState>(LiveState.off);

  static Duration pollWhileLive = const Duration(minutes: 2);
  static Duration pollWithoutLive = const Duration(seconds: 15);
  static Duration tickEvery = const Duration(seconds: 3);

  /// No word from the server for this long: the connection is dead.
  static Duration silentLimit = const Duration(seconds: 75);
  static Duration pingEvery = const Duration(seconds: 30);

  /// Opens the connection. Replaced in tests.
  @visibleForTesting
  static Future<WebSocket> Function(String url) open = (url) =>
      WebSocket.connect(url).timeout(const Duration(seconds: 10));

  /// Something changed elsewhere, or it is time to check. Replaced in tests.
  @visibleForTesting
  static void Function() fetch = SyncService.syncNow;

  static bool _wanted = false;
  static Timer? _tick;
  static WebSocket? _socket;
  static StreamSubscription? _listening;
  static Timer? _ping;
  static bool _opening = false;
  static String? _target;
  static String? _channel;
  static DateTime _lastHeard = DateTime.now();
  static DateTime _lastFetch = DateTime.now();
  static DateTime? _retryAt;
  static int _failures = 0;

  /// Starts (or keeps) live updates while signed in. Safe to call again.
  static void start() {
    _wanted = true;
    _tick ??= Timer.periodic(tickEvery, (_) => _check());
    _lastFetch = DateTime.now();
    _check();
  }

  /// Stops live updates, e.g. when a phone app goes to the background.
  static Future<void> stop() async {
    _wanted = false;
    _tick?.cancel();
    _tick = null;
    await _close();
    _failures = 0;
    _retryAt = null;
  }

  /// Looks at what should be running and makes it so.
  static void _check() {
    if (!_wanted || !SyncService.isConnected) {
      if (_socket != null || _opening) _close();
      return;
    }
    final now = DateTime.now();
    final live = state.value == LiveState.live;
    if (now.difference(_lastFetch) >= (live ? pollWhileLive : pollWithoutLive)) {
      _fetch();
    }

    final info = SyncService.liveInfo;
    final target = info == null || onWeb ? null : _address(info);
    if (target != _target || target == null) {
      if (_socket != null || _opening) _close();
      _target = target;
      _channel = info?['channel'] as String?;
    }
    if (target == null) return;
    if (_socket != null && now.difference(_lastHeard) > silentLimit) {
      _close(failed: true);
      return;
    }
    final retry = _retryAt;
    if (_socket == null && !_opening && (retry == null || !now.isBefore(retry))) {
      _connect(target);
    }
  }

  static void _fetch() {
    _lastFetch = DateTime.now();
    fetch();
  }

  /// ws://host:port/app/key, on the server's own host unless it names one.
  static String? _address(Map<String, dynamic> info) {
    final key = info['key'];
    if (key is! String || key.isEmpty || info['channel'] is! String) {
      return null;
    }
    final host = info['host'] is String && (info['host'] as String).isNotEmpty
        ? info['host'] as String
        : Uri.tryParse(SyncService.serverUrl)?.host ?? '';
    if (host.isEmpty) return null;
    final port = info['port'] is int ? info['port'] as int : 8080;
    final ws = info['scheme'] == 'https' ? 'wss' : 'ws';
    return '$ws://$host:$port/app/$key?protocol=7&client=trezora'
        '&version=1.0&flash=false';
  }

  static Future<void> _connect(String target) async {
    _opening = true;
    state.value = LiveState.connecting;
    WebSocket socket;
    try {
      socket = await open(target);
    } catch (_) {
      _opening = false;
      _failed();
      return;
    }
    _opening = false;
    if (!_wanted || target != _target) {
      socket.close();
      return;
    }
    _socket = socket;
    _lastHeard = DateTime.now();
    _listening = socket.listen(
      (message) => _heard(socket, message),
      onDone: () => _lost(socket),
      onError: (_) => _lost(socket),
      cancelOnError: true,
    );
    _ping?.cancel();
    _ping = Timer.periodic(pingEvery, (_) => _send(socket, 'pusher:ping', {}));
  }

  static void _send(WebSocket socket, String event, Object data) {
    try {
      socket.add(jsonEncode({'event': event, 'data': data}));
    } catch (_) {}
  }

  static Future<void> _heard(WebSocket socket, Object? message) async {
    if (!identical(socket, _socket) || message is! String) return;
    _lastHeard = DateTime.now();
    final Map msg;
    try {
      final decoded = jsonDecode(message);
      if (decoded is! Map) return;
      msg = decoded;
    } catch (_) {
      return;
    }
    final event = msg['event'];
    Object? data = msg['data'];
    if (data is String) {
      try {
        data = jsonDecode(data);
      } catch (_) {}
    }
    switch (event) {
      case 'pusher:connection_established':
        final socketId = data is Map ? data['socket_id'] : null;
        if (socketId is String) await _subscribe(socket, socketId);
      case 'pusher_internal:subscription_succeeded':
        if (msg['channel'] == _channel) {
          state.value = LiveState.live;
          _failures = 0;
          _retryAt = null;
          // Catch up on anything sent while this device wasn't listening.
          _fetch();
        }
      case 'pusher:ping':
        _send(socket, 'pusher:pong', {});
      case 'changed':
        if (msg['channel'] != _channel) return;
        final from = data is Map ? data['from'] : null;
        if (from != null && from == SyncService.tokenId) return; // our own
        _fetch();
      case 'pusher:error':
        debugPrint('Live updates: $data');
    }
  }

  /// Asks the server for this device's pass to the shop's channel.
  static Future<void> _subscribe(WebSocket socket, String socketId) async {
    final channel = _channel;
    if (channel == null) return;
    try {
      final response = await SyncService.postSignedIn('/api/broadcasting/auth',
          {'socket_id': socketId, 'channel_name': channel});
      final body = response.statusCode == 200 ? jsonDecode(response.body) : null;
      final auth = body is Map ? body['auth'] : null;
      if (auth is! String) throw StateError('auth ${response.statusCode}');
      if (identical(socket, _socket)) {
        _send(socket, 'pusher:subscribe', {'auth': auth, 'channel': channel});
      }
    } catch (e) {
      debugPrint('Live updates: no pass for $channel ($e)');
      if (identical(socket, _socket)) _close(failed: true);
    }
  }

  static void _lost(WebSocket socket) {
    if (identical(socket, _socket)) _close(failed: true);
  }

  static void _failed() {
    _failures++;
    // 2, 4, 8 … seconds, at most a minute between tries.
    final wait = Duration(seconds: (1 << _failures.clamp(1, 6)).clamp(2, 60));
    _retryAt = DateTime.now().add(wait);
    state.value = LiveState.off;
  }

  static Future<void> _close({bool failed = false}) async {
    final socket = _socket;
    _socket = null;
    _ping?.cancel();
    _ping = null;
    await _listening?.cancel();
    _listening = null;
    try {
      await socket?.close();
    } catch (_) {}
    if (failed) {
      _failed();
    } else {
      state.value = LiveState.off;
    }
  }
}
