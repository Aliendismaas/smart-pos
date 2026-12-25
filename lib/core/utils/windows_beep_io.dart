import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _PlaySoundC = Int32 Function(Pointer<Uint8>, Pointer<Void>, Uint32);
typedef _PlaySound = int Function(Pointer<Uint8>, Pointer<Void>, int);

const _async = 0x0001, _noDefault = 0x0002, _memory = 0x0004;

_PlaySound? _play;

/// Windows plays from this memory after the call returns, so each sound is
/// copied once and never freed.
final Map<Uint8List, Pointer<Uint8>> _sounds = Map.identity();

/// Plays a WAV with Windows' own player. The audio plugin used on phones
/// talks to the app from the wrong thread there, which can crash it.
void windowsBeep(Uint8List wav) {
  if (Platform.environment.containsKey('FLUTTER_TEST')) return;
  final play = _play ??= DynamicLibrary.open('winmm.dll')
      .lookupFunction<_PlaySoundC, _PlaySound>('PlaySoundW');
  final sound = _sounds[wav] ??= malloc<Uint8>(wav.length)
    ..asTypedList(wav.length).setAll(0, wav);
  play(sound, nullptr, _async | _noDefault | _memory);
}
