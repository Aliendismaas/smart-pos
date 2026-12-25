import 'package:billing_app/core/services/google_auth.dart';
import 'package:billing_app/core/theme/app_theme.dart';
import 'package:billing_app/core/utils/on_web.dart';
import 'package:billing_app/core/widgets/barcode_keys.dart';
import 'package:billing_app/features/account/google_button.dart';
import 'package:billing_app/features/product/presentation/photo_tools.dart';
import 'package:billing_app/features/subscription/connect_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ui_harness.dart';

/// The Windows app's side, tried here with [onWindows] on.

const _digits = [
  LogicalKeyboardKey.digit0,
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
];

/// What a USB scanner does: types the code, then Enter.
Future<void> scan(WidgetTester tester, String code) async {
  for (final d in code.split('')) {
    await tester.sendKeyEvent(_digits[int.parse(d)], character: d);
  }
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pump();
}

void main() {
  setUp(() => onWindows = true);
  tearDown(() => onWindows = false);

  testWidgets('a USB scanner is heard anywhere but in a text field',
      (tester) async {
    final codes = <String>[];
    var pressed = 0;
    final field = TextEditingController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: BarcodeKeys(
          onCode: codes.add,
          child: Column(children: [
            TextButton(
                autofocus: true,
                onPressed: () => pressed++,
                child: const Text('Button')),
            TextField(controller: field),
            Builder(
              builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => const AlertDialog(title: Text('Top'))),
                  child: const Text('Open')),
            ),
          ]),
        ),
      ),
    ));
    await tester.pump();

    await scan(tester, '6294015113075');
    expect(codes, ['6294015113075']);
    // Its Enter must not press the button that has the focus.
    expect(pressed, 0);

    // Enter alone, by a person, still presses it.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(pressed, 1);

    // A busy app hears some keys late, and some without their character.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit6, character: '6');
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0, character: '');
    await scan(tester, '012');
    expect(codes.removeLast(), '60012');

    await tester.tap(find.byType(TextField));
    await tester.pump();
    await scan(tester, '111222');
    expect(codes, hasLength(1));

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await scan(tester, '111222');
    expect(codes, hasLength(1), reason: 'a dialog is on top');
  });

  test('what only a phone has is off; Google goes through the browser', () {
    expect(onComputer, isTrue);
    expect(GoogleAuth.available, isTrue);
    expect(PhotoTools.canRemoveBackground, isFalse);
  });

  testWidgets('sign-in offers Google and email', (tester) async {
    await loadAppFonts();
    setScreen(tester, const Size(1360, 820), 1);
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme, home: const ConnectAccountPage()));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(GoogleButton), findsOneWidget);
    expect(find.text('Sign in with email instead'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
