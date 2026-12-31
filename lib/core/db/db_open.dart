import 'dart:io';
import 'dart:typed_data';

import 'package:sqlite3/common.dart';
import 'package:sqlite3/sqlite3.dart';

/// Phones and computers: SQLite in a file, bundled with the app.
Future<void> loadSqlite() async {}

CommonDatabase openDatabaseFile(String path) => sqlite3.open(path);

CommonDatabase openDatabaseInMemory() => sqlite3.openInMemory();

/// Write-ahead logging needs shared memory, which only real files have.
const bool canUseWal = true;

/// True inside `flutter test`, where a database nobody opened is kept in
/// memory instead.
bool get runningTests => Platform.environment['FLUTTER_TEST'] == 'true';

/// Where a database [name] can be kept for a moment (copies for backups).
String tempDatabasePath(String name) =>
    '${Directory.systemTemp.createTempSync('trezora_db').path}/$name';

void writeDatabaseFile(String path, Uint8List bytes) =>
    File(path).writeAsBytesSync(bytes, flush: true);

Uint8List readDatabaseFile(String path) => File(path).readAsBytesSync();

/// Deletes the database at [path] with its journal; a folder made by
/// [tempDatabasePath] goes too.
void deleteDatabaseFile(String path) {
  for (final end in ['', '-journal', '-wal', '-shm']) {
    try {
      File('$path$end').deleteSync();
    } catch (_) {}
  }
  final folder = File(path).parent;
  if (folder.path.split(RegExp(r'[/\\]')).last.startsWith('trezora_db')) {
    try {
      folder.deleteSync(recursive: true);
    } catch (_) {}
  }
}

/// Everything written is already on disk.
Future<void> flushDatabases() async {}
