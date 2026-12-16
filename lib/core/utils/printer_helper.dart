import 'package:intl/intl.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:permission_handler/permission_handler.dart';

class EscPos {
  static const List<int> init = [0x1B, 0x40];
  static const List<int> alignCenter = [0x1B, 0x61, 0x01];
  static const List<int> alignLeft = [0x1B, 0x61, 0x00];
  static const List<int> alignRight = [0x1B, 0x61, 0x02];
  static const List<int> boldOn = [0x1B, 0x45, 0x01];
  static const List<int> boldOff = [0x1B, 0x45, 0x00];
  static const List<int> textNormal = [0x1D, 0x21, 0x00];
  static const List<int> textLarge = [0x1D, 0x21, 0x11];
  static const List<int> lineFeed = [0x0A];
}

class PrinterHelper {
  // Singleton
  static final PrinterHelper _instance = PrinterHelper._internal();
  factory PrinterHelper() => _instance;
  PrinterHelper._internal();

  bool _isConnected = false;
  bool get isConnected => _isConnected;

  Future<bool> checkPermission() async {
    // Request Bluetooth and Location permissions
    // Android 12+ needs BLUETOOTH_SCAN, BLUETOOTH_CONNECT
    // Older Android needs BLUETOOTH, BLUETOOTH_ADMIN, ACCESS_FINE_LOCATION

    Map<Permission, PermissionStatus> statuses = await [
      Permission.bluetooth,
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.location,
    ].request();

    return statuses.values.every((status) => status.isGranted);
  }

  Future<List<BluetoothInfo>> getBondedDevices() async {
    try {
      final List<BluetoothInfo> list =
          await PrintBluetoothThermal.pairedBluetooths;
      return list;
    } catch (e) {
      return [];
    }
  }

  Future<bool> connect(String macAddress) async {
    try {
      final bool result =
          await PrintBluetoothThermal.connect(macPrinterAddress: macAddress);
      _isConnected = result;
      return result;
    } catch (e) {
      _isConnected = false;
      return false;
    }
  }

  Future<bool> disconnect() async {
    try {
      final bool result = await PrintBluetoothThermal.disconnect;
      _isConnected =
          !result; // If disconnected successfully, isConnected is false
      return result;
    } catch (e) {
      return false;
    }
  }

  /// Makes sure a printer is connected, reconnecting to [savedMac] when the
  /// cached flag is stale (e.g. the printer was switched off).
  Future<bool> ensureConnected(String? savedMac) async {
    try {
      if (_isConnected && await PrintBluetoothThermal.connectionStatus) {
        return true;
      }
    } catch (_) {
      // Fall through and try a fresh connection.
    }
    _isConnected = false;
    if (savedMac == null) return false;
    return connect(savedMac);
  }

  /// Sends raw ESC/POS bytes and reports whether the printer accepted them.
  Future<bool> writeBytes(List<int> bytes) async {
    try {
      final ok = await PrintBluetoothThermal.writeBytes(bytes);
      if (!ok) _isConnected = false;
      return ok;
    } catch (_) {
      _isConnected = false;
      return false;
    }
  }

  Future<void> printText(String text) async {
    if (!_isConnected) return;
    if (await PrintBluetoothThermal.connectionStatus) {
      await PrintBluetoothThermal.writeBytes(_textToBytes(text));
    }
  }

  /// Receipt width in characters (58 mm paper, font A).
  static const int _width = 32;
  static final NumberFormat _money = NumberFormat('#,##0.##');
  static final DateFormat _dateFormat = DateFormat('dd-MM-yyyy hh:mm a');

  /// Prints a receipt. [dateTime] is the sale time (defaults to now, for
  /// receipts printed before the sale is saved). Returns true only if the
  /// printer accepted the data.
  Future<bool> printReceipt({
    required String shopName,
    required String address1,
    required String address2,
    required String phone,
    required List<Map<String, dynamic>> items, // name, qty, price, total
    required double total,
    required String footer,
    double discount = 0,
    String? paymentMethod,
    DateTime? dateTime,
    String? receiptNumber,
    String? servedBy,
  }) async {
    if (!_isConnected) return false;

    final divider = '-' * _width;
    final bytes = <int>[
      ...EscPos.init,
      // Shop name (center, bold, large)
      ...EscPos.alignCenter,
      ...EscPos.boldOn,
      ...EscPos.textLarge,
      ..._line(shopName),
      ...EscPos.textNormal,
      ...EscPos.boldOff,
      if (address1.isNotEmpty) ..._line(address1),
      if (address2.isNotEmpty) ..._line(address2),
      if (phone.isNotEmpty) ..._line(phone),
      ..._line(_dateFormat.format(dateTime ?? DateTime.now())),
      if (receiptNumber != null) ..._line('Receipt #$receiptNumber'),
      if (servedBy != null && servedBy.isNotEmpty)
        ..._line('Served by: $servedBy'),
      ...EscPos.alignLeft,
      ..._line(divider),
    ];

    // Items: name on its own line, then "qty x price" and the line total.
    for (final item in items) {
      final price = (item['price'] as num).toDouble();
      final lineTotal = (item['total'] as num).toDouble();
      bytes
        ..addAll(_line(_clip(item['name'].toString(), _width)))
        ..addAll(_line(_row('  ${item['qty']} x ${_money.format(price)}',
            _money.format(lineTotal))));
    }

    bytes.addAll(_line(divider));
    if (discount > 0) {
      bytes
        ..addAll(_line(_row('Subtotal', _money.format(total + discount))))
        ..addAll(_line(_row('Discount', '-${_money.format(discount)}')));
    }
    bytes
      ..addAll(EscPos.boldOn)
      ..addAll(_line(_row('TOTAL (TZS)', _money.format(total))))
      ..addAll(EscPos.boldOff);
    if (paymentMethod != null && paymentMethod.isNotEmpty) {
      bytes.addAll(_line(_row('Paid by', paymentMethod)));
    }

    bytes
      ..addAll(EscPos.lineFeed)
      ..addAll(EscPos.alignCenter)
      ..addAll(_line(footer))
      // Feed past the tear bar.
      ..addAll(EscPos.lineFeed)
      ..addAll(EscPos.lineFeed)
      ..addAll(EscPos.lineFeed);

    return writeBytes(bytes);
  }

  /// "left ........ right" padded to the receipt width.
  static String _row(String left, String right) {
    final space = _width - right.length - 1;
    final l = _clip(left, space < 1 ? 1 : space);
    return '${l.padRight(_width - right.length)}$right';
  }

  static String _clip(String text, int max) =>
      text.length <= max ? text : text.substring(0, max);

  List<int> _line(String text) => [..._textToBytes(text), ...EscPos.lineFeed];

  List<int> _textToBytes(String text) {
    // Thermal printers expect single-byte text; replace anything outside
    // Latin-1 instead of sending garbage bytes.
    return text.runes.map((r) => r < 256 ? r : 0x3F).toList();
  }
}
