import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:fpdart/fpdart.dart';

import '../../../core/error/failure.dart';
import '../../end_of_day/data/day_book.dart';
import '../../product/domain/entities/product.dart';
import '../../product/domain/repositories/product_repository.dart';
import '../data/inventory_store.dart';
import '../domain/stock_move.dart';

/// One product on a delivery.
class ReceiveLine extends Equatable {
  final Product product;
  final int quantity;

  /// Cost of one unit on this delivery; 0 keeps the product's cost.
  final double unitCost;

  const ReceiveLine(this.product, this.quantity, this.unitCost);

  double get total => quantity * unitCost;

  @override
  List<Object?> get props => [product, quantity, unitCost];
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

  const InventoryState({this.moves = const [], this.suppliers = const []});

  @override
  List<Object?> get props => [moves, suppliers];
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
    emit(InventoryState(moves: moves, suppliers: suppliers));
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

  /// Adds a delivery to stock. A new cost per unit updates the product's
  /// cost price. When [paidFromDrawer], the total is taken out of that
  /// day's cash drawer.
  Future<void> receive({
    required List<ReceiveLine> lines,
    Supplier? supplier,
    bool paidFromDrawer = false,
    String note = '',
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
      await _store.saveMove(StockMove.create(
        productId: p.id,
        productName: p.name,
        kind: StockMoveKind.received,
        quantity: line.quantity,
        unitCost: cost,
        note: note,
        supplierId: supplier?.id,
        supplierName: supplier?.name,
        time: at,
      ));
    }
    if (paidFromDrawer && total > 0) {
      final record = _dayBook.load(at);
      await _dayBook.save(record.copyWith(moves: [
        ...record.moves,
        CashMove.create(
          isIn: false,
          amount: total,
          reason:
              supplier == null ? 'Stock bought' : 'Stock from ${supplier.name}',
          time: at,
        ),
      ]));
    }
    load();
  }

  /// Sets each product in [counted] (id → units on the shelf) to what was
  /// counted. Returns how many products changed.
  Future<int> count(Map<String, int> counted, {DateTime? time}) async {
    final at = time ?? DateTime.now();
    final fresh = await _fresh();
    var changed = 0;
    for (final entry in counted.entries) {
      final p = fresh[entry.key];
      if (p == null) continue;
      final target = entry.value < 0 ? 0 : entry.value;
      final current = p.trackStock ? p.stock : 0;
      if (p.trackStock && target == current) continue;
      if (p.trackStock) {
        await _ok(_products.adjustStock(p.id, target - current));
      } else {
        await _ok(_products
            .updateProduct(p.copyWith(trackStock: true, stock: target)));
      }
      await _store.saveMove(StockMove.create(
        productId: p.id,
        productName: p.name,
        kind: StockMoveKind.counted,
        quantity: target - current,
        unitCost: p.costPrice,
        time: at,
      ));
      changed++;
    }
    load();
    return changed;
  }

  /// Removes stock that can't be sold. [kind] must be a write-off kind.
  Future<StockMove> writeOff({
    required Product product,
    required int quantity,
    required StockMoveKind kind,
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
      time: time,
    );
    await _store.saveMove(move);
    load();
    return move;
  }

  /// Sets when [product] counts as low stock; null goes back to the
  /// default.
  Future<void> setReorderLevel(Product product, int? level) async {
    final fresh = await _fresh();
    final p = fresh[product.id] ?? product;
    await _ok(_products.updateProduct(level == null
        ? p.copyWith(clearReorderLevel: true)
        : p.copyWith(reorderLevel: level < 0 ? 0 : level)));
  }
}
