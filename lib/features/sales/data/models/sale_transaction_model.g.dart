// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sale_transaction_model.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class SaleTransactionModelAdapter extends TypeAdapter<SaleTransactionModel> {
  @override
  final int typeId = 2;

  @override
  SaleTransactionModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return SaleTransactionModel(
      id: fields[0] as String,
      dateTime: fields[1] as DateTime,
      itemModels: (fields[2] as List).cast<SaleItemModel>(),
      totalAmount: fields[3] as double,
      paymentMethod: fields[4] as String,
      discountAmount: fields[5] == null ? 0.0 : fields[5] as double,
      // Missing in sales saved before customers existed.
      customerId: fields[6] as String?,
      customerName: fields[7] as String?,
      // Missing in sales saved before staff PINs existed.
      servedById: fields[8] as String?,
      servedByName: fields[9] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, SaleTransactionModel obj) {
    writer
      ..writeByte(10)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.dateTime)
      ..writeByte(2)
      ..write(obj.itemModels)
      ..writeByte(3)
      ..write(obj.totalAmount)
      ..writeByte(4)
      ..write(obj.paymentMethod)
      ..writeByte(5)
      ..write(obj.discountAmount)
      ..writeByte(6)
      ..write(obj.customerId)
      ..writeByte(7)
      ..write(obj.customerName)
      ..writeByte(8)
      ..write(obj.servedById)
      ..writeByte(9)
      ..write(obj.servedByName);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SaleTransactionModelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
