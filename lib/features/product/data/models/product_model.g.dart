// GENERATED CODE, then edited by hand: numbers are read as `num` because
// stock and reorder levels were whole numbers before decimals were allowed.
// Don't regenerate without keeping that.

part of 'product_model.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class ProductModelAdapter extends TypeAdapter<ProductModel> {
  @override
  final int typeId = 0;

  @override
  ProductModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return ProductModel(
      id: fields[0] as String,
      name: fields[1] as String,
      barcode: fields[2] as String,
      price: (fields[3] as num).toDouble(),
      stock: (fields[4] as num).toDouble(),
      trackStock: fields[5] as bool?,
      unit: fields[6] as String?,
      costPrice: (fields[7] as num?)?.toDouble(),
      category: fields[8] as String?,
      imagePath: fields[9] as String?,
      reorderLevel: (fields[10] as num?)?.toDouble(),
      wholesalePrice: (fields[11] as num?)?.toDouble(),
      mrp: (fields[12] as num?)?.toDouble(),
      packName: fields[13] as String?,
      packSize: (fields[14] as num?)?.toDouble(),
      packPrice: (fields[15] as num?)?.toDouble(),
      shelf: fields[16] as String?,
      description: fields[17] as String?,
      photoId: fields[18] as String?,
      addedAt: fields[19] as DateTime?,
      foodLabel: FoodLabel.fromMap(fields[20]),
    );
  }

  @override
  void write(BinaryWriter writer, ProductModel obj) {
    writer
      ..writeByte(21)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(obj.barcode)
      ..writeByte(3)
      ..write(obj.price)
      ..writeByte(4)
      ..write(obj.stock)
      ..writeByte(5)
      ..write(obj.trackStock)
      ..writeByte(6)
      ..write(obj.unit)
      ..writeByte(7)
      ..write(obj.costPrice)
      ..writeByte(8)
      ..write(obj.category)
      ..writeByte(9)
      ..write(obj.imagePath)
      ..writeByte(10)
      ..write(obj.reorderLevel)
      ..writeByte(11)
      ..write(obj.wholesalePrice)
      ..writeByte(12)
      ..write(obj.mrp)
      ..writeByte(13)
      ..write(obj.packName)
      ..writeByte(14)
      ..write(obj.packSize)
      ..writeByte(15)
      ..write(obj.packPrice)
      ..writeByte(16)
      ..write(obj.shelf)
      ..writeByte(17)
      ..write(obj.description)
      ..writeByte(18)
      ..write(obj.photoId)
      ..writeByte(19)
      ..write(obj.addedAt)
      ..writeByte(20)
      ..write(obj.foodLabel?.toMap());
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProductModelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
