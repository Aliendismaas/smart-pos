import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/pos_colors.dart';
import 'motion.dart';

/// One choice or action in a [SquareTiles] row: an icon over a short name.
class SquareTile {
  final Key? key;
  final IconData icon;
  final String label;
  final bool selected;

  /// Red, for something that throws work away.
  final bool danger;
  final VoidCallback? onTap;

  const SquareTile({
    this.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.danger = false,
  });
}

/// Equal tiles side by side. When the screen is narrow or the text is large
/// they go onto two rows instead of being squeezed.
class SquareTiles extends StatelessWidget {
  final List<SquareTile> tiles;

  /// Whether one of the tiles is the current choice (read out as such).
  final bool choice;

  const SquareTiles({super.key, required this.tiles, this.choice = false});

  static const double _gap = 8;

  @override
  Widget build(BuildContext context) {
    if (tiles.isEmpty) return const SizedBox.shrink();
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(builder: (context, constraints) {
      double widthFor(int n) => (constraints.maxWidth - _gap * (n - 1)) / n;
      final n = tiles.length;
      final perRow = n > 3 && widthFor(n) < 54 * scale ? (n / 2).ceil() : n;
      final width = widthFor(perRow);
      return Column(
        children: [
          for (var start = 0; start < n; start += perRow) ...[
            if (start > 0) const SizedBox(height: _gap),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = start; i < math.min(start + perRow, n); i++) ...[
                    if (i > start) const SizedBox(width: _gap),
                    SizedBox(
                      width: width,
                      child: _TileBox(
                        key: tiles[i].key,
                        tile: tiles[i],
                        choice: choice,
                        width: width,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    });
  }
}

class _TileBox extends StatelessWidget {
  final SquareTile tile;
  final bool choice;
  final double width;

  const _TileBox({
    super.key,
    required this.tile,
    required this.choice,
    required this.width,
  });

  static const double _side = 4;

  /// The label size at which its longest word still fits on one line.
  double _labelSize(BuildContext context, TextStyle style) {
    final scaler = MediaQuery.textScalerOf(context);
    final family = DefaultTextStyle.of(context).style.merge(style);
    var widest = 0.0;
    for (final word in tile.label.split(' ')) {
      final painter = TextPainter(
        text: TextSpan(text: word, style: family),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    final room = width - _side * 2 - 3;
    final size = style.fontSize!;
    return widest <= room ? size : math.max(8, size * room / widest);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final selected = tile.selected;
    final (Color bg, Color fg, Color chip, Color icon) = selected
        ? (
            colors.accent,
            Colors.white,
            Colors.white.withValues(alpha: 0.22),
            Colors.white
          )
        : tile.danger
            ? (colors.dangerSoft, colors.danger, colors.card, colors.danger)
            : (
                colors.card,
                colors.textPrimary,
                colors.accentSoft,
                colors.accent
              );
    final style = TextStyle(
      fontSize: 13,
      height: 1.2,
      fontWeight: FontWeight.w600,
      color: fg,
    );
    return Semantics(
      button: true,
      selected: choice ? selected : null,
      child: PressScale(
        enabled: tile.onTap != null,
        scale: 0.95,
        builder: (context, onHighlight) => Material(
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.field),
            side: selected || tile.danger
                ? BorderSide.none
                : BorderSide(color: colors.border, width: 1.2),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onHighlightChanged: onHighlight,
            onTap: tile.onTap == null
                ? null
                : () {
                    Haptics.select();
                    tile.onTap!();
                  },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 74),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: _side, vertical: 10),
                // From the top, so icons line up beside two-line names.
                child: Column(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: chip,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(tile.icon, size: 17, color: icon),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      tile.label,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: style.copyWith(
                          fontSize: _labelSize(context, style)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
