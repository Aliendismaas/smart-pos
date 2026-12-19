import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../features/onboarding/onboarding.dart';
import '../../features/reminders/reminder_service.dart';
import '../../features/staff/staff.dart';
import '../../features/subscription/subscription.dart';
import '../l10n/l10n.dart';
import '../services/receipt_doc.dart';
import '../services/sync_service.dart';
import 'hive_database.dart';

/// A business whose data is on this phone.
class PhoneBusiness {
  /// Its place on this phone (see [Businesses.folderOf]).
  final String key;
  final String name;

  /// The shop on the server, once known.
  final String? shopId;
  final String? code;
  final bool signedIn;

  /// Changes that hadn't reached the server when it was last open.
  final int waiting;

  const PhoneBusiness({
    required this.key,
    required this.name,
    this.shopId,
    this.code,
    this.signedIn = false,
    this.waiting = 0,
  });

  Map<String, dynamic> toMap() => {
        'name': name,
        'shop_id': shopId,
        'code': code,
        'signed_in': signedIn,
        'waiting': waiting,
      };

  factory PhoneBusiness.fromMap(String key, Map map) => PhoneBusiness(
        key: key,
        name: '${map['name'] ?? ''}',
        shopId: map['shop_id'] as String?,
        code: map['code'] as String?,
        signedIn: map['signed_in'] == true,
        waiting: map['waiting'] is int ? map['waiting'] as int : 0,
      );
}

/// The businesses on this phone. Each has its own folder of data, photos
/// and restore points, so nothing is shared by accident and switching works
/// without internet. One is open at a time.
abstract final class Businesses {
  /// The first business, kept where the app always kept its data.
  static const mainKey = 'main';

  static const _currentKey = 'current';
  static const _prefix = 'b:';

  /// Settings of this phone rather than of a business: they follow along
  /// when switching.
  static const phoneSettings = [
    'dark_mode',
    L10n.settingsKey,
    'printer_mac',
    'printer_name',
    ReceiptPaper.settingKey,
    SyncService.serverUrlKey,
  ];

  static Box? get _box => Hive.isBoxOpen(HiveDatabase.businessesBoxName)
      ? Hive.box(HiveDatabase.businessesBoxName)
      : null;

  static String get currentKey =>
      _box?.get(_currentKey) as String? ?? mainKey;

  /// Where a business keeps its files, inside the app's own folder.
  static String folderOf(String key) =>
      key == mainKey ? '' : 'businesses/$key';

  /// Every business here, the open one first, then by name.
  static List<PhoneBusiness> get all {
    final box = _box;
    final open = _describe();
    return [
      open,
      ...[
        for (final key in box?.keys ?? const [])
          if (key is String && key.startsWith(_prefix) && box!.get(key) is Map)
            if (key.substring(_prefix.length) case final String k
                when k != open.key)
              PhoneBusiness.fromMap(k, box.get(key) as Map),
      ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
    ];
  }

  static List<PhoneBusiness> get others => all.sublist(1);

  static PhoneBusiness? byShop(String? shopId) => shopId == null
      ? null
      : all.where((b) => b.shopId == shopId).firstOrNull;

  /// A place for one more business.
  static String newKey() =>
      all.any((b) => b.key == mainKey) ? const Uuid().v4() : mainKey;

  /// The open business as it is now.
  static PhoneBusiness _describe() {
    final key = currentKey;
    final saved = _box?.get('$_prefix$key');
    final before = saved is Map ? PhoneBusiness.fromMap(key, saved) : null;
    final shop = Hive.isBoxOpen(HiveDatabase.shopBoxName)
        ? HiveDatabase.shopBox.values.firstOrNull
        : null;
    final typed = shop?.name.trim() ?? '';
    return PhoneBusiness(
      key: key,
      name: [
        if (typed != 'My Shop') typed,
        SyncService.businessName.trim(),
        before?.name ?? '',
        'My Shop',
      ].firstWhere((n) => n.isNotEmpty),
      shopId: SyncService.shopId,
      code: SubscriptionStore.current.value?.shopCode ?? before?.code,
      signedIn: SyncService.isConnected,
      waiting: SyncService.unsentChanges,
    );
  }

  /// Notes the open business in the list, for when another one is open.
  static Future<void> remember() async {
    final now = _describe();
    await _box?.put('$_prefix${now.key}', now.toMap());
  }

  // ------------------------------------------------------------ switching

  /// The app takes its screens down for [name] and completes once they are
  /// gone, so nothing reads data while it's being changed over.
  static Future<void> Function(String name)? hideApp;

  /// Brings the app back, on the business that is open now.
  static void Function({required bool ok, String? message})? showApp;

  /// Work on the open business that should finish first (daily backup).
  static Future<void>? chores;

  static bool _switching = false;
  static bool get switching => _switching;

  static const _sendWait = Duration(seconds: 8);
  static const _choresWait = Duration(seconds: 20);

  /// Opens the business at [key] (a new, empty place if it's not known
  /// yet). [then] runs before the app shows again, with that business's
  /// data open. With [forget] the one open now is dropped from this phone.
  /// Returns false when it couldn't be opened; the old one stays open.
  static Future<bool> open(
    String key, {
    required String name,
    Future<void> Function()? then,
    String? Function()? message,
    bool forget = false,
  }) async {
    if (_switching) return false;
    _switching = true;
    final from = currentKey;
    var ok = true;
    try {
      await hideApp?.call(name);
      if (!forget) {
        // Send what's waiting if that's quick; otherwise it keeps.
        if (SyncService.isConnected && SyncService.pendingCount > 0) {
          await SyncService.performSync().timeout(_sendWait,
              onTimeout: () => const SyncResult(success: false, message: ''));
        }
        await chores?.timeout(_choresWait, onTimeout: () {});
      }
      await SyncService.stop();
      await remember();
      final settings = HiveDatabase.settingsBox;
      final phone = {for (final k in phoneSettings) k: settings.get(k)};

      await HiveDatabase.closeBusiness();
      try {
        await HiveDatabase.openBusiness(folderOf(key));
      } catch (e) {
        debugPrint('Could not open the business: $e');
        ok = false;
        await HiveDatabase.closeBusiness();
        await HiveDatabase.openBusiness(folderOf(from));
      }
      if (ok) {
        await _box?.put(_currentKey, key);
        for (final e in phone.entries) {
          if (e.value == null) {
            await HiveDatabase.settingsBox.delete(e.key);
          } else {
            await HiveDatabase.settingsBox.put(e.key, e.value);
          }
        }
      }
      SubscriptionStore.load();
      StaffSession.instance.lock();
      ReminderService.forget();
      if (ok) {
        await then?.call();
        await remember();
        if (forget) await _drop(from);
      }
    } finally {
      _switching = false;
      showApp?.call(
        ok: ok,
        message: ok
            ? message?.call()
            : tr('That business could not be opened. Try again.'),
      );
    }
    return ok;
  }

  static Future<void> _drop(String key) async {
    await _box?.delete('$_prefix$key');
    if (key == mainKey) return; // Emptied already; its folder is the app's.
    try {
      final docs = await HiveDatabase.documents();
      final dir = Directory('${docs.path}/${folderOf(key)}');
      if (dir.existsSync()) await dir.delete(recursive: true);
    } catch (e) {
      debugPrint('Old business folder not removed: $e');
    }
  }

  /// A business opened from the owner's list is set up already.
  static Future<void> skipSetup() =>
      HiveDatabase.settingsBox.put(Onboarding.doneKey, true);
}
