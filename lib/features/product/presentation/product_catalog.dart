import 'dart:io';

import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';

import '../../../core/data/hive_database.dart';
import '../../../core/services/sync_service.dart';
import '../../../core/sync/sync_collections.dart';
import '../domain/entities/product.dart';
import 'photo_tools.dart';
import '../../../core/l10n/l10n.dart';

/// A way of selling: by the piece, by weight, by volume, by the box...
class ProductUnit {
  final String name;

  /// Short form shown as a tag, e.g. "kg" or "12".
  final String? tag;
  final IconData icon;

  const ProductUnit(this.name, {this.tag, this.icon = Icons.tag_rounded});
}

const _weight = Icons.scale_outlined;
const _liquid = Icons.water_drop_outlined;
const _pack = Icons.inventory_2_outlined;
const _length = Icons.straighten_rounded;

/// Units offered in the "Sold by" picker, most common first.
const builtInUnits = [
  ProductUnit('Piece', tag: 'pc'),
  ProductUnit('Kg', icon: _weight),
  ProductUnit('Gram', tag: 'g', icon: _weight),
  ProductUnit('Litre', tag: 'L', icon: _liquid),
  ProductUnit('ml', icon: _liquid),
  ProductUnit('Dozen', tag: '12'),
  ProductUnit('Pack', icon: _pack),
  ProductUnit('Packet', icon: _pack),
  ProductUnit('Box', icon: _pack),
  ProductUnit('Carton', icon: _pack),
  ProductUnit('Bottle', icon: _liquid),
  ProductUnit('Can', icon: _pack),
  ProductUnit('Tin', icon: _pack),
  ProductUnit('Bag', icon: Icons.shopping_bag_outlined),
  ProductUnit('Sack', tag: 'gunia', icon: Icons.shopping_bag_outlined),
  ProductUnit('Bundle', icon: _pack),
  ProductUnit('Tray', icon: _pack),
  ProductUnit('Roll', icon: _pack),
  ProductUnit('Metre', tag: 'm', icon: _length),
  ProductUnit('Hour', tag: 'hr', icon: Icons.schedule_rounded),
  ProductUnit('Service', icon: Icons.handyman_outlined),
];

/// Shop-specific units and categories, kept in the settings box. Every
/// method is a no-op when the box isn't open (e.g. in widget tests).
class ProductCatalogPrefs {
  static const _unitsKey = 'custom_units';
  static const _categoriesKey = 'product_categories';

  static Box? get _box => Hive.isBoxOpen(HiveDatabase.settingsBoxName)
      ? HiveDatabase.settingsBox
      : null;

  static List<String> _list(String key) =>
      (_box?.get(key) as List?)?.map((e) => '$e').toList() ?? <String>[];

  static Future<void> _add(String key, String value) async {
    final box = _box;
    final v = value.trim();
    if (box == null || v.isEmpty) return;
    final list = _list(key);
    if (list.any((e) => e.toLowerCase() == v.toLowerCase())) return;
    final values = [...list, v];
    await box.put(key, values);
    await SyncService.record('settings', key, SettingsListSync.toSync(key, values));
  }

  /// Built-in units, then the shop's own, then any unit already used by a
  /// product (e.g. one that came from another device).
  static List<ProductUnit> units(Iterable<Product> products) {
    final names = {for (final u in builtInUnits) u.name.toLowerCase()};
    final extra = <ProductUnit>[];
    for (final name in [..._list(_unitsKey), ...products.map((p) => p.unit)]) {
      if (name.trim().isEmpty || !names.add(name.toLowerCase())) continue;
      extra.add(ProductUnit(name, icon: Icons.label_outline_rounded));
    }
    return [...builtInUnits, ...extra];
  }

  static Future<void> addUnit(String name) => _add(_unitsKey, name);

  /// Saved categories plus those used by products, sorted by name.
  static List<String> categories(Iterable<Product> products) {
    final seen = <String>{};
    final result = <String>[];
    for (final c in [
      ..._list(_categoriesKey),
      ...products.map((p) => p.category)
    ]) {
      final v = c.trim();
      if (v.isNotEmpty && seen.add(v.toLowerCase())) result.add(v);
    }
    return result..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  static Future<void> addCategory(String name) => _add(_categoriesKey, name);

  static const _viewKey = 'products_grid_view';

  /// Whether the Products tab shows a grid (true) or a list.
  static bool get gridView => _box?.get(_viewKey) == true;

  static Future<void> setGridView(bool grid) async => _box?.put(_viewKey, grid);
}

/// Product photos, copied into the app's own folder so they survive the
/// original being deleted from the gallery.
class ProductPhotos {
  /// Returns the saved file's path, or null when cancelled. Throws a
  /// [ProductPhotoException] with a message for the cashier on failure.
  static Future<String?> Function(ImageSource source) pick = _pick;

  @visibleForTesting
  static void resetPick() => pick = _pick;

  static Future<String?> _pick(ImageSource source) async {
    if (source == ImageSource.camera) {
      // The app declares the camera permission (for scanning), so Android
      // requires it to be granted before taking a photo too.
      final status = await Permission.camera.request();
      if (!status.isGranted) {
        throw ProductPhotoException(
            tr('Camera permission is needed to take a photo.'));
      }
    }
    final XFile? picked;
    try {
      picked = await ImagePicker().pickImage(
        source: source,
        // Big enough to crop into; the crop screen makes it smaller.
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 90,
      );
    } catch (e) {
      throw ProductPhotoException(tr('Could not open the photo: {e}', {'e': e}));
    }
    if (picked == null) return null;

    final String? cropped;
    try {
      cropped = await PhotoTools.crop(picked.path);
    } catch (e) {
      throw ProductPhotoException(tr('Could not crop the photo: {e}', {'e': e}));
    }
    if (cropped == null) return null;

    final docs = await HiveDatabase.businessDirectory();
    final dir = Directory('${docs.path}/product_photos');
    await dir.create(recursive: true);
    final path = '${dir.path}/${const Uuid().v4()}.jpg';
    await File(cropped).copy(path);
    return path;
  }

  /// Best effort: a leftover file is harmless.
  static Future<void> delete(String? path) async {
    if (path == null) return;
    try {
      // Small files: done at once, so nothing is left half-way.
      final file = File(path);
      if (file.existsSync()) file.deleteSync();
    } catch (_) {}
  }
}

class ProductPhotoException implements Exception {
  final String message;

  const ProductPhotoException(this.message);

  @override
  String toString() => message;
}
