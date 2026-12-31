import 'dart:math';
import 'dart:typed_data';

import 'package:sqlite3/wasm.dart';

/// Browsers: SQLite as WebAssembly (web/sqlite3.wasm, from the sqlite3
/// package's release for the same version), with its files kept in the
/// browser's IndexedDB. Only one tab runs the app at a time (claimTab), as
/// this storage is not shared between tabs.
WasmSqlite3? _sqlite;
IndexedDbFileSystem? _files;

Future<void> loadSqlite() async {
  if (_sqlite != null) return;
  final sqlite = await WasmSqlite3.loadFromUrl(Uri.parse('sqlite3.wasm'));
  final files = await IndexedDbFileSystem.open(dbName: 'trezora_sqlite');
  sqlite.registerVirtualFileSystem(files, makeDefault: true);
  _files = files;
  _sqlite = sqlite;
}

WasmSqlite3 get _loaded =>
    _sqlite ?? (throw StateError('SQLite is not loaded yet (loadSqlite).'));

CommonDatabase openDatabaseFile(String path) => _loaded.open(path);

CommonDatabase openDatabaseInMemory() => _loaded.openInMemory();

const bool canUseWal = false;

bool get runningTests => false;

final _random = Random();

String tempDatabasePath(String name) =>
    '/tmp/${DateTime.now().microsecondsSinceEpoch}-'
    '${_random.nextInt(1 << 30)}/$name';

IndexedDbFileSystem get _fs =>
    _files ?? (throw StateError('SQLite is not loaded yet (loadSqlite).'));

void writeDatabaseFile(String path, Uint8List bytes) {
  deleteDatabaseFile(path);
  final file = _fs
      .xOpen(Sqlite3Filename(path),
          SqlFlag.SQLITE_OPEN_CREATE | SqlFlag.SQLITE_OPEN_READWRITE)
      .file;
  try {
    file.xWrite(bytes, 0);
    file.xSync(0);
  } finally {
    file.xClose();
  }
}

Uint8List readDatabaseFile(String path) {
  final file =
      _fs.xOpen(Sqlite3Filename(path), SqlFlag.SQLITE_OPEN_READONLY).file;
  try {
    final bytes = Uint8List(file.xFileSize());
    file.xRead(bytes, 0);
    return bytes;
  } finally {
    file.xClose();
  }
}

void deleteDatabaseFile(String path) {
  for (final end in ['', '-journal', '-wal', '-shm']) {
    if (_fs.xAccess('$path$end', 0) != 0) _fs.xDelete('$path$end', 0);
  }
}

/// Waits until everything written is in IndexedDB.
Future<void> flushDatabases() async => _files?.flush();
