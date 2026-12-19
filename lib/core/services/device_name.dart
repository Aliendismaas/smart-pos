import 'package:flutter/services.dart';

import 'sync_service.dart';

/// Asks Android what this phone is called ("TECNO KI5q"), so the owner can
/// tell the shop's phones apart. Keeps the default name elsewhere.
Future<void> loadDeviceName() async {
  try {
    final name = await const MethodChannel('smart_pos/device')
        .invokeMethod<String>('name')
        .timeout(const Duration(seconds: 2));
    if (name != null && name.trim().isNotEmpty) {
      SyncService.deviceName = name.trim();
    }
  } catch (_) {}
}
