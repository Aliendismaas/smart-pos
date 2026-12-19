import '../../../core/utils/qty.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:fpdart/fpdart.dart';

import '../../../core/error/failure.dart';
import '../../end_of_day/data/day_book.dart';
import '../../product/domain/entities/product.dart';
import '../../product/domain/repositories/product_repository.dart';
import '../data/inventory_store.dart';
import '../domain/expiry.dart';
import '../domain/product_import.dart';
import '../domain/purchase_order.dart';
import '../domain/stock_move.dart';
import '../domain/stock_places.dart';
import '../../safety/activity_log.dart';
import '../../safety/recycle_bin.dart';
import '../../../core/l10n/l10n.dart';

/// One product on a delivery.
class ReceiveLine extends Equatable {
  final Product product;

  /// In product units; can be a decimal.
  final double quantity;

  /// Cost of one unit on this delivery; 0 keeps the product's cost.
  final double unitCost;

  /// The date printed on these units, if any.
  final DateTime? expiry;
  final String batchNo;

  const ReceiveLine(this.product, this.quantity, this.unitCost,
      {this.expiry, this.batchNo = ''});

  double get total => quantity * unitCost;

  @override
  List<Object?> get props => [product, quantity, unitCost, expiry, batchNo];
}

class InventoryException implements Exception {
  final String message;

  const InventoryException(this.message);

  @override
  String toString() => message;
}

class InventoryState extends Equatable {
  /// Newest first.
  final List<StockMove> moves;

  /// By name.
  final List<Supplier> suppliers;

  /// Besides the shop, by name.
  final List<StockPlace> places;

  /// Newest first.
  final List<PurchaseOrder> orders;

  const InventoryState({
    this.moves = const [],
    this.suppliers = const [],
    this.places = const [],
    this.orders = const [],
  });

  PlacesBook get book => PlacesBook.of(places, moves);

  OrderProgress progress(PurchaseOrder order) => OrderProgress.of(order, moves);

  @override
  List<Object?> get props => [moves, suppliers, places, orders];
}

/// Changes stock other than by selling: deliveries, counts and write-offs,
/// each kept as a [StockMove] for the stock history.
class InventoryCubit extends Cubit<InventoryState> {
  final ProductRepository _products;
  final InventoryStore _store;
  final DayBookStore _dayBook;

  InventoryCubit({
    required ProductRepository products,
    InventoryStore? store,
    DayBookStore? dayBook,
  })  : _products = products,
        _store = store ?? InventoryStore(),
        _dayBook = dayBook ?? DayBookStore(),
        super(const InventoryState()) {
    load();
  }

  void load() {
    final moves = _store.moves()..sort((a, b) => b.time.compareTo(a.time));
    final suppliers = _store.suppliers()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final places = _store.places()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final orders = _store.orders()..sort((a, b) => b.date.compareTo(a.date));
    emit(InventoryState(
        moves: moves, suppliers: suppliers, places: places, orders: orders));
  }

  Future<void> _ok(Future<Either<Failure, void>> call) async {
    final result = await call;
    result.fold((f) => throw InventoryException(f.message), (_) {});
  }

  /// The stored products by id, so changes start from the latest stock.
  Future<Map<String, Product>> _fresh() async {
    final result = await _products.getProducts();
    return result.fold(
      (f) => throw InventoryException(f.message),
      (list) => {for (final p in list) p.id: p},
    );
  }

  Future<Supplier> addSupplier(String name, {String phone = ''}) async {
    final supplier = Supplier.create(name, phone: phone);
    await _store.saveSupplier(supplier);
    load();
    return supplier;
  }

  Future<void> saveSupplier(Supplier supplier) async {
    await _store.saveSupplier(supplier);
    load();
  }

