import 'dart:io';

import 'package:hive_flutter/hive_flutter.dart';

import '../../features/expenses/data/models/expense_model.dart';
import '../../features/expenses/domain/entities/expense.dart';
import '../../features/product/data/models/product_model.dart';
import '../../features/product/domain/entities/food_label.dart';
import '../../features/product/domain/entities/product.dart';
import '../../features/sales/data/models/sale_item_model.dart';
import '../../features/sales/data/models/sale_transaction_model.dart';
import '../../features/sales/domain/entities/sale_charge.dart';
import '../../features/sales/domain/entities/sale_points.dart';
import '../../features/sales/domain/entities/sale_transaction.dart';
import '../../features/shop/data/models/shop_model.dart';
import '../../features/shop/data/repositories/shop_repository_impl.dart';
import '../../features/shop/domain/entities/shop.dart';
import '../data/hive_database.dart';

/// One kind of synced data: how it looks on the server and how it is
/// stored on this phone.
abstract class SyncCollection {
  const SyncCollection();

  /// Name used on the server (`table` of a sync operation).
  String get name;

  /// Every item stored on this phone, for the first upload to an account.
  Iterable<MapEntry<String, Map<String, dynamic>>> snapshot();

  /// Saves an item that came from the server; [data] null means deleted.
  Future<void> apply(String id, Map<String, dynamic>? data);
}

/// All synced data, in the order a first upload sends it.
class SyncCollections {
  static final List<SyncCollection> all = [
    const _ShopSync(),
    const SettingsListSync(),
    const _MapSync('staff', HiveDatabase.staffBoxName, 'u:'),
    const _ProductsSync(),
    const _MapSync('customers', HiveDatabase.customersBoxName, 'c:'),
    const _MapSync('suppliers', HiveDatabase.inventoryBoxName, 's:'),
    const _MapSync('stock_places', HiveDatabase.inventoryBoxName, 'l:'),
    const _MapSync('purchase_orders', HiveDatabase.inventoryBoxName, 'o:'),
    const _SalesSync(),
    const _MapSync('debt_payments', HiveDatabase.customersBoxName, 'p:'),
    const _ExpensesSync(),
    const _MapSync('stock_moves', HiveDatabase.inventoryBoxName, 'm:'),
    const _DayBookSync(),
    const _MapSync('workers', HiveDatabase.dayBookBoxName, 'w:'),
    const _MapSync('attendance', HiveDatabase.dayBookBoxName, 'd:'),
    const _MapSync('pay_adjustments', HiveDatabase.dayBookBoxName, 'y:'),
    const _MapSync('accounts', HiveDatabase.dayBookBoxName, 'b:'),
    const _MapSync('account_entries', HiveDatabase.dayBookBoxName, 'x:'),
    const _MapSync('loyalty', HiveDatabase.dayBookBoxName, 'l:'),
    const _MapSync('invoices', HiveDatabase.invoicesBoxName, 'i:'),
    const _MapSync('trash', HiveDatabase.safetyBoxName, 't:'),
    const _MapSync('activity', HiveDatabase.safetyBoxName, 'a:'),
  ];

  static SyncCollection? byName(String name) {
    for (final c in all) {
      if (c.name == name) return c;
    }
    return null;
  }

  /// The collection a key in a map-based Hive box belongs to
  /// (e.g. `c:<id>` in the customers box), with the item's id.
  static (String, String)? forBoxKey(String box, String key) {
    for (final c in all) {
      if (c is _MapSync && c.box == box && key.startsWith(c.prefix)) {
        return (c.name, key.substring(c.prefix.length));
      }
    }
    return null;
  }
}

Map<String, dynamic> _plain(Map map) => {
      for (final e in map.entries) '${e.key}': _plainValue(e.value),
    };

dynamic _plainValue(dynamic v) {
  if (v is Map) return _plain(v);
  if (v is List) return v.map(_plainValue).toList();
  return v;
}

double _num(dynamic v, [double fallback = 0]) =>
    v is num ? v.toDouble() : double.tryParse('$v') ?? fallback;

int? _int(dynamic v) => v is num ? v.toInt() : int.tryParse('$v');

String _str(dynamic v, [String fallback = '']) => v == null ? fallback : '$v';

bool _bool(dynamic v, bool fallback) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) return v == '1' || v.toLowerCase() == 'true';
  return fallback;
}

DateTime _time(dynamic v) => DateTime.tryParse('$v') ?? DateTime.now();

// ---------------------------------------------------------------- products

