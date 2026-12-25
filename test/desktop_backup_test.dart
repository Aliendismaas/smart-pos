import 'dart:io';
import 'dart:typed_data';

import 'package:billing_app/core/data/hive_database.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/features/backup/backup_service.dart';
import 'package:billing_app/features/desktop/widgets/page_header.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/staff/staff.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'support/desktop_app.dart';
import 'support/ui_harness.dart';

const _products = [
  Product(id: 'rice', name: 'Rice 5kg', barcode: '2', price: 16000),
];

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  late Directory hiveDir;
  late Directory docs;

  setUpAll(() async {
    await loadAppFonts();
    hiveDir = await Directory.systemTemp.createTemp('desktop_backup_test');
    docs = await Directory.systemTemp.createTemp('desktop_backup_docs');
    Hive.init(hiveDir.path);
    await Hive.openBox(HiveDatabase.settingsBoxName, bytes: Uint8List(0));
    BackupService.documents = () async => docs;
    // Two restore points: names are how the app reads their kind and time.
    final points = Directory('${docs.path}/restore_points')
      ..createSync(recursive: true);
    const ext = BackupService.extension;
    File('${points.path}/20261222-210000-daily.$ext').writeAsBytesSync([0]);
    File('${points.path}/20261223-091500-before-restore.$ext')
        .writeAsBytesSync([0]);
  });

  tearDownAll(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
    await docs.delete(recursive: true);
  });

  setUp(() {
    onWindows = true;
    StaffSession.instance.reset();
  });
  tearDown(() => onWindows = false);

  for (final (size, dark) in const [
    (Size(1360, 820), false),
    (Size(1360, 820), true),
    (Size(1024, 620), false),
  ]) {
    final name = '${size.width.toInt()}_${dark ? 'dark' : 'light'}';
    testWidgets('backup: $name', (tester) async {
      setScreen(tester, size, 1);
      await HiveDatabase.settingsBox.put('dark_mode', dark);
      final app = await pumpDesktopApp(tester,
          products: _products, initialLocation: '/backup');
      // The restore points are read from disk.
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();

      expect(find.byType(DesktopPageHeader), findsOneWidget);
      expect(_key('backup-save'), findsOneWidget);
      expect(_key('point-0'), findsOneWidget);
      expect(_key('point-1'), findsOneWidget);
      expect(find.text('Saved just before a restore'), findsOneWidget);
      expectNoOverflow(tester, 'backup');
      await screenshot(tester, app.shot, 'desktop_backup_$name');
    });
  }
}
