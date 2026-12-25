/// Browser-only things, as nothing on a phone.
library;

export 'browser_phone.dart' if (dart.library.js_interop) 'browser_web.dart';
