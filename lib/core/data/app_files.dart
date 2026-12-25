import 'dart:io';
import 'dart:typed_data';

import 'package:hive/hive.dart';
import 'package:share_plus/share_plus.dart';

import '../utils/on_web.dart';

/// The app's own files (photos, restore points), by path. On a phone they
/// are real files; a browser has none, so there they are kept in its
/// storage under the same paths.
abstract final class AppFiles {
  /// The browser's files. Shared by all businesses: the paths differ.
  static const boxName = 'files';

  static LazyBox get _box => Hive.lazyBox(boxName);

  static Future<void> init() async {
    if (onWeb) await Hive.openLazyBox(boxName);
  }

  static bool exists(String path) =>
      onWeb ? _box.containsKey(path) : File(path).existsSync();

  /// Throws when there is no such file.
  static Future<Uint8List> read(String path) async {
    if (!onWeb) return File(path).readAsBytes();
    final bytes = await _box.get(path);
    if (bytes is! Uint8List) throw StateError('No file at $path');
    return bytes;
  }

  /// Saves [bytes], making the folder when it's not there yet.
  static Future<void> write(String path, List<int> bytes) async {
    if (onWeb) {
      // A copy: the browser stores the whole buffer behind a list.
      await _box.put(path, Uint8List.fromList(bytes));
      return;
    }
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  /// Best effort: a leftover file is harmless.
  static Future<void> delete(String? path) async {
    if (path == null) return;
    try {
      if (onWeb) {
        await _box.delete(path);
        return;
      }
      // Small files: done at once, so nothing is left half-way.
      final file = File(path);
      if (file.existsSync()) file.deleteSync();
    } catch (_) {}
  }

  /// The paths of the files in [folder]; none when it doesn't exist.
  static List<String> list(String folder) {
    if (onWeb) {
      return [
        for (final key in _box.keys)
          if ('$key'.startsWith('$folder/') &&
              !'$key'.substring(folder.length + 1).contains('/'))
            '$key',
      ];
    }
    final dir = Directory(folder);
    if (!dir.existsSync()) return const [];
    return [for (final f in dir.listSync().whereType<File>()) f.path];
  }

  static Future<void> deleteFolder(String folder) async {
    if (onWeb) {
      await _box.deleteAll(
          _box.keys.where((k) => '$k'.startsWith('$folder/')).toList());
      return;
    }
    final dir = Directory(folder);
    if (dir.existsSync()) await dir.delete(recursive: true);
  }

  /// Hands a file to the person using the browser: it lands in their
  /// Downloads. Replaced in tests.
  static Future<void> Function(Uint8List bytes, String name, String type)
      download = _download;

  static Future<void> _download(Uint8List bytes, String name, String type) =>
      XFile.fromData(bytes, name: name, mimeType: type).saveTo(name);
}