Map<String, dynamic> productToSync(Product p, {double? stockDelta}) => {
      'id': p.id,
      'name': p.name,
      'barcode': p.barcode,
      'price': p.price,
      'cost_price': p.costPrice,
      'stock': p.stock,
      'track_stock': p.trackStock,
      'unit': p.unit,
      'category': p.category,
      'reorder_level': p.reorderLevel,
      'wholesale_price': p.wholesalePrice,
      'mrp': p.mrp,
      'pack_name': p.packName,
      'pack_size': p.packSize,
      'pack_price': p.packPrice,
      'shelf': p.shelf,
      'description': p.description,
      'photo': p.photoId,
      'added_at': p.addedAt?.toIso8601String(),
      'food_label': p.foodLabel?.toMap(),
      if (stockDelta != null) 'stock_delta': stockDelta,
    };

/// Best effort: a leftover file is harmless.
void _deletePhoto(String? path) {
  if (path == null) return;
  try {
    final file = File(path);
    if (file.existsSync()) file.deleteSync();
  } catch (_) {}
}

class _ProductsSync extends SyncCollection {
  const _ProductsSync();

  @override
  String get name => 'products';

  Box<ProductModel> get _box => HiveDatabase.productBox;

  @override
  Iterable<MapEntry<String, Map<String, dynamic>>> snapshot() =>
      _box.values.map((p) => MapEntry(p.id, productToSync(p)));

  @override
  Future<void> apply(String id, Map<String, dynamic>? data) async {
    final local = _box.get(id);
    if (data == null) {
      _deletePhoto(local?.imagePath);
      return _box.delete(id);
    }
    // The photo file stays when the photo is the same; a new one is
    // downloaded after the pull (PhotoSync). Older servers don't send it.
    final photo = data.containsKey('photo')
        ? (_str(data['photo']).isEmpty ? null : _str(data['photo']))
        : local?.photoId;
    final samePhoto = local != null && photo == local.photoId;
    if (!samePhoto) _deletePhoto(local?.imagePath);
    await _box.put(
      id,
      ProductModel(
        id: id,
        name: _str(data['name']),
        barcode: _str(data['barcode']),
        price: _num(data['price']),
        stock: _num(data['stock']),
        trackStock: _bool(data['track_stock'], true),
        unit: _str(data['unit'], Product.defaultUnit),
        costPrice: _num(data['cost_price']),
        category: _str(data['category']),
        imagePath: samePhoto ? local.imagePath : null,
        photoId: photo,
        reorderLevel: data['reorder_level'] == null ? null : _num(data['reorder_level']),
        wholesalePrice: _num(data['wholesale_price']),
        mrp: _num(data['mrp']),
        packName: _str(data['pack_name']),
        packSize: _num(data['pack_size']),
        packPrice: _num(data['pack_price']),
        shelf: _str(data['shelf']),
        description: _str(data['description']),
        // Older servers don't send these.
        addedAt: DateTime.tryParse(_str(data['added_at'])) ?? local?.addedAt,
        foodLabel: data.containsKey('food_label')
            ? FoodLabel.fromMap(data['food_label'])
            : local?.foodLabel,
      ),
    );
  }
}

// ------------------------------------------------------------------- sales

Map<String, dynamic> saleToSync(SaleTransaction s) => {
      'id': s.id,
      'date_time': s.dateTime.toIso8601String(),
      'total_amount': s.totalAmount,
      'discount_amount': s.discountAmount,
      'charges': [for (final c in s.charges) c.toMap()],
      if (s.points != null) 'points': s.points!.toMap(),
      'payment_method': s.paymentMethod,
      'customer_id': s.customerId,
      'customer_name': s.customerName,
      'served_by_id': s.servedById,
      'served_by_name': s.servedByName,
      'return_of_id': s.returnOfId,
      'return_note': s.returnNote,
      'items': [
        for (final i in s.items)
          {
            'product_id': i.productId,
            'product_name': i.productName,
            'price': i.price,
            'quantity': i.quantity,
            'total': i.total,
            'cost_price': i.costPrice,
            'unit': i.unit,
            'per_unit': i.perUnit,
          },
      ],
    };

class _SalesSync extends SyncCollection {
  const _SalesSync();

  @override
  String get name => 'sales';

  Box<SaleTransactionModel> get _box => HiveDatabase.salesBox;

  @override
  Iterable<MapEntry<String, Map<String, dynamic>>> snapshot() =>
      _box.values.map((s) => MapEntry(s.id, saleToSync(s)));

