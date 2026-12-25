import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/widgets.dart';
import 'package:google_sign_in_web/web_only.dart' as google;
import 'package:web/web.dart' as web;

const _lockName = 'trezora-open';

/// Makes this the only open tab. Each tab keeps the shop's data in memory,
/// so two at once would save over each other's stock and sales. False when
/// another tab has the app open.
Future<bool> claimTab() async {
  // Old browsers, and pages not on https or localhost, have no locks.
  if (!web.window.navigator.has('locks')) return true;
  // Reloading: the page before this one may need a moment to let go.
  for (var i = 0; i < 10; i++) {
    if (await _tryLock()) return true;
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  return false;
}

Future<bool> _tryLock() {
  final got = Completer<bool>();
  web.window.navigator.locks.request(
    _lockName,
    web.LockOptions(ifAvailable: true),
    ((web.Lock? lock) {
      got.complete(lock != null);
      // Held until the tab closes: this never completes.
      return lock == null
          ? Future<JSAny?>.value().toJS
          : Completer<JSAny?>().future.toJS;
    }).toJS,
  );
  return got.future;
}

void reloadPage() => web.window.location.reload();

/// Asks the browser not to clear the shop's data when space runs low.
Future<void> keepStorage() async {
  try {
    await web.window.navigator.storage.persist().toDart;
  } catch (_) {}
}

/// Google's own sign-in button, which browsers must use.
Widget googleWebButton(
        {required double width,
        required bool dark,
        required String language}) =>
    google.renderButton(
      configuration: google.GSIButtonConfiguration(
        type: google.GSIButtonType.standard,
        theme: dark
            ? google.GSIButtonTheme.filledBlack
            : google.GSIButtonTheme.outline,
        size: google.GSIButtonSize.large,
        text: google.GSIButtonText.continueWith,
        shape: google.GSIButtonShape.pill,
        minimumWidth: width.clamp(200, 400).toDouble(),
        locale: language,
      ),
    );
