import '../../../../core/utils/qty.dart';
import 'dart:math' as math;

import 'package:fpdart/fpdart.dart';
import '../../../../core/data/hive_database.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/sync/photo_sync.dart';
import '../../../../core/sync/sync_collections.dart';
import '../../domain/entities/product.dart';
import '../../domain/repositories/product_repository.dart';
import '../models/product_model.dart';
import '../../../safety/activity_log.dart';
import '../../../safety/recycle_bin.dart';
import '../../../../core/l10n/l10n.dart';

class ProductRepositoryImpl implements ProductRepository {
  @override
  Future<Either<Failure, List<Product>>> getProducts() async {
    try {
      final box = HiveDatabase.productBox;
      final products = box.values.toList();
      return Right(products);
    } catch (e) {
      return Left(CacheFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, Product>> getProductByBarcode(String barcode) async {
    try {
      final box = HiveDatabase.productBox;
      final product = box.values.firstWhere(
        (element) => element.barcode == barcode,
        orElse: () => throw Exception(tr('Product not found')),
      );
      return Right(product);
    } catch (e) {
      return Left(CacheFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> addProduct(Product product) async {
    try {
      final box = HiveDatabase.productBox;
      product = await PhotoSync.named(product);
      product = product.copyWith(addedAt: product.addedAt ?? DateTime.now());
      final model = ProductModel.fromEntity(product);
      await box.put(model.id, model);

      await SyncService.record('products', product.id, productToSync(product));
      await ActivityLog.add(ActivityKind.productAdded,
          subject: product.name, amount: product.price);

      return const Right(null);
    } catch (e) {
      return Left(CacheFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> updateProduct(Product product) async {
    try {
      final box = HiveDatabase.productBox;
      final before = box.get(product.id);
      product = await PhotoSync.named(product, before: before);
      final model = ProductModel.fromEntity(product);
      await box.put(model.id, model);

      // The server owns stock, so send the change, not the new total.
      await SyncService.record(
        'products',
        product.id,
        productToSync(product,
            stockDelta:
                before == null ? null : roundQty(product.stock - before.stock)),
      );
      if (before != null) await _logChanges(before, product);

      return const Right(null);
    } catch (e) {
      return Left(CacheFailure(e.toString()));
    }
  }

  /// Only what matters for money and stock; a new photo isn't logged.
  static Future<void> _logChanges(Product before, Product after) async {
    final changes = <ActivityChange>[
      if (before.name != after.name)
        (field: 'Name', from: before.name, to: after.name),
      if (before.price != after.price)
        (field: 'Price', from: before.price, to: after.price),
      if (before.costPrice != after.costPrice)
        (field: 'Cost price', from: before.costPrice, to: after.costPrice),
      if (before.wholesalePrice != after.wholesalePrice)
        (
          field: 'Wholesale price',
          from: before.wholesalePrice,
          to: after.wholesalePrice
        ),
      if (before.packPrice != after.packPrice)
        (field: 'Pack price', from: before.packPrice, to: after.packPrice),
      if (before.barcode != after.barcode)
        (field: 'Barcode', from: before.barcode, to: after.barcode),
      // Deliveries and counts that start tracking have their own line.
      if (before.trackStock && after.trackStock && before.stock != after.stock)
        (field: 'Stock', from: before.stock, to: after.stock),
    ];
    if (changes.isEmpty) return;
    await ActivityLog.add(ActivityKind.productChanged,
        subject: after.name, changes: changes);
  }

  @override
  Future<Either<Failure, void>> adjustStock(String productId, double delta) async {
    try {
      final box = HiveDatabase.productBox;
      final current = box.get(productId);
      // Deleted in the meantime, or not tracking stock: nothing to adjust.
      if (current == null || !current.trackStock) return const Right(null);

      final updated = ProductModel.fromEntity(
        current.copyWith(stock: math.max(0.0, roundQty(current.stock + delta))),
      );
      await box.put(productId, updated);
      await SyncService.record(
        'products',
        productId,
        productToSync(updated,
            stockDelta: roundQty(updated.stock - current.stock)),
      );
      return const Right(null);
    } catch (e) {
      return Left(CacheFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> deleteProduct(String id) async {
    try {
      final box = HiveDatabase.productBox;
      final product = box.get(id);
      if (product != null) {
        await RecycleBin.put(
          collection: 'products',
          itemId: id,
          data: productToSync(product),
          name: product.name,
          amount: product.price,
          filePath: product.imagePath,
        );
      }
      await box.delete(id);

      await SyncService.remove('products', id);

      return const Right(null);
    } catch (e) {
      return Left(CacheFailure(e.toString()));
    }
  }
}
