import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Hears a USB barcode scanner. It types the code like a very fast
/// keyboard and then presses Enter, whatever has the focus. While someone
/// is in a text field, or another page or sheet is on top, the keys are
/// left alone.
class BarcodeKeys extends StatefulWidget {
  final ValueChanged<String> onCode;
  final Widget child;

  const BarcodeKeys({super.key, required this.onCode, required this.child});

  @override
  State<BarcodeKeys> createState() => _BarcodeKeysState();
}

class _BarcodeKeysState extends State<BarcodeKeys> {
  /// A longer pause starts a new code. Scanners type far faster, but the
  /// first keys can reach a busy app late, and dropping them would cut the
  /// code short.
  static const _gap = Duration(milliseconds: 500);
  static const _shortest = 3;

  final _typed = StringBuffer();

  /// Keys taken here whose release is still to come.
  final _taken = <PhysicalKeyboardKey>{};
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    super.dispose();
  }

  bool get _listening {
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused == null ||
        focused.widget is! EditableText &&
            focused.findAncestorWidgetOfExactType<EditableText>() == null;
  }

  /// Every key of a code is reported as handled. Windows is otherwise given
  /// the key back and sends it round again, and when the app is busy a "00"
  /// in the code can then lose a digit or change places.
  KeyEventResult _onKey(KeyEvent event) {
    if (event is KeyUpEvent && _taken.remove(event.physicalKey)) {
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent || !_listening) return KeyEventResult.ignored;
    if (event.timeStamp - _last > _gap) _typed.clear();
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.tab) {
      final code = '$_typed'.trim();
      _typed.clear();
      if (code.length < _shortest) return KeyEventResult.ignored;
      _taken.add(event.physicalKey);
      widget.onCode(code);
      return KeyEventResult.handled;
    }
    final character = _characterOf(event);
    if (character == null) return KeyEventResult.ignored;
    // Shift comes on its own before a capital letter: it has no character,
    // so it doesn't count as a gap.
    _last = event.timeStamp;
    _typed.write(character);
    // Space also presses the button that has the focus.
    if (character == ' ') return KeyEventResult.ignored;
    _taken.add(event.physicalKey);
    return KeyEventResult.handled;
  }

  /// What the key types. A busy Windows app can hear of a key before its
  /// character, so letters and digits are then read from the key itself.
  static String? _characterOf(KeyEvent event) {
    final typed = event.character ?? '';
    if (typed.isNotEmpty) return typed.codeUnitAt(0) < 0x20 ? null : typed;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isAltPressed || keys.isMetaPressed) {
      return null;
    }
    final label = event.logicalKey.keyLabel;
    if (!RegExp(r'^[0-9A-Za-z]$').hasMatch(label)) return null;
    return keys.isShiftPressed ? label.toUpperCase() : label.toLowerCase();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
