import 'dart:io';

import 'package:hive_flutter/hive_flutter.dart';

import '../../core/data/businesses.dart';
import '../../core/data/hive_database.dart';
import '../../core/l10n/l10n.dart';
import '../../core/services/sync_service.dart';
import '../backup/backup_service.dart';
import '../staff/staff.dart';

/// Erases the open business from this phone: data, photos, restore points
/// and settings. Other businesses on the phone stay. The app then starts
/// like a new install; only the look and language stay (with other
/// businesses here, the phone's printer and server too).
Future<void> wipePhone() async {
  final keep = Businesses.others.isEmpty
      ? const {'dark_mode', L10n.settingsKey}
      : Businesses.phoneSettings.toSet();
  await SyncService.disconnect();
  final settings = HiveDatabase.settingsBox;
  await settings
      .deleteAll(settings.keys.where((k) => !keep.contains(k)).toList());
  await Future.wait([
    if (Hive.isBoxOpen(HiveDatabase.productBoxName))
      HiveDatabase.productBox.clear(),
    if (Hive.isBoxOpen(HiveDatabase.shopBoxName)) HiveDatabase.shopBox.clear(),
    if (Hive.isBoxOpen(HiveDatabase.salesBoxName))
      HiveDatabase.salesBox.clear(),
    if (Hive.isBoxOpen(HiveDatabase.expensesBoxName))
      HiveDatabase.expensesBox.clear(),
    for (final name in [
      HiveDatabase.syncQueueBoxName,
      HiveDatabase.dayBookBoxName,
      HiveDatabase.customersBoxName,
      HiveDatabase.inventoryBoxName,
      HiveDatabase.staffBoxName,
      HiveDatabase.invoicesBoxName,
      HiveDatabase.safetyBoxName,
    ])
      if (Hive.isBoxOpen(name)) Hive.box(name).clear(),
  ]);
  try {
    final docs = await BackupService.documents();
    for (final name in ['product_photos', 'restore_points']) {
      final dir = Directory('${docs.path}/$name');
      if (dir.existsSync()) await dir.delete(recursive: true);
    }
  } catch (_) {
    // Files still in use: the data itself is gone.
  }
  StaffSession.instance.lock();
  StaffSession.instance.refresh();
  SyncService.dataVersion.value++;
}
