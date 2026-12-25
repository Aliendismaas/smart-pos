import 'package:flutter/material.dart';

import '../../../../core/widgets/app_file_image.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../domain/entities/product.dart';

/// The product's photo as a rounded square, or a box icon on a soft colour
/// when there is none (or the file is gone).
class ProductThumb extends StatelessWidget {
  final Product product;
  final double size;

  const ProductThumb({super.key, required this.product, this.size = 48});

  @override
  Widget build(BuildContext context) {
    return _Picture(
      product: product,
      width: size,
      height: size,
      radius: size * 0.3,
      placeholder: (tint) =>
          Icon(AppIcons.products, size: size * 0.42, color: tint),
    );
  }
}

/// The wide picture on top of a product card, with the name's first letter
/// when there is no photo.
class ProductCover extends StatelessWidget {
  final Product product;
  final double width;
  final double height;

  const ProductCover({
    super.key,
    required this.product,
    required this.width,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    final name = product.name.trim();
    return _Picture(
      product: product,
      width: width,
      height: height,
      radius: AppRadius.tile,
      placeholder: (tint) => ExcludeSemantics(
        child: Text(
          name.isEmpty ? '?' : name.characters.first.toUpperCase(),
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontSize: height * 0.38,
            fontWeight: FontWeight.w700,
            color: tint,
          ),
        ),
      ),
    );
  }
}

class _Picture extends StatelessWidget {
  final Product product;
  final double width;
  final double height;
  final double radius;
  final Widget Function(Color tint) placeholder;

  const _Picture({
    required this.product,
    required this.width,
    required this.height,
    required this.radius,
    required this.placeholder,
  });

  /// Each product keeps its own colour, so it is easy to find again.
  static Color _tintOf(Product product, PosColors colors) {
    final tints = [
      colors.accent,
      colors.coral,
      colors.success,
      colors.warning,
    ];
    final hash = product.name
        .trim()
        .toLowerCase()
        .codeUnits
        .fold(0, (int h, c) => (h * 31 + c) & 0x3fffffff);
    return tints[hash % tints.length];
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final corners = BorderRadius.circular(radius);

    Widget empty() {
      final tint = _tintOf(product, colors);
      return Container(
        width: width,
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: corners,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              tint.withValues(alpha: colors.isDark ? 0.24 : 0.18),
              tint.withValues(alpha: colors.isDark ? 0.10 : 0.08),
            ],
          ),
        ),
        child: placeholder(tint),
      );
    }

    final path = product.imagePath;
    if (path == null || path.isEmpty) return empty();

    // A cut-out (transparent PNG) is shown whole on a white tile; a normal
    // photo fills its space.
    final cutOut = path.endsWith('.png');
    final inset = cutOut ? height * 0.06 : 0.0;
    final pixels = (width * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipRRect(
      borderRadius: corners,
      child: Image(
        image: appFileImage(path, cacheWidth: pixels),
        width: width,
        height: height,
        fit: cutOut ? BoxFit.contain : BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => empty(),
        frameBuilder: (_, image, frame, now) => frame == null && !now
            // Still loading: no blank hole in the meantime.
            ? empty()
            : cutOut
                ? Container(
                    width: width,
                    height: height,
                    color: Colors.white,
                    padding: EdgeInsets.all(inset),
                    child: image,
                  )
                : image,
      ),
    );
  }
}
