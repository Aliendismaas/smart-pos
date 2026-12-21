import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/pos_colors.dart';
import 'motion.dart';

/// A square with an outline icon, and its name underneath.
class QuickAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const QuickAction(
      {super.key, required this.icon, required this.label, required this.onTap});

  static const double _size = 58;

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Semantics(
      button: true,
      child: PressScale(
        scale: 0.94,
        builder: (context, onHighlight) => GestureDetector(
          // The name can be tapped too.
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(
            children: [
              SizedBox.square(
                dimension: _size,
                child: Material(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(AppRadius.field + 2),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onTap,
                    onHighlightChanged: onHighlight,
                    child: Icon(icon, size: 27, color: colors.accent),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.25,
                  letterSpacing: -0.1,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
