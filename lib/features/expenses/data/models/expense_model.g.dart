// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'expense_model.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class ExpenseModelAdapter extends TypeAdapter<ExpenseModel> {
  @override
  final int typeId = 4;

  @override
  ExpenseModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return ExpenseModel(
      id: fields[0] as String,
      title: fields[1] as String,
      description: fields[2] as String,
      amount: (fields[3] as num).toDouble(),
      dateTime: fields[4] as DateTime,
      category: fields[5] as String,
      type: fields[6] as String,
      frequency: fields[7] as String,
      customPeriodDays: fields[8] as int?,
      // Missing in expenses saved before these fields existed.
      paidBy: fields[9] as String? ?? 'Cash',
      fromDrawer: fields[10] as bool? ?? false,
      photoPath: fields[11] as String?,
      workerId: fields[12] as String?,
      payMonth: fields[13] as String?,
      isAdvance: fields[14] as bool? ?? false,
      accountId: fields[15] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, ExpenseModel obj) {
    writer
      ..writeByte(16)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.title)
      ..writeByte(2)
      ..write(obj.description)
      ..writeByte(3)
      ..write(obj.amount)
      ..writeByte(4)
      ..write(obj.dateTime)
      ..writeByte(5)
      ..write(obj.category)
      ..writeByte(6)
      ..write(obj.type)
      ..writeByte(7)
      ..write(obj.frequency)
      ..writeByte(8)
      ..write(obj.customPeriodDays)
      ..writeByte(9)
      ..write(obj.paidBy)
      ..writeByte(10)
      ..write(obj.fromDrawer)
      ..writeByte(11)
      ..write(obj.photoPath)
      ..writeByte(12)
      ..write(obj.workerId)
      ..writeByte(13)
      ..write(obj.payMonth)
      ..writeByte(14)
      ..write(obj.isAdvance)
      ..writeByte(15)
      ..write(obj.accountId);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExpenseModelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
