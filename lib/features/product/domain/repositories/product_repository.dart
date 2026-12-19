import 'package:fpdart/fpdart.dart';
import '../../../../core/error/failure.dart';
import '../../domain/entities/product.dart';

abstract class ProductRepository {
  Future<Either<Failure, List<Product>>> getProducts();
  Future<Either<Failure, Product>> getProductByBarcode(String barcode);
  Future<Either<Failure, void>> addProduct(Product product);
  Future<Either<Failure, void>> updateProduct(Product product);
  Future<Either<Failure, void>> deleteProduct(String id);

  /// Changes only the stock of [productId] by [delta], reading the latest
  /// stored product so concurrent edits (name, price) are never overwritten.
  /// Does nothing for products that don't track stock.
  Future<Either<Failure, void>> adjustStock(String productId, double delta);
}
