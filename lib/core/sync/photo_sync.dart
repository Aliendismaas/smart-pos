import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;

import '../../features/product/data/models/product_model.dart';
import '../../features/product/domain/entities/product.dart';
import '../data/hive_database.dart';
import '../services/sync_service.dart';
import 'sync_collections.dart';

/// Product photos between the phones of one shop.
///
/// A photo's name is the SHA-256 of its bytes plus ".jpg" or ".png", so a
/// name always means the same picture and uploading it again is harmless.
/// Before sending changes the phone uploads photos the server doesn't have
/// yet; after receiving changes it downloads photos it is missing. A photo
/// that fails is tried again on the next sync; it never stops a sync.
class PhotoSync {
  PhotoSync._();

  /// Photo names this phone knows the server has (per account).
  static const uploadedKey = 'sync_photos_on_server';

  static const _timeout = Duration(seconds: 30);

  /// Where downloaded photos are saved. Replaceable in tests.
  static Future<Directory> Function() directory = _defaultDirectory;

  static Future<Directory> _defaultDirectory() async {
    final home = await HiveDatabase.businessDirectory();
    return Directory('${home.path}/product_photos');
  }

  static Box get _settings => HiveDatabase.settingsBox;

  static Set<String> get _uploaded =>
      {...((_settings.get(uploadedKey) as List?) ?? const []).map((e) => '$e')};

  static Future<void> _markUploaded(Iterable<String> names) async {
    final all = _uploaded..addAll(names);
    await _settings.put(uploadedKey, all.toList());
  }

  /// The server name for [bytes], or null when they aren't a JPEG or PNG.
  static String? nameFor(Uint8List bytes) {
    final ext = _isPng(bytes)
        ? 'png'
        : _isJpeg(bytes)
            ? 'jpg'
            : null;
    if (ext == null) return null;
    return '${sha256.convert(bytes)}.$ext';
  }

  /// The server name for the photo at [path]; null if there is none.
  static Future<String?> nameForFile(String? path) async {
    if (path == null) return null;
    try {
      final file = File(path);
      if (!file.existsSync()) return null;
      return nameFor(await file.readAsBytes());
    } catch (_) {
      return null;
    }
  }

  static bool _isPng(Uint8List b) =>
      b.length > 8 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47;

  static bool _isJpeg(Uint8List b) =>
      b.length > 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF;

  /// [product] with its photo named, for saving. Keeps the name when the
  /// photo didn't change since [before].
  static Future<Product> named(Product product, {Product? before}) async {
    final path = product.imagePath;
    if (path == null) {
      return product.photoId == null
          ? product
          : product.copyWith(clearImage: true);
    }
    if (product.photoId != null) return product;
    if (before != null && before.imagePath == path && before.photoId != null) {
      return product.copyWith(photoId: before.photoId);
    }
    final name = await nameForFile(path);
    return name == null ? product : product.copyWith(photoId: name);
  }

  /// Names photos taken before photos were synced, and queues their
  /// products so the server learns the name.
  static Future<void> nameOldPhotos() async {
    final box = HiveDatabase.productBox;
    for (final p in box.values.toList()) {
      if (p.imagePath == null || p.photoId != null) continue;
      final name = await nameForFile(p.imagePath);
      if (name == null) continue;
      final named = p.toEntity().copyWith(photoId: name);
      await box.put(p.id, ProductModel.fromEntity(named));
      await SyncService.record('products', p.id, productToSync(named));
    }
  }

  /// Sends photos the server doesn't have yet. Returns how many were sent.
  static Future<int> upload(
      http.Client client, String url, Map<String, String> headers) async {
    final done = _uploaded;
    final sent = <String>[];
    for (final p in HiveDatabase.productBox.values.toList()) {
      final name = p.photoId;
      final path = p.imagePath;
      if (name == null || path == null || done.contains(name)) continue;
      try {
        final file = File(path);
        if (!file.existsSync()) continue;
        final bytes = await file.readAsBytes();
        // The file changed since it was named: name it again first.
        if (nameFor(bytes) != name) continue;
        final response = await client
            .put(Uri.parse('$url/api/photos/$name'),
                headers: {
                  ...headers,
                  'Content-Type':
                      name.endsWith('.png') ? 'image/png' : 'image/jpeg',
                },
                body: bytes)
            .timeout(_timeout);
        if (response.statusCode == 401) break;
        // Accepted, or refused for good (too big, not a photo): either
        // way, don't send it again.
        if (response.statusCode == 200 ||
            (response.statusCode >= 400 && response.statusCode < 500)) {
          done.add(name);
          if (response.statusCode == 200) sent.add(name);
        }
      } catch (_) {
        // Offline or timed out: try again next sync.
      }
    }
    await _settings.put(uploadedKey, done.toList());
    return sent.length;
  }

  /// Fetches photos named on products but missing on this phone. Returns
  /// how many were saved.
  static Future<int> download(
      http.Client client, String url, Map<String, String> headers) async {
    final box = HiveDatabase.productBox;
    final missing = [
      for (final p in box.values)
        if (p.photoId != null &&
            (p.imagePath == null || !File(p.imagePath!).existsSync()))
          p,
    ];
    if (missing.isEmpty) return 0;

    final dir = await directory();
    await dir.create(recursive: true);
    final got = <String>[];
    final fetched = <String, String>{}; // name -> saved path
    for (final p in missing) {
      final name = p.photoId!;
      try {
        var path = fetched[name];
        if (path == null) {
          final response = await client
              .get(Uri.parse('$url/api/photos/$name'), headers: headers)
              .timeout(_timeout);
          if (response.statusCode == 401) break;
          if (response.statusCode != 200) continue;
          final bytes = response.bodyBytes;
          // Only keep what matches the name.
          if (nameFor(bytes) != name) continue;
          path = '${dir.path}/$name';
          await File(path).writeAsBytes(bytes, flush: true);
          fetched[name] = path;
          got.add(name);
        }
        // The product may have changed while downloading.
        final now = box.get(p.id);
        if (now == null || now.photoId != name) continue;
        await box.put(
            p.id,
            ProductModel.fromEntity(
                now.toEntity().copyWith(imagePath: path, photoId: name)));
      } catch (_) {
        // Try again next sync.
      }
    }
    await _markUploaded(got);
    return got.length;
  }
}
