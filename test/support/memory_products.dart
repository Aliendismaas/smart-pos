import 'dart:math' as math;

import 'package:billing_app/core/error/failure.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/repositories/product_repository.dart';
import 'package:fpdart/fpdart.dart';

/// Products kept in a map, in place of the Hive box. Behaves like the real
/// repository: adjusting stock only touches tracked products and never goes
/// below zero.
class MemoryProductRepository implements ProductRepository {
  final Map<String, Product> items;

  MemoryProductRepository([List<Product> initial = const []])
      : items = {for (final p in initial) p.id: p};

  @override
  Future<Either<Failure, List<Product>>> getProducts() async =>
      Right(items.values.toList());

  @override
  Future<Either<Failure, Product>> getProductByBarcode(String barcode) async {
    for (final p in items.values) {
      if (p.barcode == barcode) return Right(p);
    }
    return const Left(CacheFailure('Product not found'));
  }

  @override
  Future<Either<Failure, void>> addProduct(Product product) async {
    items[product.id] = product;
    return const Right(null);
  }

  @override
  Future<Either<Failure, void>> updateProduct(Product product) async {
    items[product.id] = product;
    return const Right(null);
  }

  @override
  Future<Either<Failure, void>> deleteProduct(String id) async {
    items.remove(id);
    return const Right(null);
  }

  @override
  Future<Either<Failure, void>> adjustStock(String productId, double delta) async {
    final p = items[productId];
    if (p != null && p.trackStock) {
      items[productId] = p.copyWith(stock: math.max(0.0, p.stock + delta));
    }
    return const Right(null);
  }
}
