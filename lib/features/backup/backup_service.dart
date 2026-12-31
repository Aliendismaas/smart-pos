import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hive/hive.dart';
import 'package:intl/intl.dart';

import '../../core/data/app_files.dart';
import '../../core/data/hive_bytes.dart';
import '../../core/data/hive_database.dart';
import '../../core/db/app_db.dart';
import '../../core/db/db_backup.dart';
import '../../core/db/sale_table.dart';
import '../../core/services/sync_service.dart';
import '../../core/utils/on_web.dart';
import '../expenses/data/models/expense_model.dart';
import '../product/data/models/product_model.dart';
import '../sales/data/app_sales.dart';
import '../sales/data/models/sale_transaction_model.dart';
import '../billing/data/held_sales_store.dart';
import '../safety/activity_log.dart';
import '../staff/staff.dart';
import '../../core/l10n/l10n.dart';

/// Something went wrong with a backup; [message] is for the shopkeeper.
class BackupException implements Exception {
  final String message;

  const BackupException(this.message);

  @override
  String toString() => message;
}

/// The password didn't open a locked backup.
class WrongPassword extends BackupException {
  WrongPassword() : super(tr('Wrong password. Try again.'));
}

/// What a backup file holds, readable without its password.
class BackupInfo {
  final DateTime created;
  final String shopName;
  final bool locked;
  final int photos;

  /// Products, sales and expenses. Left out of locked backups.
  final Map<String, int> counts;

  const BackupInfo({
    required this.created,
    required this.shopName,
    required this.locked,
    required this.photos,
    required this.counts,
  });

  factory BackupInfo._fromJson(Map json) => BackupInfo(
        created: DateTime.tryParse('${json['created']}')?.toLocal() ??
            DateTime.fromMillisecondsSinceEpoch(0),
        shopName: '${json['shop'] ?? ''}',
        locked: json['lock'] is Map,
        photos: json['photos'] is int ? json['photos'] as int : 0,
        counts: {
          if (json['counts'] is Map)
            for (final e in (json['counts'] as Map).entries)
              if (e.value is int) '${e.key}': e.value as int,
        },
      );
}

/// A copy kept on this phone (no photos: they stay on the phone anyway).
class RestorePoint {
  final File file;
  final DateTime created;

  /// Saved just before a restore, so the restore can be undone.
  final bool beforeRestore;

  const RestorePoint(this.file, this.created, {required this.beforeRestore});
}

/// Backup files: the shop's data (and photos) in one zip, optionally locked
/// with a password. Restoring replaces everything on this phone.
abstract final class BackupService {
  static const extension = 'trezora';
  static const _manifestName = 'trezora-backup.json';

  // The app was called Smart POS before: its backups still open.
  static const _oldExtension = 'smartpos';
  static const _oldManifestName = 'smartpos-backup.json';
  static const _appNames = ['Trezora', 'Smart POS'];

  static bool isBackupName(String name) =>
      name.endsWith('.$extension') || name.endsWith('.$_oldExtension');

  /// The shop's part of a [fileName], under the app's new or old name.
  static String shopInName(String name) => name
      .replaceFirst(RegExp(r'\d{4}-\d{2}-\d{2}-\d{4}\..*$'), '')
      .replaceFirst(RegExp(r'^(Trezora|Smart-POS)-'), '');
  static const _lockedData = 'data.bin';
  /// 1: every box as a Hive file. 2: what the phone keeps in SQLite is in
  /// `data/trezora.db` instead (named in the manifest's `in_database`).
  static const _format = 2;
  static const _databaseFile = 'data/${AppDb.fileName}';

  /// Off in tests that need a backup as older apps made them.
  @visibleForTesting
  static bool databaseInBackups = true;

  /// Everything the shop owns. The sync queue isn't included: it is this
  /// phone's link with the online account.
  static const boxes = [
    HiveDatabase.productBoxName,
    HiveDatabase.shopBoxName,
    HiveDatabase.settingsBoxName,
    HiveDatabase.salesBoxName,
    HiveDatabase.expensesBoxName,
    HiveDatabase.dayBookBoxName,
    HiveDatabase.customersBoxName,
    HiveDatabase.inventoryBoxName,
    HiveDatabase.staffBoxName,
    HiveDatabase.invoicesBoxName,
    HiveDatabase.safetyBoxName,
  ];

