import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/widgets/ui/motion.dart';
import '../../../../core/l10n/l10n.dart';

/// − qty + control. At quantity 1 the minus turns into a red bin, since
/// tapping it removes the item.
class QuantityStepper extends StatelessWidget {
  final double quantity;
  final PosColors colors;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;

  const QuantityStepper({
    super.key,
    required this.quantity,
    required this.colors,
    required this.onIncrement,
    required this.onDecrement,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: colors.stepperBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StepButton(
            // At 1 the minus removes the line, so show that clearly.
            icon: quantity > 1
                ? Icons.remove_rounded
                : Icons.delete_outline_rounded,
            tooltip: quantity > 1 ? tr('One less') : tr('Remove item'),
            color: quantity > 1 ? colors.textSecondary : AppTheme.errorColor,
            onTap: onDecrement,
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 30),
            child: RollingCount(
              value: quantity,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: colors.textPrimary,
              ),
            ),
          ),
          _StepButton(
            icon: Icons.add_rounded,
            tooltip: tr('One more'),
            color: colors.accent,
            onTap: onIncrement,
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  const _StepButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: () {
          Haptics.select();
          onTap();
        },
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 36,
          height: 36,
          child: AnimatedSwitcher(
            duration: Motion.of(context, Motion.medium),
            transitionBuilder: (child, animation) => ScaleTransition(
              scale: animation,
              child: FadeTransition(opacity: animation, child: child),
            ),
            child: Icon(icon, key: ValueKey(icon), size: 19, color: color),
          ),
        ),
      ),
    );
  }
}