  /// Adds a delivery to stock. A new cost per unit updates the product's
  /// cost price. When [paidFromDrawer], the total is taken out of that
  /// day's cash drawer.
  Future<void> receive({
    required List<ReceiveLine> lines,
    Supplier? supplier,
    bool paidFromDrawer = false,
    String note = '',
    StockPlace? place,
    String? orderId,
    DateTime? time,
  }) async {
    final at = time ?? DateTime.now();
    final fresh = await _fresh();
    var total = 0.0;
    for (final line in lines) {
      if (line.quantity <= 0) continue;
      final p = fresh[line.product.id] ?? line.product;
      final cost = line.unitCost > 0 ? line.unitCost : p.costPrice;
      total += line.quantity * cost;
      if (!p.trackStock) {
        // Receiving stock starts counting it.
        await _ok(_products.updateProduct(p.copyWith(
            trackStock: true, stock: line.quantity, costPrice: cost)));
      } else {
        if (cost != p.costPrice) {
          await _ok(_products.updateProduct(p.copyWith(costPrice: cost)));
        }
        await _ok(_products.adjustStock(p.id, line.quantity));
      }
      // The same product can be on the delivery again with another date.
      fresh[p.id] = p.copyWith(
        trackStock: true,
        stock: roundQty((p.trackStock ? p.stock : 0) + line.quantity),
        costPrice: cost,
      );
      await _store.saveMove(StockMove.create(
        productId: p.id,
        productName: p.name,
        kind: StockMoveKind.received,
        quantity: line.quantity,
        unitCost: cost,
        note: note,
        supplierId: supplier?.id,
        supplierName: supplier?.name,
        expiry: line.expiry,
        batchNo: line.batchNo,
        placeId: place?.id,
        placeName: place?.name,
        orderId: orderId,
        time: at,
      ));
    }
    final received = lines.where((l) => l.quantity > 0).toList();
    if (received.isNotEmpty) {
      await ActivityLog.add(
        ActivityKind.stockReceived,
        subject: supplier?.name ?? '',
        amount: total,
        note: _names([
          for (final l in received)
            '${qtyWithUnit(l.quantity, l.product.unit)} ${l.product.name}',
        ]),
      );
    }
    if (paidFromDrawer && total > 0) {
      final record = _dayBook.load(at);
      await _dayBook.save(record.copyWith(moves: [
        ...record.moves,
        CashMove.create(
          isIn: false,
          amount: total,
          reason:
              supplier == null ? tr('Stock bought') : tr('Stock from {name}', {'name': supplier.name}),
          time: at,
        ),
      ]));
    }
    load();
  }

  /// Sets each product in [counted] (id → units in [place], or in the shop)
  /// to what was counted. Returns how many products changed.
  Future<int> count(Map<String, double> counted,
      {StockPlace? place, DateTime? time}) async {
    final book = state.book;
    final at = time ?? DateTime.now();
    final fresh = await _fresh();
    var changed = 0;
    final names = <String>[];
    for (final entry in counted.entries) {
      final p = fresh[entry.key];
      if (p == null) continue;
      final target = entry.value < 0 ? 0.0 : roundQty(entry.value);
      final current = p.trackStock ? book.quantity(p, place?.id) : 0.0;
      final change = p.trackStock
          ? book.countChange(p, place?.id, target)
          : roundQty(target);
      // Sold in the shop without writing down that they were brought over.
      final brought = place == null || !p.trackStock
          ? 0.0
          : roundQty(change - (target - current));
      if (p.trackStock && change == 0 && brought <= 0) continue;
      if (brought > 0) {
        await _store.saveMove(StockMove.create(
          productId: p.id,
          productName: p.name,
          kind: StockMoveKind.moved,
          quantity: 0,
          movedQuantity: brought,
          unitCost: p.costPrice,
          placeId: place!.id,
          placeName: place.name,
          time: at,
        ));
        if (change == 0) {
          changed++;
          continue;
        }
      }
      if (p.trackStock) {
        await _ok(_products.adjustStock(p.id, change));
      } else {
        await _ok(_products
            .updateProduct(p.copyWith(trackStock: true, stock: target)));
      }
      await _store.saveMove(StockMove.create(
        productId: p.id,
        productName: p.name,
        kind: StockMoveKind.counted,
        quantity: change,
        unitCost: p.costPrice,
        placeId: place?.id,
        placeName: place?.name,
        time: at,
      ));
      changed++;
      names.add('${p.name} ${plainQty(current)} → ${plainQty(target)}');
    }
    if (changed > 0) {
      await ActivityLog.add(ActivityKind.stockCounted, note: _names(names));
    }
    load();
    return changed;
  }

  /// Puts an expiry date on [quantity] units that are already in stock
  /// without one.
  Future<void> addExpiry({
    required Product product,
    required double quantity,
    required DateTime expiry,
    String batchNo = '',
    DateTime? time,
  }) async {
    await _store.saveMove(StockMove.create(
      productId: product.id,
      productName: product.name,
      kind: StockMoveKind.dated,
      quantity: 0,
      datedQuantity: quantity,
      expiry: expiry,
      batchNo: batchNo,
      time: time,
    ));
    load();
  }

