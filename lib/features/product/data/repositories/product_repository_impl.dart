import 'dart:math' as math;

import 'package:fpdart/fpdart.dart';
import '../../../../core/data/hive_database.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/sync/sync_collections.dart';
import '../../domain/entities/product.dart';
import '../../domain/repositories/product_repository.dart';
import '../models/product_model.dart';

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
        orElse: () => throw Exception('Product not found'),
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
      final model = ProductModel.fromEntity(product);
      await box.put(model.id, model);

      await SyncService.record('products', product.id, productToSync(product));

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
      final model = ProductModel.fromEntity(product);
      await box.put(model.id, model);

      // The server owns stock, so send the change, not the new total.
      await SyncService.record(
        'products',
        product.id,
        productToSync(product,
            stockDelta: before == null ? null : product.stock - before.stock),
      );

      return const Right(null);
    } catch (e) {
      return Left(CacheFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> adjustStock(String productId, int delta) async {
    try {
      final box = HiveDatabase.productBox;
      final current = box.get(productId);
      // Deleted in the meantime, or not tracking stock: nothing to adjust.
      if (current == null || !current.trackStock) return const Right(null);

      final updated = ProductModel.fromEntity(
        current.copyWith(stock: math.max(0, current.stock + delta)),
      );
      await box.put(productId, updated);
      await SyncService.record(
        'products',
        productId,
        productToSync(updated, stockDelta: updated.stock - current.stock),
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
      await box.delete(id);

      await SyncService.remove('products', id);

      return const Right(null);
    } catch (e) {
      return Left(CacheFailure(e.toString()));
    }
  }
}
