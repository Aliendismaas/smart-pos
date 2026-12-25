import 'package:flutter/foundation.dart';

/// True when the app runs in a browser. A browser has no files, Bluetooth
/// printer, contacts, vibration or daily notifications of its own, so the
/// app does without them there. Tests set it to try the browser's side.
bool onWeb = kIsWeb;

/// True in the Windows app. It has real files, but no camera scanner,
/// contacts or vibration; Google sign-in goes through the browser, and a
/// barcode scanner types like a keyboard. Tests set it to try the Windows side.
bool onWindows = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

/// A browser or the Windows app: receipts go to the computer's own print
/// window, and what only a phone has is hidden.
bool get onComputer => onWeb || onWindows;
