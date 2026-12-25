import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../data/app_files.dart';
import '../utils/on_web.dart';

/// The photo kept at [path], decoded at [cacheWidth] pixels when given.
ImageProvider appFileImage(String path, {int? cacheWidth}) {
  final ImageProvider photo;
  if (onWeb) {
    photo = BrowserFileImage(path);
  } else {
    photo = FileImage(File(path));
  }
  return ResizeImage.resizeIfNeeded(cacheWidth, null, photo);
}

/// A photo out of the browser's storage (see [AppFiles]).
@immutable
class BrowserFileImage extends ImageProvider<BrowserFileImage> {
  final String path;

  const BrowserFileImage(this.path);

  @override
  Future<BrowserFileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
          BrowserFileImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(
        codec: _load(key, decode),
        scale: 1,
        debugLabel: path,
      );

  static Future<ui.Codec> _load(
      BrowserFileImage key, ImageDecoderCallback decode) async {
    try {
      final bytes = await AppFiles.read(key.path);
      return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } catch (_) {
      // Tried again the next time it's shown: it may be downloaded by then.
      PaintingBinding.instance.imageCache.evict(key);
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is BrowserFileImage && other.path == path;

  @override
  int get hashCode => path.hashCode;
}
