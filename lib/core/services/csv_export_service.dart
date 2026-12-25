import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/app_files.dart';
import '../utils/on_web.dart';
import '../../features/product/domain/entities/product.dart';
import '../../features/sales/domain/entities/sale_transaction.dart';
import '../../core/l10n/l10n.dart';
import '../utils/qty.dart';

class CsvExportService {
  Future<void> exportProducts(List<Product> products) async {
    final buffer = StringBuffer();
    buffer.writeln(
        tr('Barcode,Name,Category,Unit,Price (TZS),Cost price (TZS),Stock'));
    for (final p in products) {
      buffer.writeln(
        '${_escape(p.barcode)},'
        '${_escape(p.name)},'
        '${_escape(p.category)},'
        '${_escape(p.unit)},'
        '${p.price.toStringAsFixed(0)},'
        '${p.costPrice.toStringAsFixed(0)},'
        '${plainQty(p.stock)}',
      );
    }
    final dateTag = DateFormat('yyyyMMdd').format(DateTime.now());
    await _shareFile(buffer.toString(), 'products_$dateTag.csv');
  }

  Future<void> exportSales(List<SaleTransaction> sales) async {
    final df = DateFormat('dd/MM/yyyy');
    final tf = DateFormat('HH:mm');

    final buffer = StringBuffer();
    buffer.writeln(
        tr('Date,Time,Receipt,Transaction ID,Payment,Items,Discount (TZS),Extra charges (TZS),Total (TZS)'));

    final sorted = [...sales]
      ..sort((a, b) => b.dateTime.compareTo(a.dateTime));

    for (final sale in sorted) {
      final items =
          sale.items.map((i) => '${plainQty(i.quantity)}x ${i.productName}').join('; ');
      buffer.writeln(
        '${df.format(sale.dateTime)},'
        '${tf.format(sale.dateTime)},'
        '${sale.receiptNumber},'
        '${_escape(sale.id)},'
        '${_escape(sale.paymentMethod)},'
        '${_escape(items)},'
        '${sale.discountAmount.toStringAsFixed(0)},'
        '${sale.chargesTotal.toStringAsFixed(0)},'
        '${sale.totalAmount.toStringAsFixed(0)}',
      );
    }

    final dateTag = DateFormat('yyyyMMdd').format(DateTime.now());
    await _shareFile(buffer.toString(), 'sales_$dateTag.csv');
  }

  Future<void> _shareFile(String content, String filename) async {
    if (onWeb) {
      // The mark at the start tells Excel the text is UTF-8.
      await AppFiles.download(
          utf8.encode('\uFEFF$content'), filename, 'text/csv');
      return;
    }
    if (onWindows) {
      await FilePicker.saveFile(
          dialogTitle: tr('Save'),
          fileName: filename,
          bytes: utf8.encode('\uFEFF$content'));
      return;
    }
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$filename');
    await file.writeAsString(content);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'text/csv')],
      subject: filename,
    );
  }

  String _escape(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }
}
