import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/data/app_files.dart';
import '../../core/utils/on_web.dart';
import '../../core/data/hive_database.dart';
import '../../core/l10n/l10n.dart';
import '../../core/utils/money.dart';
import '../../core/utils/qty.dart';
import '../product/domain/entities/product.dart';
import '../shop/domain/entities/shop.dart';

enum CataloguePrices { retail, wholesale, none }

/// What a catalogue shows. The last choices are remembered on this phone.
class CatalogueOptions extends Equatable {
  static const _key = 'catalogue_options';

  final CataloguePrices prices;
  final bool photos;

  /// Leaves out products that have run out.
  final bool hideOut;

  /// Written under the shop's name ("Free delivery in Kariakoo").
  final String note;

  const CatalogueOptions({
    this.prices = CataloguePrices.retail,
    this.photos = true,
    this.hideOut = true,
    this.note = '',
  });

  static Box? get _box => HiveDatabase.isOpen(HiveDatabase.settingsBoxName)
      ? HiveDatabase.settingsBox
      : null;

  factory CatalogueOptions.load() {
    final map = _box?.get(_key);
    if (map is! Map) return const CatalogueOptions();
    return CatalogueOptions(
      prices: CataloguePrices.values
              .where((p) => p.name == map['prices'])
              .firstOrNull ??
          CataloguePrices.retail,
      photos: map['photos'] != false,
      hideOut: map['hide_out'] != false,
      note: '${map['note'] ?? ''}',
    );
  }

  Future<void> save() async => _box?.put(_key, {
        'prices': prices.name,
        'photos': photos,
        'hide_out': hideOut,
        'note': note,
      });

  CatalogueOptions copyWith({
    CataloguePrices? prices,
    bool? photos,
    bool? hideOut,
    String? note,
  }) =>
      CatalogueOptions(
        prices: prices ?? this.prices,
        photos: photos ?? this.photos,
        hideOut: hideOut ?? this.hideOut,
        note: note ?? this.note,
      );

  @override
  List<Object?> get props => [prices, photos, hideOut, note];
}

/// Products under one heading; [name] is empty for those without a
/// category.
typedef CatalogueGroup = ({String name, List<Product> products});

abstract final class Catalogue {
  /// "TZS 3,500", "TZS 3,500 / Kg"; null when prices are left out or the
  /// product has none.
  static String? price(Product p, CataloguePrices prices) {
    if (prices == CataloguePrices.none) return null;
    final price = p.unitPrice(wholesale: prices == CataloguePrices.wholesale);
    if (price <= 0) return null;
    return p.unit == Product.defaultUnit
        ? formatTzs(price)
        : '${formatTzs(price)} / ${unitLabel(p.unit)}';
  }

  /// "Box of 12: TZS 40,000" for products also sold by the pack.
  static String? packPrice(Product p, CataloguePrices prices) {
    if (prices == CataloguePrices.none || !p.hasPack) return null;
    final price =
        p.packPriceFor(wholesale: prices == CataloguePrices.wholesale);
    if (price <= 0) return null;
    return tr('{pack} of {size}: {price}', {
      'pack': unitLabel(p.packName),
      'size': plainQty(p.packSize),
      'price': formatTzs(price),
    });
  }

