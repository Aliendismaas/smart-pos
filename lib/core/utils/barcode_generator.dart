import 'dart:math';

/// Generates and validates in-store EAN-13 barcodes for products that have
/// no manufacturer barcode.
///
/// GS1 reserves EAN-13 prefixes 20–29 for restricted, in-store use, so these
/// codes can never collide with a real product barcode. Generated item codes
/// use prefix `20`; prefixes 21–29 are left free for future use (for example
/// price- or weight-embedded codes for loose goods).
class BarcodeGenerator {
  BarcodeGenerator._();

  static const String inStorePrefix = '20';
  static final Random _random = Random.secure();
  static final RegExp _thirteenDigits = RegExp(r'^\d{13}$');

  /// EAN-13 check digit for the first 12 digits of a code.
  static int checkDigit(String twelveDigits) {
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      final digit = twelveDigits.codeUnitAt(i) - 48;
      sum += i.isEven ? digit : digit * 3;
    }
    return (10 - sum % 10) % 10;
  }

  static bool isValidEan13(String code) {
    if (!_thirteenDigits.hasMatch(code)) return false;
    return checkDigit(code) == code.codeUnitAt(12) - 48;
  }

  /// True for codes this app generated (valid EAN-13 starting with `20`).
  static bool isInStoreCode(String code) =>
      code.startsWith(inStorePrefix) && isValidEan13(code);

  /// Returns a new in-store EAN-13 code that [isTaken] reports as unused.
  ///
  /// The 10 digits after the prefix are random rather than sequential, so two
  /// devices syncing to the same catalog will not hand out the same "next"
  /// code; [isTaken] guards against the (very unlikely) local collision.
  static String generate({required bool Function(String code) isTaken}) {
    for (var attempt = 0; attempt < 50; attempt++) {
      final body = StringBuffer(inStorePrefix);
      for (var i = 0; i < 10; i++) {
        body.write(_random.nextInt(10));
      }
      final twelve = body.toString();
      final code = '$twelve${checkDigit(twelve)}';
      if (!isTaken(code)) return code;
    }
    throw StateError('Could not generate a unique barcode');
  }
}
