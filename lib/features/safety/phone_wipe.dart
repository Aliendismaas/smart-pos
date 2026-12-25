import '../../core/data/app_files.dart';
import '../../core/data/businesses.dart';
import '../../core/data/hive_database.dart';
import '../../core/l10n/l10n.dart';
import '../../core/services/sync_service.dart';
import '../../core/widgets/theme_reveal.dart';
import '../backup/backup_service.dart';
import '../staff/staff.dart';

/// Erases the open business from this phone: data, photos, restore points
/// and settings. Other businesses on the phone stay. The app then starts
/// like a new install; only the look and language stay (with other
/// businesses here, the phone's printer and server too).
Future<void> wipePhone() async {
  final keep = Businesses.others.isEmpty
      ? const {'dark_mode', themeSystemKey, L10n.settingsKey}
      : Businesses.phoneSettings.toSet();
  await SyncService.disconnect();
  final settings = HiveDatabase.settingsBox;
  await settings
      .deleteAll(settings.keys.where((k) => !keep.contains(k)).toList());
  await Future.wait([
    if (HiveDatabase.isOpen(HiveDatabase.productBoxName))
      HiveDatabase.productBox.clear(),
    if (HiveDatabase.isOpen(HiveDatabase.shopBoxName)) HiveDatabase.shopBox.clear(),
    if (HiveDatabase.isOpen(HiveDatabase.salesBoxName))
      HiveDatabase.salesBox.clear(),
    if (HiveDatabase.isOpen(HiveDatabase.expensesBoxName))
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
      if (HiveDatabase.isOpen(name)) HiveDatabase.box(name).clear(),
  ]);
  try {
    final docs = await BackupService.documents();
    for (final name in ['product_photos', 'restore_points']) {
      await AppFiles.deleteFolder('${docs.path}/$name');
    }
  } catch (_) {
    // Files still in use: the data itself is gone.
  }
  StaffSession.instance.lock();
  StaffSession.instance.refresh();
  SyncService.dataVersion.value++;
}