  // Settings, all kept on this phone and never in a backup.
  static const lastBackupKey = 'backup_last_at';
  static const lastWhereKey = 'backup_last_where';
  static const dailyPointsKey = 'backup_daily_points';
  static const lastPointKey = 'backup_last_point_at';
  static const includePhotosKey = 'backup_include_photos';

  /// Settings that belong to this phone: the online account sign-in, backup
  /// schedule, sales on hold and the Bluetooth printer.
  static bool keepsOnPhone(String key) =>
      key.startsWith('sync_') ||
      key.startsWith('backup_') ||
      key == HeldSalesStore.key ||
      key == 'printer_mac' ||
      key == 'printer_name';

  /// Password stretching; lower in tests.
  static int kdfIterations = 120000;

  /// The open business's folder.
  static Future<Directory> Function() documents =
      HiveDatabase.businessDirectory;

  /// Zipping and encryption run away from the screen so it doesn't freeze.
  static Future<R> Function<R>(FutureOr<R> Function() task) heavy = _heavy;

  static Future<R> _heavy<R>(FutureOr<R> Function() task) async {
    if (!onWeb) return Isolate.run(task);
    // A browser has only the one thread: let "please wait" show first.
    await Future<void>.delayed(const Duration(milliseconds: 60));
    return task();
  }

  static DateTime Function() now = DateTime.now;

  static Box get _settings => HiveDatabase.settingsBox;

  static DateTime? get lastBackup => _date(_settings.get(lastBackupKey));

  /// 'file' or 'drive'.
  static String? get lastWhere => _settings.get(lastWhereKey) as String?;

  static bool get dailyPoints =>
      _settings.get(dailyPointsKey, defaultValue: true) != false;

  static bool get includePhotos =>
      _settings.get(includePhotosKey, defaultValue: true) != false;

  static Future<void> markBackedUp(String where) => _settings.putAll({
        lastBackupKey: now().toIso8601String(),
        lastWhereKey: where,
      });

  static DateTime? _date(Object? v) =>
      v is String ? DateTime.tryParse(v) : null;

  static String get shopName {
    if (!HiveDatabase.isOpen(HiveDatabase.shopBoxName)) return '';
    final shops = HiveDatabase.shopBox.values;
    return shops.isEmpty ? '' : shops.first.name;
  }

  /// e.g. `Trezora-Duka-la-Asha-2026-12-16-2248.trezora`.
  static String fileName([DateTime? at]) {
    final shop = shopName
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final stamp = DateFormat('yyyy-MM-dd-HHmm').format(at ?? now());
    return 'Trezora-${shop.isEmpty ? '' : '$shop-'}$stamp.$extension';
  }

  static Box _box(String name) => switch (name) {
        HiveDatabase.productBoxName => HiveDatabase.productBox,
        HiveDatabase.shopBoxName => HiveDatabase.shopBox,
        // Only when SQLite isn't open (some tests).
        HiveDatabase.salesBoxName =>
          HiveDatabase.box<SaleTransactionModel>(name),
        HiveDatabase.expensesBoxName => HiveDatabase.expensesBox,
        _ => HiveDatabase.box(name),
      };

  // ------------------------------------------------------------- create

  /// The whole shop as one file. Photos are the product and expense photos
  /// that are still on the phone.
  static Future<Uint8List> create({
    bool includePhotos = true,
    String? password,
  }) async {
    final inDb = databaseInBackups ? _dbBoxes : const <String>{};
    final boxFiles = await _boxFiles(skip: inDb);
    final database = inDb.isEmpty ? null : DbBackup.snapshot();
    final photoPaths = includePhotos ? _photoPaths() : const <String>[];
    // A phone reads its photos while zipping, a few at a time.
    final webPhotos = <String, Uint8List>{
      if (onWeb)
        for (final path in photoPaths)
          if (AppFiles.exists(path)) path: await AppFiles.read(path),
    };
    final inBrowser = onWeb;
    final manifest = <String, dynamic>{
      'app': 'Trezora',
      // Older apps can still read a backup with no database in it.
      'format': inDb.isEmpty ? 1 : _format,
      if (inDb.isNotEmpty) 'in_database': inDb.toList()..sort(),
      'created': now().toUtc().toIso8601String(),
      'shop': shopName,
      'counts': {
        'products': _count(HiveDatabase.productBoxName),
        'sales': _count(HiveDatabase.salesBoxName),
        'expenses': _count(HiveDatabase.expensesBoxName),
      },
    };
    final iterations = kdfIterations;
    return heavy(() => _build(
          boxFiles: boxFiles,
          database: database,
          photoPaths: photoPaths,
          webPhotos: inBrowser ? webPhotos : null,
          manifest: manifest,
          password: password,
          iterations: iterations,
        ));
  }