  /// [products] by category, in alphabetical order; the ones without a
  /// category come last.
  static List<CatalogueGroup> groups(List<Product> products) {
    final by = <String, List<Product>>{};
    for (final p in products) {
      (by[p.category.trim()] ??= []).add(p);
    }
    final names = by.keys.toList()
      ..sort((a, b) {
        if (a.isEmpty || b.isEmpty) return a.isEmpty ? 1 : -1;
        return trData(a).toLowerCase().compareTo(trData(b).toLowerCase());
      });
    return [
      for (final n in names)
        (
          name: n,
          products: by[n]!
            ..sort(
                (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
        ),
    ];
  }

  static String heading(CatalogueGroup group, List<CatalogueGroup> all) =>
      group.name.isNotEmpty
          ? trData(group.name)
          : all.length == 1
              ? ''
              : tr('Other products');

  /// The price list as a message; *stars* are bold on WhatsApp.
  static String message(
      List<Product> products, Shop shop, CatalogueOptions options) {
    final groups = Catalogue.groups(products);
    final shopName = shop.name.trim();
    final out = StringBuffer();
    out.writeln('*${shopName.isEmpty ? tr('Price list') : shopName}*');
    if (options.note.trim().isNotEmpty) out.writeln(options.note.trim());
    for (final g in groups) {
      out.writeln();
      final name = heading(g, groups);
      if (name.isNotEmpty) out.writeln('*$name*');
      for (final p in g.products) {
        out.writeln('• ${[
          p.name,
          price(p, options.prices),
          packPrice(p, options.prices),
          if (p.isOutOfStock) tr('Out of stock'),
        ].nonNulls.join(' – ')}');
      }
    }
    final contact = _contact(shop);
    if (contact.isNotEmpty) out.write('\n$contact');
    return out.toString().trim();
  }

  static String _contact(Shop shop) => [
        if (shop.phoneNumber.trim().isNotEmpty)
          tr('Order on {phone}', {'phone': shop.phoneNumber.trim()}),
        [shop.addressLine1, shop.addressLine2]
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .join(', '),
      ].where((l) => l.isNotEmpty).join('\n');

  /// One product as a message, to go with its photo.
  static String productMessage(Product p, Shop shop) => [
        '*${p.name}*',
        price(p, CataloguePrices.retail),
        packPrice(p, CataloguePrices.retail),
        if (p.description.trim().isNotEmpty) p.description.trim(),
        if (p.isOutOfStock) tr('Out of stock'),
        '',
        if (shop.name.trim().isNotEmpty) shop.name.trim(),
        _contact(shop),
      ].nonNulls.join('\n').trim();
}

/// Opens the phone's share sheet. Tests replace the functions.
abstract final class CatalogueShare {
  @visibleForTesting
  static Future<void> Function(String text, String? photo) message = _message;

  @visibleForTesting
  static Future<void> Function(Uint8List bytes, String name) pdf = _pdf;

  /// Puts the price list on the clipboard (computer).
  @visibleForTesting
  static Future<void> Function(String text) copy = _copy;

  @visibleForTesting
  static void reset() {
    message = _message;
    pdf = _pdf;
    copy = _copy;
  }

  static Future<void> _copy(String text) =>
      Clipboard.setData(ClipboardData(text: text));

  static Future<void> _message(String text, String? photo) async {
    photo == null
        ? await Share.share(text)
        : await Share.shareXFiles([
            onWeb
                ? XFile.fromData(await AppFiles.read(photo),
                    name: photo.split('/').last,
                    mimeType:
                        photo.endsWith('.png') ? 'image/png' : 'image/jpeg')
                : XFile(photo),
          ], text: text);
  }

  static Future<void> _pdf(Uint8List bytes, String name) =>
      Printing.sharePdf(bytes: bytes, filename: name);

  static Future<void> text(
          List<Product> products, Shop shop, CatalogueOptions options) =>
      message(Catalogue.message(products, shop, options), null);

  static Future<void> copyText(
          List<Product> products, Shop shop, CatalogueOptions options) =>
      copy(Catalogue.message(products, shop, options));

  static Future<void> file(Uint8List bytes, Shop shop) {
    final name = shop.name
        .trim()
        .replaceAll(RegExp(r'[^\w]+', unicode: true), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return pdf(bytes, '${name.isEmpty ? 'Catalogue' : name}.pdf');
  }

  static Future<void> product(Product p, Shop shop) async {
    final path = p.imagePath;
    final photo = path != null && path.isNotEmpty && AppFiles.exists(path)
        ? path
        : null;
    await message(Catalogue.productMessage(p, shop), photo);
  }
}
