import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_subject_segmentation/google_mlkit_subject_segmentation.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:uuid/uuid.dart';
import '../../../core/data/app_files.dart';
import '../../../core/utils/on_web.dart';
import '../../../core/data/hive_database.dart';
import '../../../core/l10n/l10n.dart';

/// Why a background couldn't be removed.
enum CutoutProblem {
  /// Nothing that looks like a product was found in the photo.
  noProduct,

  /// Google's model is still being downloaded to the phone (needs internet
  /// once).
  notReady,

  /// Anything else.
  failed,
}

/// A cut-out product photo, or why there is none.
class CutoutResult {
  final String? path;
  final CutoutProblem? problem;

  const CutoutResult.done(String this.path) : problem = null;
  const CutoutResult.failed(CutoutProblem this.problem) : path = null;

  bool get ok => path != null;
}

/// Cropping and background removal for product photos. Both run on the
/// phone: cropping with uCrop, background removal with Google ML Kit
/// subject segmentation (model delivered by Google Play services, then
/// offline).
abstract final class PhotoTools {
  /// Shows the crop screen (square). Returns the cropped file, or null when
  /// cancelled. Replaced in tests.
  static Future<String?> Function(String path) crop = _crop;

  /// Cuts the product out of the photo at [path]. Replaced in tests.
  static Future<CutoutResult> Function(String path) removeBackground =
      _removeBackground;

  @visibleForTesting
  static void reset() {
    crop = _crop;
    removeBackground = _removeBackground;
  }

  /// Cutting out the product needs the phone's own software.
  static bool get canRemoveBackground => !onComputer;

  static Future<String?> _crop(String path) async {
    final cropped = await ImageCropper().cropImage(
      sourcePath: path,
      aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
      maxWidth: 1200,
      maxHeight: 1200,
      compressFormat: ImageCompressFormat.jpg,
      compressQuality: 85,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: tr('Crop photo'),
          toolbarColor: const Color(0xFFFFFFFF),
          toolbarWidgetColor: const Color(0xFF1F1F1F),
          statusBarLight: true,
          navBarLight: true,
          backgroundColor: const Color(0xFFFFFFFF),
          activeControlsWidgetColor: const Color(0xFF4A55D1),
          cropFrameColor: const Color(0xFFFFFFFF),
          cropGridColor: const Color(0xCCFFFFFF),
          initAspectRatio: CropAspectRatioPreset.square,
          lockAspectRatio: true,
          hideBottomControls: false,
        ),
      ],
    );
    return cropped?.path;
  }

  static Future<CutoutResult> _removeBackground(String path) async {
    final segmenter = SubjectSegmenter(
      options: SubjectSegmenterOptions(
        enableForegroundBitmap: true,
        enableForegroundConfidenceMask: false,
        enableMultipleSubjects: SubjectResultOptions(
          enableConfidenceMask: false,
          enableSubjectBitmap: false,
        ),
      ),
    );
    try {
      final result =
          await segmenter.processImage(InputImage.fromFilePath(path));
      final foreground = result.foregroundBitmap;
      if (foreground == null) {
        return const CutoutResult.failed(CutoutProblem.noProduct);
      }
      final png = await tidyCutout(foreground);
      if (png == null) {
        return const CutoutResult.failed(CutoutProblem.noProduct);
      }
      return CutoutResult.done(await savePhoto(png, 'png'));
    } on PlatformException catch (e) {
      final text = '${e.message} ${e.details}'.toLowerCase();
      debugPrint('Background removal: ${e.code} ${e.message}');
      return CutoutResult.failed(
          text.contains('download') || text.contains('module')
              ? CutoutProblem.notReady
              : CutoutProblem.failed);
    } catch (e) {
      debugPrint('Background removal: $e');
      return const CutoutResult.failed(CutoutProblem.failed);
    } finally {
      try {
        await segmenter.close();
      } catch (_) {}
    }
  }

  /// Saves [bytes] as a new product photo and returns its path.
  static Future<String> savePhoto(List<int> bytes, String extension) async {
    final docs = await HiveDatabase.businessDirectory();
    final path =
        '${docs.path}/product_photos/${const Uuid().v4()}.$extension';
    await AppFiles.write(path, bytes);
    return path;
  }

  /// Trims the empty (transparent) space around a cut-out and centres it
  /// on a square with a small margin, at most [maxSide] pixels. Returns
  /// null when almost nothing is left (no product found).
  static Future<Uint8List?> tidyCutout(Uint8List png,
      {int maxSide = 800}) async {
    final codec = await ui.instantiateImageCodec(png);
    final image = (await codec.getNextFrame()).image;
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return null;
      final w = image.width;
      final h = image.height;
      var left = w, top = h, right = -1, bottom = -1, solid = 0;
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          if (data.getUint8((y * w + x) * 4 + 3) > 40) {
            solid++;
            if (x < left) left = x;
            if (x > right) right = x;
            if (y < top) top = y;
            if (y > bottom) bottom = y;
          }
        }
      }
      if (right < 0 || solid < w * h * 0.015) return null;

      final box = ui.Rect.fromLTRB(
          left.toDouble(), top.toDouble(), right + 1.0, bottom + 1.0);
      final side = math.max(box.width, box.height) * 1.12;
      final out = math.min(maxSide, side.round());
      final scale = out / side;
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final dst = ui.Rect.fromCenter(
        center: ui.Offset(out / 2, out / 2),
        width: box.width * scale,
        height: box.height * scale,
      );
      canvas.drawImageRect(
          image, box, dst, ui.Paint()..filterQuality = FilterQuality.high);
      final picture = recorder.endRecording();
      final result = await picture.toImage(out, out);
      picture.dispose();
      try {
        final bytes = await result.toByteData(format: ui.ImageByteFormat.png);
        return bytes?.buffer.asUint8List();
      } finally {
        result.dispose();
      }
    } finally {
      image.dispose();
    }
  }
}