  static int _count(String box) => _inSqlite(box)
      ? SaleTable.count
      : HiveDatabase.isOpen(box)
          ? _box(box).length
          : 0;

  /// Sales are kept in SQLite once a business is open (in tests, maybe
  /// not); a backup then carries them in the database file.
  static bool _inSqlite(String box) =>
      box == HiveDatabase.salesBoxName && AppDb.isOpen;

  static bool _has(String box) => _inSqlite(box) || HiveDatabase.isOpen(box);

  /// The boxes this phone keeps in SQLite, which a backup carries as the
  /// database file.
  static Set<String> get _dbBoxes => {
        if (_inSqlite(HiveDatabase.salesBoxName)) HiveDatabase.salesBoxName,
        if (HiveDatabase.inDb && AppDb.isOpen) ...HiveDatabase.sqlBoxNames,
      };

  /// Each box written as its own Hive file, exactly as the phone keeps it;
  /// those in [skip] are left out.
  static Future<Map<String, Uint8List>> _boxFiles(
      {Set<String> skip = const {}}) async {
    Map<dynamic, dynamic> entriesOf(String name) {
      if (_inSqlite(name)) return {for (final s in SaleTable.all()) s.id: s};
      final entries = Map<dynamic, dynamic>.of(_box(name).toMap());
      if (name == HiveDatabase.settingsBoxName) {
        entries.removeWhere((k, _) => keepsOnPhone('$k'));
      }
      return entries;
    }

    if (onWeb) {
      return {
        for (final name in boxes)
          if (_has(name) && !skip.contains(name))
            name: hiveFileBytes(entriesOf(name)),
      };
    }
    final work = await Directory.systemTemp.createTemp('trezora_backup');
    final out = <String, Uint8List>{};
    try {
      for (final name in boxes) {
        if (!_has(name) || skip.contains(name)) continue;
        final entries = entriesOf(name);
        final copyName = 'backup_copy_$name';
        final copy = await Hive.openBox(copyName, path: work.path);
        try {
          await copy.putAll(entries);
        } finally {
          await copy.close();
        }
        out[name] = await File('${work.path}/$copyName.hive').readAsBytes();
      }
    } finally {
      try {
        await work.delete(recursive: true);
      } catch (_) {}
    }
    return out;
  }

  static List<String> _photoPaths() {
    final paths = <String>{};
    if (HiveDatabase.isOpen(HiveDatabase.productBoxName)) {
      for (final p in HiveDatabase.productBox.values) {
        if (p.imagePath != null) paths.add(p.imagePath!);
      }
    }
    if (HiveDatabase.isOpen(HiveDatabase.expensesBoxName)) {
      for (final e in HiveDatabase.expensesBox.values) {
        if (e.photoPath != null) paths.add(e.photoPath!);
      }
    }
    return paths.toList();
  }

  static Future<Uint8List> _build({
    required Map<String, Uint8List> boxFiles,
    required Uint8List? database,
    required List<String> photoPaths,
    required Map<String, Uint8List>? webPhotos,
    required Map<String, dynamic> manifest,
    required String? password,
    required int iterations,
  }) async {
    final files = <ArchiveFile>[
      for (final e in boxFiles.entries)
        ArchiveFile.bytes('data/${e.key}.hive', e.value),
      if (database != null) ArchiveFile.bytes(_databaseFile, database),
    ];
    final seen = <String>{};
    for (final path in photoPaths) {
      final name = _baseName(path);
      final file = File(path);
      final Uint8List bytes;
      if (webPhotos != null) {
        final kept = webPhotos[path];
        if (!seen.add(name) || kept == null) continue;
        bytes = kept;
      } else {
        if (!seen.add(name) || !file.existsSync()) continue;
        bytes = file.readAsBytesSync();
      }
      // Photos are already compressed.
      files.add(ArchiveFile.noCompress('photos/$name', bytes.length, bytes));
    }
    manifest['photos'] = seen.length;

    if (password == null) {
      return _zip([_manifestFile(manifest), ...files]);
    }
    final salt = _randomBytes(16);
    final key = await _key(password, salt, iterations);
    final cipher = Chacha20.poly1305Aead();
    final nonce = cipher.newNonce();
    final sealed =
        await cipher.encrypt(_zip(files), secretKey: key, nonce: nonce);
    manifest
      ..remove('counts')
      ..['lock'] = {
        'kdf': 'pbkdf2-hmac-sha256',
        'iterations': iterations,
        'salt': base64Encode(salt),
        'cipher': 'chacha20-poly1305',
        'nonce': base64Encode(nonce),
        'mac': base64Encode(sealed.mac.bytes),
      };
    final data = Uint8List.fromList(sealed.cipherText);
    return _zip([
      _manifestFile(manifest),
      ArchiveFile.noCompress(_lockedData, data.length, data),
    ]);
  }

