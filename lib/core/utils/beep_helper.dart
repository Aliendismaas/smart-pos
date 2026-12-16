import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

/// Generates a short sine-wave WAV beep in memory — no asset file needed.
Uint8List buildBeepWav({
  int sampleRate = 44100,
  double frequency = 880.0,
  int durationMs = 120,
  double amplitude = 0.6,
}) {
  final numSamples = sampleRate * durationMs ~/ 1000;
  final samples = Int16List(numSamples);
  final fadeLen = (numSamples * 0.08).round().clamp(1, numSamples);

  for (int i = 0; i < numSamples; i++) {
    final t = i / sampleRate;
    final fade = i < fadeLen
        ? i / fadeLen
        : i > numSamples - fadeLen
            ? (numSamples - i) / fadeLen
            : 1.0;
    samples[i] = (32767 * amplitude * math.sin(2 * math.pi * frequency * t) * fade)
        .round()
        .clamp(-32768, 32767);
  }

  final dataSize = numSamples * 2;
  final header = ByteData(44);

  void str(int o, String s) {
    for (int i = 0; i < s.length; i++) {
      header.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  header.setUint32(4, 36 + dataSize, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little); // PCM
  header.setUint16(22, 1, Endian.little); // mono
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate * 2, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  str(36, 'data');
  header.setUint32(40, dataSize, Endian.little);

  final wav = Uint8List(44 + dataSize);
  wav.setAll(0, header.buffer.asUint8List());
  wav.setAll(44, samples.buffer.asUint8List());
  return wav;
}

/// Creates an [AudioPlayer] pre-configured to never steal audio focus,
/// so it never conflicts with the camera pipeline.
AudioPlayer createBeepPlayer() {
  final player = AudioPlayer();
  player.setAudioContext(AudioContext(
    android: const AudioContextAndroid(
      isSpeakerphoneOn: false,
      stayAwake: false,
      contentType: AndroidContentType.sonification,
      usageType: AndroidUsageType.notificationEvent,
      audioFocus: AndroidAudioFocus.none,
    ),
    iOS: AudioContextIOS(
      category: AVAudioSessionCategory.ambient,
    ),
  ));
  return player;
}
