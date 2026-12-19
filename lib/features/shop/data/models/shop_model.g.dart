// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'shop_model.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class ShopModelAdapter extends TypeAdapter<ShopModel> {
  @override
  final int typeId = 1;

  @override
  ShopModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return ShopModel(
      name: fields[0] as String,
      addressLine1: fields[1] as String,
      addressLine2: fields[2] as String,
      phoneNumber: fields[3] as String,
      upiId: fields[4] as String,
      footerText: fields[5] as String,
      businessType: fields[6] as String? ?? '',
      paymentMethods: (fields[7] as List?)?.cast<String>(),
      lipaNumbers: (fields[8] as Map?)?.cast<String, String>() ?? const {},
      vatRegistered: fields[9] as bool? ?? false,
      tin: fields[10] as String? ?? '',
      vrn: fields[11] as String? ?? '',
      receiptLayout: fields[12] as String? ?? '',
      receiptHidden: (fields[13] as List?)?.cast<String>() ?? const [],
    );
  }

  @override
  void write(BinaryWriter writer, ShopModel obj) {
    writer
      ..writeByte(14)
      ..writeByte(0)
      ..write(obj.name)
      ..writeByte(1)
      ..write(obj.addressLine1)
      ..writeByte(2)
      ..write(obj.addressLine2)
      ..writeByte(3)
      ..write(obj.phoneNumber)
      ..writeByte(4)
      ..write(obj.upiId)
      ..writeByte(5)
      ..write(obj.footerText)
      ..writeByte(6)
      ..write(obj.businessType)
      ..writeByte(7)
      ..write(obj.paymentMethods)
      ..writeByte(8)
      ..write(obj.lipaNumbers)
      ..writeByte(9)
      ..write(obj.vatRegistered)
      ..writeByte(10)
      ..write(obj.tin)
      ..writeByte(11)
      ..write(obj.vrn)
      ..writeByte(12)
      ..write(obj.receiptLayout)
      ..writeByte(13)
      ..write(obj.receiptHidden);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ShopModelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
