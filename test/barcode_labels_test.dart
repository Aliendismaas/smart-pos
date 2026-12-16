import 'package:billing_app/core/services/label_service.dart';
import 'package:billing_app/core/utils/barcode_generator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BarcodeGenerator', () {
    test('check digit matches known EAN-13 codes', () {
      // Real retail barcodes with published check digits.
      expect(BarcodeGenerator.isValidEan13('4006381333931'), isTrue);
      expect(BarcodeGenerator.isValidEan13('5901234123457'), isTrue);
      expect(BarcodeGenerator.isValidEan13('5901234123458'), isFalse);
      expect(BarcodeGenerator.isValidEan13('123'), isFalse);
      expect(BarcodeGenerator.isValidEan13('590123412345A'), isFalse);
    });

    test('generates valid, in-store, unique codes', () {
      final seen = <String>{};
      for (var i = 0; i < 2000; i++) {
        final code = BarcodeGenerator.generate(isTaken: seen.contains);
        expect(code, hasLength(13));
        expect(code.startsWith('20'), isTrue);
        expect(BarcodeGenerator.isValidEan13(code), isTrue);
        expect(BarcodeGenerator.isInStoreCode(code), isTrue);
        expect(seen.add(code), isTrue, reason: 'duplicate $code');
      }
    });

    test('manufacturer barcodes are not treated as in-store codes', () {
      expect(BarcodeGenerator.isInStoreCode('4006381333931'), isFalse);
    });

    test('retries when a code is already taken', () {
      var calls = 0;
      final code = BarcodeGenerator.generate(isTaken: (_) => ++calls < 3);
      expect(calls, 3);
      expect(BarcodeGenerator.isInStoreCode(code), isTrue);
    });
  });

  group('LabelService', () {
    final service = LabelService();

    test('thermal label sends EAN-13 barcode command with 12 digits', () {
      const label = LabelRequest(
          name: 'Sugar 1kg', barcode: '2000000000008', price: 3500);
      final bytes = service.thermalLabelBytes(label, showPrice: true);

      // GS k 67 12 <12 digits>
      final start = _indexOf(bytes, [0x1D, 0x6B, 67, 12]);
      expect(start, isNot(-1));
      expect(
        String.fromCharCodes(bytes.sublist(start + 4, start + 16)),
        '200000000000',
      );
      expect(String.fromCharCodes(bytes), contains('TZS 3,500'));
      expect(String.fromCharCodes(bytes), contains('Sugar 1kg'));
    });

    test('thermal label falls back to Code 128 and strips non-ASCII', () {
      const label =
          LabelRequest(name: 'Café ☕', barcode: 'TOM-01', price: 500);
      final bytes = service.thermalLabelBytes(label, showPrice: false);

      expect(bytes.every((b) => b < 256), isTrue);
      final start = _indexOf(bytes, [0x1D, 0x6B, 73]);
      expect(start, isNot(-1));
      expect(String.fromCharCodes(bytes), contains('{BTOM-01'));
      expect(String.fromCharCodes(bytes), isNot(contains('TZS')));
    });

    test('builds a PDF with one page per 24 stickers', () async {
      final requests = [
        const LabelRequest(
            name: 'Tomatoes', barcode: '2000000000008', price: 200, copies: 20),
        const LabelRequest(
            name: 'Loose rice', barcode: 'RICE-KG', price: 2800, copies: 10),
      ];
      final bytes = await service.buildPdf(
        requests,
        layout: LabelSheetLayout.stickers,
        showPrice: true,
      );
      final pdf = String.fromCharCodes(bytes);
      expect(pdf.startsWith('%PDF'), isTrue);
      // 30 labels at 24 per page → 2 pages.
      expect(RegExp(r'/Type\s*/Page\b').allMatches(pdf).length, 2);
    });
  });
}

int _indexOf(List<int> haystack, List<int> needle) {
  for (var i = 0; i <= haystack.length - needle.length; i++) {
    var match = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        match = false;
        break;
      }
    }
    if (match) return i;
  }
  return -1;
}
