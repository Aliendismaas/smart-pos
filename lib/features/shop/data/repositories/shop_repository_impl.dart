import 'dart:convert';

import 'package:fpdart/fpdart.dart';
import '../../../../core/data/hive_database.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/sync/sync_collections.dart';
import '../../domain/entities/shop.dart';
import '../../domain/repositories/shop_repository.dart';
import '../models/shop_model.dart';
import '../../../safety/activity_log.dart';
import '../../../../core/l10n/l10n.dart';

class ShopRepositoryImpl implements ShopRepository {
  static const String shopKey = 'shop_details';

  @override
  Future<Either<Failure, Shop>> getShop() async {
    try {
      final box = HiveDatabase.shopBox;
      final shop = box.get(shopKey);
      if (shop != null) {
        return Right(shop);
      } else {
        // Neutral placeholder until the owner fills in Shop Details.
        return Right(Shop(
            name: 'My Shop',
            addressLine1: '',
            addressLine2: '',
            phoneNumber: '',
            upiId: '',
            footerText: tr('Thank you for shopping with us!')));
      }
    } catch (e) {
      return Left(CacheFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> updateShop(Shop shop) async {
    try {
      final box = HiveDatabase.shopBox;
      final before = box.get(shopKey);
      final model = ShopModel.fromEntity(shop);
      await box.put(shopKey, model);
      await SyncService.record('shop', shopSyncId, shopToSync(shop));
      if (before != null &&
          jsonEncode(shopToSync(before)) != jsonEncode(shopToSync(shop))) {
        await ActivityLog.add(ActivityKind.shopChanged, changes: [
          if (before.name != shop.name)
            (field: 'Name', from: before.name, to: shop.name),
          // Where customers' money goes: worth a line of its own.
          for (final n in {...before.lipaNumbers.keys, ...shop.lipaNumbers.keys})
            if (before.lipaNumbers[n] != shop.lipaNumbers[n])
              (
                field: n,
                from: before.lipaNumbers[n] ?? '',
                to: shop.lipaNumbers[n] ?? ''
              ),
        ]);
      }
      return const Right(null);
    } catch (e) {
      return Left(CacheFailure(e.toString()));
    }
  }
}
