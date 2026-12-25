import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import '../utils/on_web.dart';
import 'sync_service.dart';

/// Asks Android what this phone is called ("TECNO KI5q"), so the owner can
/// tell the shop's phones apart. Keeps the default name elsewhere.
Future<void> loadDeviceName() async {
  if (onWeb) {
    SyncService.deviceName = 'Web browser';
    return;
  }
  if (onWindows) {
    // "(Windows)" so the shop's phones can tell a computer apart.
    final host = Platform.localHostname.trim();
    SyncService.deviceName = host.isEmpty ? 'Windows computer' : '$host (Windows)';
    return;
  }
  try {
    final name = await const MethodChannel('smart_pos/device')
        .invokeMethod<String>('name')
        .timeout(const Duration(seconds: 2));
    if (name != null && name.trim().isNotEmpty) {
      SyncService.deviceName = name.trim();
    }
  } catch (_) {}
}
