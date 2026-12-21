import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shared helpers for layout tests of the redesigned screens.
///
/// Without SCREENSHOT_DIR the tests use Flutter's square test font, which
/// is wider than Inter, so a layout that fits here fits on phones. To also
/// save screenshots with the real Inter font run e.g.:
///   flutter test test/app_shell_test.dart --dart-define=SCREENSHOT_DIR=<dir>
const screenshotDir = String.fromEnvironment('SCREENSHOT_DIR');

/// Screen sizes every redesigned screen must fit.
final layoutCases = [
  (name: 'small', size: const Size(320, 640), dark: false, scale: 1.0),
  (name: 'phone_light', size: const Size(360, 800), dark: false, scale: 1.0),
  (name: 'phone_dark', size: const Size(360, 800), dark: true, scale: 1.0),
  (name: 'large_text', size: const Size(360, 800), dark: false, scale: 1.3),
];

/// Loads Inter (bundled in assets/fonts) and the Material icon font, only
/// when screenshots are wanted.
Future<void> loadAppFonts() async {
  if (screenshotDir.isEmpty) return;
  Future<ByteData> read(String path) async =>
      ByteData.sublistView(await File(path).readAsBytes());

  final inter = FontLoader('Inter');
  for (final weight in [
    'Regular',
    'Medium',
    'SemiBold',
    'Bold',
    'ExtraBold',
  ]) {
    inter.addFont(read('assets/fonts/Inter-$weight.ttf'));
  }
  await inter.load();
  await (FontLoader('Lucide')..addFont(read('assets/fonts/Lucide.ttf')))
      .load();

  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  await (FontLoader('MaterialIcons')
        ..addFont(read(
            '$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf')))
      .load();
}

/// Sets the test screen size, text scale and phone-like insets.
void setScreen(WidgetTester tester, Size size, double textScale) {
  tester.view
    ..physicalSize = size * 3
    ..devicePixelRatio = 3
    ..padding = const FakeViewPadding(top: 24 * 3, bottom: 16 * 3);
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void _repaintAll(WidgetTester tester) {
  void visit(RenderObject node) {
    node.markNeedsPaint();
    node.visitChildren(visit);
  }

  for (final view in tester.binding.renderViews) {
    visit(view);
  }
}

/// Saves what is inside the [RepaintBoundary] with [key] as `<name>.png`.
Future<void> screenshot(WidgetTester tester, GlobalKey key, String name) async {
  if (screenshotDir.isEmpty) return;
  // Tests draw shadows without blur; screenshots should look like the
  // phone, so paint once with real shadows and switch back afterwards.
  debugDisableShadows = false;
  _repaintAll(tester);
  await tester.pump();
  try {
    await _capture(tester, key, name);
  } finally {
    debugDisableShadows = true;
    _repaintAll(tester);
    await tester.pump();
  }
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final render =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$screenshotDir/$name.png')
        .writeAsBytes(png!.buffer.asUint8List());
  });
}

/// Fails with the overflow message if a layout error was reported.
void expectNoOverflow(WidgetTester tester, String where) {
  final error = tester.takeException();
  if (error != null) debugPrint(error.toString());
  expect(error, isNull, reason: 'layout error at $where');
}
