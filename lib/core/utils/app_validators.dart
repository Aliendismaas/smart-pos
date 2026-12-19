import '../../core/l10n/l10n.dart';
class AppValidators {
  static String? Function(String?) required(String message) {
    return (String? value) {
      if (value == null || value.trim().isEmpty) {
        return message;
      }
      return null;
    };
  }

  static String? price(String? value) {
    if (value == null || value.trim().isEmpty) {
      return tr('Please enter a price');
    }
    if (double.tryParse(value) == null) {
      return tr('Please enter a valid number');
    }
    if (double.parse(value) < 0) {
      return tr('Price cannot be negative');
    }
    return null;
  }
}
