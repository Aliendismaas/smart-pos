import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/l10n/l10n.dart';
import '../../core/utils/whatsapp.dart';
import '../subscription/subscription.dart';

/// This copy of the app.
abstract final class AppInfo {
  static const name = 'Smart POS';

  /// True once the app can be found on Google Play. Until then there is
  /// nothing to rate.
  static bool onPlayStore = false;

  /// Reads the version. Tests replace it.
  @visibleForTesting
  static Future<PackageInfo> Function() read = PackageInfo.fromPlatform;

  /// "1.0.0 (1)", or empty when the phone won't say.
  static Future<String> version() async {
    try {
      final info = await read();
      return info.buildNumber.isEmpty
          ? info.version
          : '${info.version} (${info.buildNumber})';
    } catch (_) {
      return '';
    }
  }

  static Future<bool> openStorePage() async {
    try {
      final id = (await read()).packageName;
      return await Support.openLink(Uri.parse('market://details?id=$id'));
    } catch (_) {
      return false;
    }
  }
}

/// How to reach the people behind the app. The numbers are set in the
/// admin dashboard and come with the subscription.
abstract final class Support {
  static String get whatsapp {
    final s = SubscriptionStore.current.value?.whatsapp ?? '';
    return WhatsApp.number(s) == null ? '' : s;
  }

  static String get phone => SubscriptionStore.current.value?.phone ?? '';

  static bool get hasContact => whatsapp.isNotEmpty || phone.isNotEmpty;

  /// Opens the dialer or the store. Tests replace it.
  @visibleForTesting
  static Future<bool> Function(Uri uri) openLink = _launch;

  @visibleForTesting
  static void reset() {
    openLink = _launch;
    AppInfo.read = PackageInfo.fromPlatform;
    AppInfo.onPlayStore = false;
  }

  static Future<bool> _launch(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  static Future<bool> call() async {
    try {
      return await openLink(
          Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'[^\d+]'), '')));
    } catch (_) {
      return false;
    }
  }

  /// What support needs to know to help. The person sees it in WhatsApp
  /// and can change it before sending.
  static Future<String> message(String shopName) async {
    final version = await AppInfo.version();
    final code = SubscriptionStore.current.value?.shopCode ?? '';
    return [
      tr('Hello, I need help with Smart POS.'),
      '',
      if (shopName.trim().isNotEmpty)
        tr('Shop: {shop}', {
          'shop': code.isEmpty ? shopName.trim() : '${shopName.trim()} ($code)'
        }),
      if (version.isNotEmpty) tr('App version: {version}', {'version': version}),
      if (!kIsWeb) tr('Phone: {phone}', {'phone': _system}),
      '',
      tr('My problem: '),
    ].join('\n');
  }

  static String get _system {
    final os = Platform.operatingSystem;
    return '${os[0].toUpperCase()}${os.substring(1)} '
        '${Platform.operatingSystemVersion}';
  }

  static Future<bool> writeToUs(String shopName) async => WhatsApp.send(
      phone: WhatsApp.number(whatsapp), text: await message(shopName));
}
