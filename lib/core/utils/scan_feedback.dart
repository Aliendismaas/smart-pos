import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_vibrate/flutter_vibrate.dart';

import 'on_web.dart';
import 'windows_beep.dart';

/// The beep and buzz after a scan. Never throws: a phone that can't beep,
/// or a browser that can't buzz, must not lose the scanned product.
/// [player] is null in the Windows app, which has its own way to beep.
Future<void> scanFeedback(AudioPlayer? player, Uint8List beep) async {
  Future<void> quietly(Future<void> Function() work) async {
    try {
      await work();
    } catch (_) {}
  }

  await Future.wait([
    if (player == null)
      quietly(() async => windowsBeep(beep))
    else
      quietly(() => player.play(BytesSource(beep, mimeType: 'audio/wav'))),
    if (!onComputer)
      quietly(() async {
        if (await Vibrate.canVibrate) Vibrate.feedback(FeedbackType.success);
      }),
  ]);
}