  @override
  Future<void> apply(String id, Map<String, dynamic>? data) async {
    if (data == null) return _box.delete(id);
    final items = data['items'] is List ? data['items'] as List : const [];
    final customerId = data['customer_id'];
    final customerName = data['customer_name'];
    final servedById = data['served_by_id'];
    final servedByName = data['served_by_name'];
    final returnOfId = data['return_of_id'];
    final returnNote = data['return_note'];
    await _box.put(
      id,
      SaleTransactionModel(
        id: id,
        dateTime: _time(data['date_time']),
        itemModels: [
          for (final i in items.whereType<Map>())
            SaleItemModel(
              productId: _str(i['product_id']),
              productName: _str(i['product_name']),
              price: _num(i['price']),
              quantity: i['quantity'] == null ? 1 : _num(i['quantity']),
              total: _num(i['total']),
              costPrice: _num(i['cost_price']),
              unit: _str(i['unit']),
              perUnit: i['per_unit'] == null ? 1 : _num(i['per_unit']),
            ),
        ],
        totalAmount: _num(data['total_amount']),
        paymentMethod: _str(data['payment_method'], 'Cash'),
        discountAmount: _num(data['discount_amount']),
        customerId: customerId == null ? null : '$customerId',
        customerName: customerName == null ? null : '$customerName',
        servedById: servedById == null ? null : '$servedById',
        servedByName: servedByName == null ? null : '$servedByName',
        returnOfId: returnOfId == null ? null : '$returnOfId',
        returnNote: returnNote == null ? null : '$returnNote',
        chargeMaps: [
          for (final c in SaleCharge.listFrom(data['charges'])) c.toMap(),
        ],
        pointsMap: SalePoints.tryParse(data['points'])?.toMap(),
      ),
    );
  }
}

// ---------------------------------------------------------------- expenses

Map<String, dynamic> expenseToSync(Expense e) => {
      'id': e.id,
      'title': e.title,
      'description': e.description,
      'amount': e.amount,
      'date_time': e.dateTime.toIso8601String(),
      'category': e.category,
      'type': e.type,
      'frequency': e.frequency,
      'custom_period_days': e.customPeriodDays,
      'paid_by': e.paidBy,
      'from_drawer': e.fromDrawer,
      if (e.workerId != null) 'worker_id': e.workerId,
      if (e.payMonth != null) 'pay_month': e.payMonth,
      if (e.isAdvance) 'advance': true,
      if (e.accountId != null) 'account_id': e.accountId,
    };

class _ExpensesSync extends SyncCollection {
  const _ExpensesSync();

  @override
  String get name => 'expenses';

  Box<ExpenseModel> get _box => HiveDatabase.expensesBox;

  @override
  Iterable<MapEntry<String, Map<String, dynamic>>> snapshot() =>
      _box.values.map((e) => MapEntry(e.id, expenseToSync(e)));

  @override
  Future<void> apply(String id, Map<String, dynamic>? data) async {
    if (data == null) return _box.delete(id);
    await _box.put(
      id,
      ExpenseModel(
        id: id,
        title: _str(data['title']),
        description: _str(data['description']),
        amount: _num(data['amount']),
        dateTime: _time(data['date_time']),
        category: _str(data['category'], 'Other'),
        type: _str(data['type'], 'unplanned'),
        frequency: _str(data['frequency'], 'none'),
        customPeriodDays: _int(data['custom_period_days']),
        paidBy: _str(data['paid_by'], 'Cash'),
        fromDrawer: _bool(data['from_drawer'], false),
        // Receipt photos stay on the phone that took them.
        photoPath: _box.get(id)?.photoPath,
        workerId: data['worker_id'] as String?,
        payMonth: data['pay_month'] as String?,
        isAdvance: _bool(data['advance'], false),
        accountId: data['account_id'] as String?,
      ),
    );
  }
}

// -------------------------------------------------------------------- shop

/// The shop details are one item with this id.
const shopSyncId = 'main';

Map<String, dynamic> shopToSync(Shop s) => {
      'id': shopSyncId,
      'name': s.name,
      'address_line1': s.addressLine1,
      'address_line2': s.addressLine2,
      'phone_number': s.phoneNumber,
      'upi_id': s.upiId,
      'footer_text': s.footerText,
      'business_type': s.businessType,
      'payment_methods': s.paymentMethods,
      'lipa_numbers': s.lipaNumbers,
      'vat_registered': s.vatRegistered,
      'tin': s.tin,
      'vrn': s.vrn,
      'receipt_layout': s.receiptLayout,
      'receipt_hidden': s.receiptHidden,
    };

class _ShopSync extends SyncCollection {
  const _ShopSync();

  @override
  String get name => 'shop';

  Box<ShopModel> get _box => HiveDatabase.shopBox;

  @override
  Iterable<MapEntry<String, Map<String, dynamic>>> snapshot() sync* {
    final shop = _box.get(ShopRepositoryImpl.shopKey);
    if (shop != null) yield MapEntry(shopSyncId, shopToSync(shop));
  }

