import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/receipt_doc.dart';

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

  /// Prints [doc] on paper [width] characters wide. Returns true only if
  /// the printer accepted the data.
  Future<bool> printReceipt(ReceiptDoc doc, {required int width}) async {
    if (!_isConnected) return false;
    return writeBytes(receiptBytes(doc, width));
  }

  /// The ESC/POS commands for [doc].
  static List<int> receiptBytes(ReceiptDoc doc, int width) => [
        ...EscPos.init,
        for (final l in receiptPrintLines(doc, width)) ...[
          ...l.center ? EscPos.alignCenter : EscPos.alignLeft,
          ...l.strong ? EscPos.boldOn : EscPos.boldOff,
          ...l.large ? EscPos.textLarge : EscPos.textNormal,
          ..._line(l.text(width)),
        ],
        ...EscPos.boldOff,
        ...EscPos.textNormal,
        // Feed past the tear bar.
        ...EscPos.lineFeed,
        ...EscPos.lineFeed,
        ...EscPos.lineFeed,
      ];

  static List<int> _line(String text) => [..._textToBytes(text), ...EscPos.lineFeed];

  static List<int> _textToBytes(String text) {
    // Thermal printers expect single-byte text; replace anything outside
    // Latin-1 instead of sending garbage bytes.
    return text.runes.map((r) => r < 256 ? r : 0x3F).toList();
  }
}
