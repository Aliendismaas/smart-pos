import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/pos_colors.dart';
import 'app_icons.dart';
import 'motion.dart';

/// Rounded square with a tinted background behind an icon, used at the start
/// of menu rows, list items and cards.
class IconChip extends StatelessWidget {
  final IconData icon;

  /// Icon colour. Defaults to the accent.
  final Color? color;

  /// Background colour. Defaults to the accent tint.
  final Color? background;
  final double size;
  final double? iconSize;

  const IconChip({
    super.key,
    required this.icon,
    this.color,
    this.background,
    this.size = AppSize.iconChip,
    this.iconSize,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return AnimatedContainer(
      duration: Motion.of(context, Motion.medium),
      curve: Motion.standard,
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background ?? colors.accentSoft,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      alignment: Alignment.center,
      child: Icon(icon,
          size: iconSize ?? size * 0.5, color: color ?? colors.accent),
    );
  }
}

/// Circle with the first letter of a name, for items without a photo.
class LetterAvatar extends StatelessWidget {
  final String text;
  final double size;

  const LetterAvatar({super.key, required this.text, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final trimmed = text.trim();
    final letter = trimmed.isEmpty ? '?' : trimmed[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      alignment: Alignment.center,
      child: Text(
        letter,
        style: TextStyle(
          fontSize: size * 0.4,
          fontWeight: FontWeight.w700,
          color: colors.accent,
        ),
      ),
    );
  }
}

/// White rounded card on the grey page. Tappable when [onTap] is set.
class SectionCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final BorderSide? side;
  final double radius;

  const SectionCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.onTap,
    this.color,
    this.side,
    this.radius = AppRadius.card,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: side ??
          (colors.isDark ? BorderSide(color: colors.border) : BorderSide.none),
    );
    return FadeSlideIn(
      child: PressScale(
        enabled: onTap != null,
        scale: 0.985,
        builder: (context, onHighlight) => Material(
          color: color ?? colors.card,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: onTap == null
              ? Padding(padding: padding, child: child)
              : InkWell(
                  onHighlightChanged: onHighlight,
                  onTap: onTap,
                  child: Padding(padding: padding, child: child),
                ),
        ),
      ),
    );
  }
}

/// Bold heading above a group of cards, with an optional link on the right.
class SectionTitle extends StatelessWidget {
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;

  const SectionTitle(
    this.text, {
    super.key,
    this.actionLabel,
    this.onAction,
    this.padding = const EdgeInsets.fromLTRB(4, 24, 4, 12),
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return FadeSlideIn(
      offset: 8,
      child: Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: colors.textPrimary,
              ),
            ),
          ),
          if (actionLabel != null)
            InkWell(
              onTap: onAction,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Text(
                  actionLabel!,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.accent,
                  ),
                ),
              ),
            ),
        ],
      ),
      ),
    );
  }
}

/// Card holding [MenuTile]s separated by dividers that start after the icon.
class MenuGroup extends StatelessWidget {
  final List<Widget> children;

  const MenuGroup({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        items.add(Padding(
          padding: const EdgeInsets.only(
              left: 14 + AppSize.iconChip + 12, right: 14),
          child: Divider(height: 1, thickness: 1, color: colors.divider),
        ));
      }
      items.add(children[i]);
    }
    return SectionCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(mainAxisSize: MainAxisSize.min, children: items),
    );
  }
}

/// Row with an icon chip, title, optional subtitle and a trailing value,
/// widget or chevron.
class MenuTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;

  /// Short text shown before the chevron, e.g. the current setting.
  final String? value;

  /// Colour of [value] when it needs attention.
  final Color? valueColor;

  /// Replaces the chevron, e.g. a switch or a badge.
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? iconColor;
  final Color? iconBackground;
  final bool showChevron;

  const MenuTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.value,
    this.valueColor,
    this.trailing,
    this.onTap,
    this.iconColor,
    this.iconBackground,
    this.showChevron = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              IconChip(
                  icon: icon, color: iconColor, background: iconBackground),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: colors.textPrimary,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (value != null) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 130),
                  child: SwapIn(
                    alignment: Alignment.centerRight,
                    child: Text(
                      value!,
                      key: ValueKey(value),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(
                        fontSize: 14,
                        fontWeight: valueColor == null
                            ? FontWeight.w400
                            : FontWeight.w500,
                        color: valueColor ?? colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ] else if (showChevron && onTap != null) ...[
                const SizedBox(width: 8),
                Icon(AppIcons.forward, size: 18, color: colors.textMuted),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Small rounded label such as "Paid", "Low stock" or "New".
class StatusTag extends StatelessWidget {
  final String label;
  final Color color;
  final Color background;
  final IconData? icon;

  const StatusTag({
    super.key,
    required this.label,
    required this.color,
    required this.background,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: Motion.of(context, Motion.medium),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Centred icon, title, message and optional action for empty lists.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: Motion.of(context, const Duration(milliseconds: 600)),
            curve: Curves.easeOutBack,
            builder: (context, t, child) => Opacity(
              opacity: t.clamp(0.0, 1.0),
              child: Transform.scale(scale: 0.6 + 0.4 * t, child: child),
            ),
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: colors.accentSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 30, color: colors.accent),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          if (message != null) ...[
            const SizedBox(height: 6),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 14, height: 1.4, color: colors.textSecondary),
            ),
          ],
          if (action != null) ...[
            const SizedBox(height: 18),
            action!,
          ],
        ],
      ),
    );
  }
}

/// Card with a dashed outline, for something optional to add.
class DashedCard extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;
  final EdgeInsetsGeometry padding;
  final double radius;

  /// Defaults to a soft indigo.
  final Color? outline;
  final Color? color;

  const DashedCard({
    super.key,
    required this.child,
    required this.onTap,
    this.padding = const EdgeInsets.all(12),
    this.radius = AppRadius.field,
    this.outline,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return CustomPaint(
      foregroundPainter: _DashedBorderPainter(
        color: outline ?? colors.accent.withValues(alpha: 0.45),
        radius: radius,
      ),
      child: Material(
        color: color ?? Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;

  _DashedBorderPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(0.65),
        Radius.circular(radius),
      ));
    const dash = 6.0;
    const gap = 4.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(
          metric.extractPath(distance, distance + dash),
          paint,
        );
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter old) =>
      old.color != color || old.radius != radius;
}