  @override
  Future<void> apply(String id, Map<String, dynamic>? data) async {
    if (id != shopSyncId || data == null) return;
    final methods = data['payment_methods'];
    final lipa = data['lipa_numbers'];
    final hidden = data['receipt_hidden'];
    // Phones with an older app don't send the receipt look: keep ours.
    final local = _box.get(ShopRepositoryImpl.shopKey);
    await _box.put(
      ShopRepositoryImpl.shopKey,
      ShopModel.fromEntity(Shop(
        name: _str(data['name']),
        addressLine1: _str(data['address_line1']),
        addressLine2: _str(data['address_line2']),
        phoneNumber: _str(data['phone_number']),
        upiId: _str(data['upi_id']),
        footerText: _str(data['footer_text']),
        businessType: _str(data['business_type']),
        paymentMethods:
            methods is List ? methods.map((e) => '$e').toList() : null,
        lipaNumbers: lipa is Map
            ? {for (final e in lipa.entries) '${e.key}': '${e.value}'}
            : const {},
        vatRegistered: _bool(data['vat_registered'], false),
        tin: _str(data['tin']),
        vrn: _str(data['vrn']),
        receiptLayout: data.containsKey('receipt_layout')
            ? _str(data['receipt_layout'])
            : local?.receiptLayout ?? '',
        receiptHidden: hidden is List
            ? [for (final h in hidden) '$h']
            : local?.receiptHidden ?? const [],
      )),
    );
  }
}

// ---------------------------------------------- map-based boxes (prefixed)

/// Items already stored as maps under `<prefix><id>` keys: customers,
/// credit payments, suppliers, stock moves, staff and invoices.
class _MapSync extends SyncCollection {
  @override
  final String name;
  final String box;
  final String prefix;

  const _MapSync(this.name, this.box, this.prefix);

  Box get _box => Hive.box(box);

  @override
  Iterable<MapEntry<String, Map<String, dynamic>>> snapshot() sync* {
    if (!Hive.isBoxOpen(box)) return;
    for (final key in _box.keys) {
      final value = _box.get(key);
      if (key is String && key.startsWith(prefix) && value is Map) {
        yield MapEntry(key.substring(prefix.length), _plain(value));
      }
    }
  }

  @override
  Future<void> apply(String id, Map<String, dynamic>? data) async {
    if (data == null) return _box.delete('$prefix$id');
    await _box.put('$prefix$id', data);
  }
}

// ---------------------------------------------------------------- day book

class _DayBookSync extends SyncCollection {
  const _DayBookSync();

  @override
  String get name => 'day_book';

  Box get _box => Hive.box(HiveDatabase.dayBookBoxName);

  /// Days are kept under their date; other records in the box have a
  /// prefix and are collections of their own.
  static final _day = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  @override
  Iterable<MapEntry<String, Map<String, dynamic>>> snapshot() sync* {
    for (final key in _box.keys) {
      final value = _box.get(key);
      if (key is String && _day.hasMatch(key) && value is Map) {
        yield MapEntry(key, {..._plain(value), 'id': key});
      }
    }
  }

  @override
  Future<void> apply(String id, Map<String, dynamic>? data) async {
    if (data == null) return _box.delete(id);
    await _box.put(id, Map<String, dynamic>.of(data)..remove('id'));
  }
}

// ----------------------------------------------------------- settings lists

/// The shop's own lists kept in settings (product categories, units,
/// expense types). Phones add to them, so lists are merged, never replaced.
class SettingsListSync extends SyncCollection {
  static const keys = ['product_categories', 'custom_units', 'expense_types'];

  const SettingsListSync();

  @override
  String get name => 'settings';

  Box get _box => HiveDatabase.settingsBox;

  static List<String> _list(dynamic v) =>
      v is List ? v.map((e) => '$e').toList() : <String>[];

  static Map<String, dynamic> toSync(String key, List<String> values) =>
      {'id': key, 'values': values};

  @override
  Iterable<MapEntry<String, Map<String, dynamic>>> snapshot() sync* {
    for (final key in keys) {
      final values = _list(_box.get(key));
      if (values.isNotEmpty) yield MapEntry(key, toSync(key, values));
    }
  }

  /// Returns the merged list when it holds more than the server's, so the
  /// caller can send it back.
  Future<List<String>?> merge(String id, Map<String, dynamic>? data) async {
    if (!keys.contains(id) || data == null) return null;
    final server = _list(data['values']);
    final merged = [...server];
    final seen = {for (final v in server) v.toLowerCase()};
    for (final v in _list(_box.get(id))) {
      if (seen.add(v.toLowerCase())) merged.add(v);
    }
    await _box.put(id, merged);
    return merged.length > server.length ? merged : null;
  }

  @override
  Future<void> apply(String id, Map<String, dynamic>? data) => merge(id, data);
}
