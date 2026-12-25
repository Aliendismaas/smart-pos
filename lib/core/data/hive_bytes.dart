import 'dart:typed_data';

import 'package:hive/hive.dart';
// The browser can't write a Hive file, so the same bytes are made here with
// Hive's own writer. backup_web_test compares them with a real file.
// ignore: implementation_imports
import 'package:hive/src/binary/binary_writer_impl.dart';
// ignore: implementation_imports
import 'package:hive/src/binary/frame.dart';

/// [entries] as the bytes of a Hive box file, as a phone would save them.
Uint8List hiveFileBytes(Map<dynamic, dynamic> entries) {
  final writer = BinaryWriterImpl(Hive);
  for (final e in entries.entries) {
    writer.writeFrame(Frame(e.key, e.value));
  }
  return Uint8List.fromList(writer.toBytes());
}