  /// Corrects the date or number of [batch]; without an [expiry] its units
  /// go back to having no date.
  Future<void> changeBatch({
    required Product product,
    required StockBatch batch,
    DateTime? expiry,
    String batchNo = '',
  }) async {
    for (final m in _store.moves()) {
      if (m.productId == product.id && m.batch == batch.key) {
        await _store.saveMove(m.withBatch(expiry, batchNo));
      }
    }
    load();
  }

  /// Removes stock that can't be sold. [kind] must be a write-off kind;
  /// [batch] says which units when they have an expiry date.
  Future<StockMove> writeOff({
    required Product product,
    required double quantity,
    required StockMoveKind kind,
    StockBatch? batch,
    StockPlace? place,
    String note = '',
    DateTime? time,
  }) async {
    assert(kind.isWriteOff);
    final fresh = await _fresh();
    final p = fresh[product.id] ?? product;
    if (p.trackStock) await _ok(_products.adjustStock(p.id, -quantity));
    final move = StockMove.create(
      productId: p.id,
      productName: p.name,
      kind: kind,
      quantity: -quantity,
      unitCost: p.costPrice,
      note: note,
      expiry: batch?.expiry,
      batchNo: batch?.batchNo ?? '',
      placeId: place?.id,
      placeName: place?.name,
      time: time,
    );
    await _store.saveMove(move);
    await ActivityLog.add(
      ActivityKind.stockWrittenOff,
      subject: p.name,
      amount: move.value,
      changes: [
        (field: 'Quantity', from: null, to: quantity),
        (field: 'Reason', from: null, to: kind.name),
      ],
      note: move.note,
    );
    load();
    return move;
  }

  // -------------------------------------------------------------- places

  Future<StockPlace> addPlace(String name) async {
    final place = StockPlace.create(name);
    await _store.savePlace(place);
    load();
    return place;
  }

  Future<void> renamePlace(StockPlace place, String name) async {
    await _store.savePlace(StockPlace(id: place.id, name: name.trim()));
    load();
  }

  /// [place] must be empty.
  Future<void> deletePlace(StockPlace place) async {
    await _store.deletePlace(place);
    load();
  }

  /// Takes units (product → how many) from one place to another; null is
  /// the shop. Moves at most what is there. Returns how many products went.
  Future<int> moveStock(
    Map<Product, double> units, {
    required StockPlace? from,
    required StockPlace? to,
    String note = '',
    DateTime? time,
  }) async {
    assert(from?.id != to?.id);
    final at = time ?? DateTime.now();
    final fresh = await _fresh();
    final book = state.book;
    final names = <String>[];
    for (final MapEntry(key: product, value: wanted) in units.entries) {
      final p = fresh[product.id];
      if (p == null || !p.trackStock) continue;
      final there = book.quantity(p, from?.id);
      final q = roundQty(wanted > there ? there : wanted);
      if (q <= 0) continue;
      await _store.saveMove(StockMove.create(
        productId: p.id,
        productName: p.name,
        kind: StockMoveKind.moved,
        quantity: 0,
        movedQuantity: q,
        unitCost: p.costPrice,
        placeId: from?.id,
        placeName: from?.name,
        toPlaceId: to?.id,
        toPlaceName: to?.name,
        note: note,
        time: at,
      ));
      names.add('${qtyWithUnit(q, p.unit)} ${p.name}');
    }
    if (names.isNotEmpty) {
      await ActivityLog.add(
        ActivityKind.stockMoved,
        subject: '${StockPlace.label(from?.name)} → '
            '${StockPlace.label(to?.name)}',
        note: _names(names),
      );
    }
    load();
    return names.length;
  }

  // -------------------------------------------------------------- import

