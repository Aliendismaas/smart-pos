import '../../../core/data/hive_database.dart';
import '../../customers/domain/customer.dart';
import '../../product/domain/entities/product.dart';
import '../../sales/domain/entities/sale_charge.dart';
import '../domain/entities/cart_item.dart';
import '../domain/entities/held_cart.dart';

/// Sales on hold, kept in the open business's settings so they are still
/// there after the app is closed or another business was open meanwhile.
/// They stay on this device: not synced and not in backups.
class HeldSalesStore {
  static const key = 'held_sales';

  /// Looks a product up by id; null when it was deleted.
  final Product? Function(String id) _product;

  HeldSalesStore({Product? Function(String id)? product})
      : _product = product ?? _stored;

  static Product? _stored(String id) =>
      HiveDatabase.isOpen(HiveDatabase.productBoxName)
          ? HiveDatabase.productBox.get(id)?.toEntity()
          : null;

  static bool get _open => HiveDatabase.isOpen(HiveDatabase.settingsBoxName);

  /// The held sales, oldest first. Lines whose product is gone are left
  /// out, and a sale left with no lines is dropped. Prices are today's.
  List<HeldCart> load() {
    if (!_open) return const [];
    final raw = HiveDatabase.settingsBox.get(key);
    if (raw is! List) return const [];
    final carts = <HeldCart>[];
    for (final c in raw.whereType<Map>()) {
      try {
        final items = <CartItem>[
          for (final line in (c['items'] as List? ?? const []).whereType<Map>())
            if (_product('${line['product']}') case final product?)
              CartItem(
                product: product,
                quantity: (line['quantity'] as num?)?.toDouble() ?? 1,
                asPack: line['asPack'] == true && product.hasPack,
                wholesale: line['wholesale'] == true,
                soldAmount: (line['soldAmount'] as num?)?.toDouble(),
              ),
        ];
        if (items.isEmpty) continue;
        final customer = c['customer'];
        carts.add(HeldCart(
          id: '${c['id']}',
          items: items,
          heldAt: DateTime.fromMicrosecondsSinceEpoch(
              (c['heldAt'] as num?)?.toInt() ?? 0),
          discountPercent: (c['discount'] as num?)?.toDouble() ?? 0,
          customer: customer is Map ? Customer.fromMap(customer) : null,
          wholesale: c['wholesale'] == true,
          charges: SaleCharge.listFrom(c['charges']),
          pointsToUse: (c['points'] as num?)?.toInt() ?? 0,
          pointValue: (c['pointValue'] as num?)?.toDouble() ?? 0,
        ));
      } catch (_) {
        // One unreadable sale must not cost the others.
      }
    }
    return carts;
  }

  Future<void> save(List<HeldCart> carts) async {
    if (!_open) return;
    if (carts.isEmpty) {
      await HiveDatabase.settingsBox.delete(key);
      return;
    }
    await HiveDatabase.settingsBox.put(key, [
      for (final c in carts)
        {
          'id': c.id,
          'heldAt': c.heldAt.microsecondsSinceEpoch,
          'discount': c.discountPercent,
          if (c.customer case final customer?) 'customer': customer.toMap(),
          'wholesale': c.wholesale,
          'charges': [for (final charge in c.charges) charge.toMap()],
          'points': c.pointsToUse,
          'pointValue': c.pointValue,
          'items': [
            for (final i in c.items)
              {
                'product': i.product.id,
                'quantity': i.quantity,
                'asPack': i.asPack,
                'wholesale': i.wholesale,
                if (i.soldAmount case final amount?) 'soldAmount': amount,
              },
          ],
        },
    ]);
  }
}
