import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../core/widgets/ui/app_ui.dart';
import '../../domain/entities/product.dart';

/// The product's photo, or its first letter when it has none (or the file
/// is gone).
class ProductThumb extends StatelessWidget {
  final Product product;
  final double size;

  const ProductThumb({super.key, required this.product, this.size = 48});

  @override
  Widget build(BuildContext context) {
    final letter = LetterAvatar(text: product.name, size: size);
    final path = product.imagePath;
    if (path == null || path.isEmpty) return letter;
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.3),
      child: Image.file(
        File(path),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: pixels,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => letter,
      ),
    );
  }
}