  static ArchiveFile _manifestFile(Map<String, dynamic> manifest) =>
      ArchiveFile.string(_manifestName, jsonEncode(manifest));

  static Uint8List _zip(List<ArchiveFile> files) {
    final archive = Archive();
    for (final f in files) {
      archive.addFile(f);
    }
    return ZipEncoder().encodeBytes(archive);
  }

  static Future<SecretKey> _key(String password, List<int> salt, int rounds) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: rounds, bits: 256)
          .deriveKeyFromPassword(password: password, nonce: salt);

  static List<int> _randomBytes(int n) {
    final random = Random.secure();
    return List<int>.generate(n, (_) => random.nextInt(256));
  }

  static String _baseName(String path) => path.split(RegExp(r'[/\\]')).last;

  // --------------------------------------------------------------- read

  /// What's in a backup file; throws [BackupException] if it isn't one.
  static BackupInfo readInfo(Uint8List bytes) =>
      BackupInfo._fromJson(_manifest(_unzip(bytes)));

  static Archive _unzip(Uint8List bytes) {
    try {
      return ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw BackupException(tr("This isn't a Trezora backup file."));
    }
  }

  static Map _manifest(Archive archive) {
    final file = archive.findFile(_manifestName) ??
        archive.findFile(_oldManifestName);
    Object? json;
    try {
      json = file == null ? null : jsonDecode(utf8.decode(file.content));
    } catch (_) {}
    if (json is! Map || !_appNames.contains(json['app'])) {
      throw BackupException(tr("This isn't a Trezora backup file."));
    }
    if (json['format'] is! int || (json['format'] as int) > _format) {
      throw BackupException(
          tr('This backup was made by a newer version of Trezora. Update the '
          'app, then try again.'));
    }
    return json;
  }

  /// The files inside, unlocked.
  static Future<Map<String, Uint8List>> _contents(
      Uint8List bytes, String? password) async {
    final outer = _unzip(bytes);
    final manifest = _manifest(outer);
    var archive = outer;
    final lock = manifest['lock'];
    if (lock is Map) {
      if (password == null || password.isEmpty) throw WrongPassword();
      final data = outer.findFile(_lockedData);
      if (data == null) {
        throw BackupException(tr('This backup file is damaged.'));
      }
      final List<int> plain;
      try {
        final key = await _key(password, base64Decode('${lock['salt']}'),
            lock['iterations'] as int);
        plain = await Chacha20.poly1305Aead().decrypt(
          SecretBox(data.content,
              nonce: base64Decode('${lock['nonce']}'),
              mac: Mac(base64Decode('${lock['mac']}'))),
          secretKey: key,
        );
      } on SecretBoxAuthenticationError {
        throw WrongPassword();
      } catch (_) {
        throw BackupException(tr('This backup file is damaged.'));
      }
      archive = _unzip(Uint8List.fromList(plain));
    }
    return {
      for (final f in archive.files)
        if (f.isFile &&
            f.name != _manifestName &&
            f.name != _oldManifestName)
          f.name: f.content,
    };
  }

  // ------------------------------------------------------------ restore

  /// Checks a locked backup's password without changing anything.
  static Future<void> checkPassword(Uint8List bytes, String password) async {
    await heavy(() => _contents(bytes, password));
  }

  /// Replaces everything on this phone with the backup. A restore point is
  /// saved first, so this can be undone.
  static Future<void> restore(Uint8List bytes, {String? password}) async {
    if (SyncService.isConnected) {
      throw BackupException(
          tr('This phone is signed in to an online account. Sign out first, '
          'then restore.'));
    }
    final files = await heavy(() => _contents(bytes, password));
    final inDatabase = {
      for (final name in _manifest(_unzip(bytes))['in_database'] as List? ??
          const [])
        '$name',
    };

    // Read everything before touching the shop's data.
    final restored = <String, Map<dynamic, dynamic>>{};
    for (final name in boxes) {
      final data = files['data/$name.hive'];
      if (data == null) continue;
      final copyName = 'restore_copy_$name';
      final copy = await Hive.openBox(copyName, bytes: data);
      try {
        restored[name] = Map<dynamic, dynamic>.of(copy.toMap());
      } catch (_) {
        throw BackupException(tr('This backup file is damaged.'));
      } finally {
        await copy.close();
      }
    }
    final dbBytes = files[_databaseFile];
    if (dbBytes == null && inDatabase.isNotEmpty) {
      throw BackupException(tr('This backup file is damaged.'));
    }
    if (dbBytes != null && _dbBoxes.isEmpty) {
      throw BackupException(tr('This backup was made by the phone or '
          'computer app. Restore it there.'));
    }
    if (!restored.containsKey(HiveDatabase.productBoxName) &&
        !restored.containsKey(HiveDatabase.salesBoxName) &&
        dbBytes == null) {
      throw BackupException(tr('This backup file is damaged.'));
    }
    // What the database in the backup brings; anything else still comes
    // from its Hive file, as before.
    final fromDb = inDatabase.intersection(_dbBoxes);
    DbCopy? database;
    if (dbBytes != null) {
      try {
        database = DbBackup.prepare(dbBytes);
      } on StateError {
        throw BackupException(
            tr('This backup was made by a newer version of Trezora. Update the '
            'app, then try again.'));
      } catch (_) {
        throw BackupException(tr('This backup file is damaged.'));
      }
    }
    try {
      await _restore(bytes, files, restored, database, fromDb);
    } finally {
      database?.dispose();
    }
  }

  static Future<void> _restore(
    Uint8List bytes,
    Map<String, Uint8List> files,
    Map<String, Map<dynamic, dynamic>> restored,
    DbCopy? database,
    Set<String> fromDb,
  ) async {
    await saveRestorePoint(beforeRestore: true);

    final photoDir = '${(await documents()).path}/product_photos';
    for (final e in files.entries) {
      if (!e.key.startsWith('photos/')) continue;
      await AppFiles.write('$photoDir/${_baseName(e.key)}', e.value);
    }
    String? relink(String? path) {
      if (path == null) return null;
      final here = '$photoDir/${_baseName(path)}';
      if (AppFiles.exists(here)) return here;
      return AppFiles.exists(path) ? path : null;
    }

    if (database != null) {
      DbBackup.restore(database,
          sales: fromDb.contains(HiveDatabase.salesBoxName),
          boxes: fromDb.difference({HiveDatabase.salesBoxName}));
    }
    if (_inSqlite(HiveDatabase.salesBoxName) &&
        !fromDb.contains(HiveDatabase.salesBoxName)) {
      final sales = (restored[HiveDatabase.salesBoxName] ?? const {})
          .values
          .whereType<SaleTransactionModel>()
          .toList();
      await AppSales.replaceAll(sales);
    }
    for (final name in boxes) {
      if (!HiveDatabase.isOpen(name) || fromDb.contains(name)) continue;
      final live = _box(name);
      final entries = restored[name] ?? const {};
      switch (name) {
        case HiveDatabase.settingsBoxName:
          await live
              .deleteAll(live.keys.where((k) => !keepsOnPhone('$k')).toList());
          await live.putAll({
            for (final e in entries.entries)
              if (!keepsOnPhone('${e.key}')) e.key: e.value,
          });
        case HiveDatabase.productBoxName:
          await live.clear();
          await HiveDatabase.productBox.putAll({
            for (final e in entries.entries)
              if (e.value is ProductModel)
                e.key: _withImage(e.value as ProductModel,
                    relink((e.value as ProductModel).imagePath)),
          });
        case HiveDatabase.expensesBoxName:
          await live.clear();
          await HiveDatabase.expensesBox.putAll({
            for (final e in entries.entries)
              if (e.value is ExpenseModel)
                e.key: _withPhoto(e.value as ExpenseModel,
                    relink((e.value as ExpenseModel).photoPath)),
          });
        case HiveDatabase.shopBoxName:
          await live.clear();
          await HiveDatabase.shopBox.putAll(entries.cast());
        case HiveDatabase.salesBoxName:
          // Only when SQLite isn't open (see _inSqlite).
          await live.clear();
          await (live as Box<SaleTransactionModel>).putAll(entries.cast());
        case HiveDatabase.safetyBoxName:
          // The activity log only grows: a restore can't hide what was done.
          await live.deleteAll(live.keys
              .where((k) => !'$k'.startsWith(ActivityLog.prefix))
              .toList());
          await live.putAll(entries);
        default:
          await live.clear();
          await live.putAll(entries);
      }
    }

    await ActivityLog.add(ActivityKind.backupRestored,
        note: DateFormat('d MMM y, HH:mm').format(readInfo(bytes).created));
    // Screens reload; whoever was at the till signs in again.
    SyncService.dataVersion.value++;
    final session = StaffSession.instance;
    if (session.enabled) {
      session.lock();
    } else {
      session.refresh();
    }
  }

  static ProductModel _withImage(ProductModel p, String? path) =>
      p.imagePath == path
          ? p
          : ProductModel.fromEntity(
              p.toEntity().copyWith(
                  imagePath: path,
                  clearImage: path == null,
                  photoId: path == null ? null : p.photoId));

  static ExpenseModel _withPhoto(ExpenseModel e, String? path) =>
      e.photoPath == path
          ? e
          : ExpenseModel(
              id: e.id,
              title: e.title,
              description: e.description,
              amount: e.amount,
              dateTime: e.dateTime,
              category: e.category,
              type: e.type,
              frequency: e.frequency,
              customPeriodDays: e.customPeriodDays,
              paidBy: e.paidBy,
              fromDrawer: e.fromDrawer,
              photoPath: path,
              workerId: e.workerId,
              payMonth: e.payMonth,
              isAdvance: e.isAdvance,
              accountId: e.accountId,
            );

  // ------------------------------------------------------ restore points

  static const _keepDaily = 7;
  static const _keepBeforeRestore = 3;

  static Future<String> _pointsDir() async =>
      '${(await documents()).path}/restore_points';

  static bool get _hasData =>
      _count(HiveDatabase.productBoxName) > 0 ||
      _count(HiveDatabase.salesBoxName) > 0 ||
      _count(HiveDatabase.expensesBoxName) > 0 ||
      _count(HiveDatabase.customersBoxName) > 0;

  /// Saves a copy on this phone. Skipped while the shop is still empty.
  static Future<RestorePoint?> saveRestorePoint(
      {bool beforeRestore = false}) async {
    if (!_hasData) return null;
    final bytes = await create(includePhotos: false);
    final dir = await _pointsDir();
    final at = now();
    final kind = beforeRestore ? 'before-restore' : 'daily';
    final file = File('$dir/'
        '${DateFormat('yyyyMMdd-HHmmss').format(at)}-$kind.$extension');
    await AppFiles.write(file.path, bytes);
    if (!beforeRestore) {
      await _settings.put(lastPointKey, at.toIso8601String());
    }
    await _prune();
    return RestorePoint(file, at, beforeRestore: beforeRestore);
  }

  /// Newest first.
  static Future<List<RestorePoint>> restorePoints() async {
    final dir = await _pointsDir();
    final pattern = RegExp(r'^(\d{8})-(\d{6})-(daily|before-restore)\.'
        '($extension|$_oldExtension)\$');
    final points = <RestorePoint>[];
    for (final path in AppFiles.list(dir)) {
      final m = pattern.firstMatch(_baseName(path));
      if (m == null) continue;
      final d = m[1]!, t = m[2]!;
      int n(String s, int a, int b) => int.parse(s.substring(a, b));
      final at = DateTime(n(d, 0, 4), n(d, 4, 6), n(d, 6, 8), n(t, 0, 2),
          n(t, 2, 4), n(t, 4, 6));
      points.add(RestorePoint(File(path), at, beforeRestore: m[3] != 'daily'));
    }
    points.sort((a, b) => b.created.compareTo(a.created));
    return points;
  }

  static Future<void> _prune() async {
    final points = await restorePoints();
    var daily = 0, before = 0;
    for (final p in points) {
      final keep = p.beforeRestore
          ? ++before <= _keepBeforeRestore
          : ++daily <= _keepDaily;
      if (!keep) await AppFiles.delete(p.file.path);
    }
  }

  /// Once a day, when the app opens. Never throws.
  static Future<void> dailyRestorePoint() async {
    try {
      if (!dailyPoints) return;
      final last = _date(_settings.get(lastPointKey));
      if (last != null && now().difference(last) < const Duration(hours: 20)) {
        return;
      }
      await saveRestorePoint();
    } catch (_) {}
  }

  static Future<void> setDailyPoints(bool on) =>
      _settings.put(dailyPointsKey, on);

  static Future<void> setIncludePhotos(bool on) =>
      _settings.put(includePhotosKey, on);
}
