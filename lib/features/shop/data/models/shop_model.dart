import 'package:hive/hive.dart';
import '../../domain/entities/shop.dart';

part 'shop_model.g.dart';

@HiveType(typeId: 1)
class ShopModel extends Shop {
  @override
  @HiveField(0)
  final String name;
  @override
  @HiveField(1)
  final String addressLine1;
  @override
  @HiveField(2)
  final String addressLine2;
  @override
  @HiveField(3)
  final String phoneNumber;
  @override
  @HiveField(4)
  final String upiId;
  @override
  @HiveField(5)
  final String footerText;
  @override
  @HiveField(6)
  final String businessType;
  @override
  @HiveField(7)
  final List<String>? paymentMethods;
  @override
  @HiveField(8)
  final Map<String, String> lipaNumbers;
  @override
  @HiveField(9)
  final bool vatRegistered;
  @override
  @HiveField(10)
  final String tin;
  @override
  @HiveField(11)
  final String vrn;
  @override
  @HiveField(12)
  final String receiptLayout;
  @override
  @HiveField(13)
  final List<String> receiptHidden;

  const ShopModel({
    required this.name,
    required this.addressLine1,
    required this.addressLine2,
    required this.phoneNumber,
    required this.upiId,
    required this.footerText,
    this.businessType = '',
    this.paymentMethods,
    this.lipaNumbers = const {},
    this.vatRegistered = false,
    this.tin = '',
    this.vrn = '',
    this.receiptLayout = '',
    this.receiptHidden = const [],
  }) : super(
          name: name,
          addressLine1: addressLine1,
          addressLine2: addressLine2,
          phoneNumber: phoneNumber,
          upiId: upiId,
          footerText: footerText,
          businessType: businessType,
          paymentMethods: paymentMethods,
          lipaNumbers: lipaNumbers,
          vatRegistered: vatRegistered,
          tin: tin,
          vrn: vrn,
          receiptLayout: receiptLayout,
          receiptHidden: receiptHidden,
        );

  factory ShopModel.fromEntity(Shop shop) {
    return ShopModel(
      name: shop.name,
      addressLine1: shop.addressLine1,
      addressLine2: shop.addressLine2,
      phoneNumber: shop.phoneNumber,
      upiId: shop.upiId,
      footerText: shop.footerText,
      businessType: shop.businessType,
      paymentMethods: shop.paymentMethods,
      lipaNumbers: shop.lipaNumbers,
      vatRegistered: shop.vatRegistered,
      tin: shop.tin,
      vrn: shop.vrn,
      receiptLayout: shop.receiptLayout,
      receiptHidden: shop.receiptHidden,
    );
  }

  Shop toEntity() => this;
}
