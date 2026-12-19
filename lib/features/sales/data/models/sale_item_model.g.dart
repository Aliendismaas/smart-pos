// GENERATED CODE, then edited by hand: quantity is read as `num` because it
// was a whole number before decimals were allowed. Keep that if regenerating.

part of 'sale_item_model.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class SaleItemModelAdapter extends TypeAdapter<SaleItemModel> {
  @override
  final int typeId = 3;

  @override
  SaleItemModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return SaleItemModel(
      productId: fields[0] as String,
      productName: fields[1] as String,
      price: (fields[2] as num).toDouble(),
      quantity: (fields[3] as num).toDouble(),
      total: (fields[4] as num).toDouble(),
      // Missing in sales saved before cost prices were recorded.
      costPrice: (fields[5] as num?)?.toDouble() ?? 0,
      // Missing in sales saved before units were recorded.
      unit: fields[6] as String? ?? '',
      perUnit: (fields[7] as num?)?.toDouble() ?? 1,
    );
  }

  @override
  void write(BinaryWriter writer, SaleItemModel obj) {
    writer
      ..writeByte(8)
      ..writeByte(0)
      ..write(obj.productId)
      ..writeByte(1)
      ..write(obj.productName)
      ..writeByte(2)
      ..write(obj.price)
      ..writeByte(3)
      ..write(obj.quantity)
      ..writeByte(4)
      ..write(obj.total)
      ..writeByte(5)
      ..write(obj.costPrice)
      ..writeByte(6)
      ..write(obj.unit)
      ..writeByte(7)
      ..write(obj.perUnit);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SaleItemModelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
