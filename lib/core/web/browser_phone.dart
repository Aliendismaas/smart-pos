import 'package:flutter/widgets.dart';

/// See browser_web.dart. A phone runs one copy of the app.
Future<bool> claimTab() async => true;

void reloadPage() {}

Future<void> keepStorage() async {}

/// Google's own sign-in button, which browsers must use.
Widget googleWebButton(
        {required double width, required bool dark, required String language}) =>
    const SizedBox.shrink();