  /// Saves the new and changed products of an import. [onProgress] gets
  /// how many are done.
  Future<ImportResult> importProducts(List<ImportRow> rows,
      {void Function(int done)? onProgress, DateTime? time}) async {
    final at = time ?? DateTime.now();
    final added = <Product>[];
    final updated = <({Product before, Product after})>[];
    try {
      await ActivityLog.quietly(() async {
        final fresh = await _fresh();
        for (final row in rows) {
          final product = row.product;
          if (product == null) continue;
          if (row.action == ImportAction.add) {
            await _ok(_products.addProduct(product));
            added.add(product);
          } else if (row.action == ImportAction.update) {
            final now = fresh[product.id];
            // Deleted or sold since the file was opened.
            if (now == null) continue;
            final setStock = product.stock != row.before!.stock ||
                product.trackStock != row.before!.trackStock;
            final after = setStock
                ? product
                : product.copyWith(
                    stock: now.stock, trackStock: now.trackStock);
            await _replace(now, after, at);
            updated.add((before: now, after: after));
          }
          onProgress?.call(added.length + updated.length);
        }
      });
    } finally {
      // Also after a problem halfway; importing the file again goes on
      // from there.
      if (added.isNotEmpty || updated.isNotEmpty) {
        await ActivityLog.add(ActivityKind.productsImported, changes: [
          (field: 'New', from: null, to: added.length),
          (field: 'Changed', from: null, to: updated.length),
        ]);
      }
      load();
    }
    return ImportResult(added, updated);
  }

  /// Puts everything back as it was before [result], keeping what was sold
  /// since.
  Future<void> undoImport(ImportResult result, {DateTime? time}) async {
    final at = time ?? DateTime.now();
    RecycleBin.paused = true;
    try {
      await ActivityLog.quietly(() async {
        for (final p in result.added) {
          await _ok(_products.deleteProduct(p.id));
        }
        final fresh = await _fresh();
        for (final (:before, :after) in result.updated) {
          final now = fresh[before.id];
          if (now == null) continue;
          final stock = roundQty(now.stock - (after.stock - before.stock));
          await _replace(
              now, before.copyWith(stock: stock < 0 ? 0 : stock), at);
        }
      });
    } finally {
      RecycleBin.paused = false;
      await ActivityLog.add(ActivityKind.importUndone, changes: [
        (field: 'New', from: null, to: result.added.length),
        (field: 'Changed', from: null, to: result.updated.length),
      ]);
      load();
    }
  }

  /// Saves [after] over [now], with a line in the stock history when the
  /// stock changes.
  Future<void> _replace(Product now, Product after, DateTime at) async {
    await _ok(_products.updateProduct(after));
    final change =
        roundQty(after.stock - (now.trackStock ? now.stock : 0));
    if (!after.trackStock || change == 0) return;
    await _store.saveMove(StockMove.create(
      productId: after.id,
      productName: after.name,
      kind: StockMoveKind.counted,
      quantity: change,
      unitCost: after.costPrice,
      note: tr('Import'),
      time: at,
    ));
  }

  // ----------------------------------------------------- purchase orders

  String get nextOrderNumber => PurchaseOrder.nextNumber(_store.orders());

  Future<void> saveOrder(PurchaseOrder order) async {
    final isNew = !state.orders.any((o) => o.id == order.id);
    await _store.saveOrder(order);
    if (isNew) {
      await ActivityLog.add(
        ActivityKind.orderMade,
        subject: [order.number, order.supplierName]
            .where((s) => s.isNotEmpty)
            .join(' · '),
        amount: order.total > 0 ? order.total : null,
      );
    }
    load();
  }

  /// Nothing more is coming on this order.
  Future<void> closeOrder(PurchaseOrder order) =>
      saveOrder(order.copyWith(state: 'closed'));

  Future<void> reopenOrder(PurchaseOrder order) =>
      saveOrder(order.copyWith(state: 'open'));

  Future<void> cancelOrder(PurchaseOrder order) async {
    await saveOrder(order.copyWith(state: 'cancelled'));
    await ActivityLog.add(ActivityKind.orderCancelled,
        subject: [order.number, order.supplierName]
            .where((s) => s.isNotEmpty)
            .join(' · '));
  }

  Future<void> deleteOrder(PurchaseOrder order) async {
    await _store.deleteOrder(order);
    load();
  }

  /// The first few names; a big delivery would fill the screen.
  static String _names(List<String> all) => all.length <= 8
      ? all.join(', ')
      : '${all.take(8).join(', ')} +${all.length - 8}';

  /// Sets when [product] counts as low stock; null goes back to the
  /// default.
  Future<void> setReorderLevel(Product product, double? level) async {
    final fresh = await _fresh();
    final p = fresh[product.id] ?? product;
    await _ok(_products.updateProduct(level == null
        ? p.copyWith(clearReorderLevel: true)
        : p.copyWith(reorderLevel: level < 0 ? 0 : level)));
  }
}
