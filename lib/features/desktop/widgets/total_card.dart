import 'package:flutter/material.dart';

import '../../../core/theme/pos_colors.dart';

/// Totals side by side: four in a row, two by two when narrow.
class TotalGrid extends StatelessWidget {
  final List<Widget> children;

  const TotalGrid({super.key, required this.children});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        const gap = 16.0;
        final perRow = box.maxWidth >= 600 ? children.length : 2;
        final width = (box.maxWidth - gap * (perRow - 1)) / perRow;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final c in children) SizedBox(width: width, child: c),
          ],
        );
      });
}

/// A total with its icon; [tinted] washes the card in [color] (an alert,
/// or the first card).
class TotalCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final String? note;
  final Color color;
  final bool tinted;
  final VoidCallback? onTap;

  const TotalCard({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.color,
    this.note,
    this.tinted = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = tinted
        ? Color.alphaBlend(
            color.withValues(alpha: dark ? 0.22 : 0.10), colors.card)
        : colors.card;
    return Material(
      color: fill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
            color: tinted ? color.withValues(alpha: 0.25) : colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            // A soft circle in the corner, as on the dashboard plan card.
            Positioned(
              right: -40,
              top: -30,
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: dark ? 0.08 : 0.05),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration:
                            BoxDecoration(color: color, shape: BoxShape.circle),
                        child: Icon(icon, size: 18, color: Colors.white),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                        color: tinted && color != colors.accent
                            ? color
                            : colors.textPrimary,
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 18,
                    child: note == null
                        ? null
                        : Text(note!,
                            style: TextStyle(
                                fontSize: 12.5, color: colors.textMuted)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

