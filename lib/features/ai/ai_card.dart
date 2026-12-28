import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_icons.dart';
import '../staff/staff.dart';

/// Whether the person may use Trezora AI: it talks about profit and
/// debts, so it is for those who see the reports.
bool canUseAi() => StaffSession.instance.can(Permission.viewReports);

/// "Trezora AI · Ask about your shop": opens the chat. [compact] in the
/// computer's side menu.
class TrezoraAiCard extends StatelessWidget {
  final bool compact;
  final VoidCallback? onTap;

  const TrezoraAiCard({super.key, this.compact = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final radius = BorderRadius.circular(compact ? 16 : 20);
    final circle = compact ? 34.0 : 38.0;
    final start = colors.isDark ? const Color(0xFF4A52C9) : colors.accent;
    final end = colors.isDark ? const Color(0xFF8C92EE) : const Color(0xFFB3B8F7);

    Widget round(IconData icon, double size, {bool filled = false}) =>
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: filled ? 0.28 : 0.12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.55)),
          ),
          child: Icon(icon, size: size * 0.46, color: Colors.white),
        );

    return Semantics(
      button: true,
      label: '${tr('Trezora AI')}. ${tr('Ask about your shop')}',
      // The glow outside the card, so it follows the round corners.
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: start.withValues(alpha: colors.isDark ? 0.35 : 0.28),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
        key: const ValueKey('ai-card'),
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [start, Color.lerp(start, end, 0.55)!, end],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.45)),
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: onTap ?? () => context.push('/ai'),
            child: Padding(
              padding: EdgeInsets.all(compact ? 14 : 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      round(AppIcons.bot, circle),
                      const Spacer(),
                      round(AppIcons.arrowUpRight, compact ? 30 : 32,
                          filled: true),
                    ],
                  ),
                  SizedBox(height: compact ? 12 : 10),
                  Text(
                    tr('Trezora AI'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 16 : 16.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr('Ask about your shop'),
                    maxLines: compact ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 13 : 12.5,
                      height: 1.3,
                      color: Colors.white.withValues(alpha: 0.92),
                    ),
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
