import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/pos_colors.dart';
import 'app_icons.dart';
import 'motion.dart';
import '../../../core/l10n/l10n.dart';

enum AppButtonStyle {
  /// Filled indigo, for the main action.
  primary,

  /// White with a thin border, for the second action.
  secondary,

  /// Indigo tint with indigo text, for low-emphasis actions.
  tonal,

  /// Filled red, for destructive confirmations.
  danger,

  /// Red tint with red text, e.g. "Delete account".
  dangerTonal,

  /// Filled coral, for putting something in the cart.
  coral,
}

/// Rounded full-width button used across the app.
class AppButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final AppButtonStyle style;

  /// Fills the available width when true.
  final bool expand;
  final double height;

  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.style = AppButtonStyle.primary,
    this.expand = true,
    this.height = AppSize.button,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final (Color bg, Color fg, BorderSide side) = switch (style) {
      AppButtonStyle.primary => (
          AppTheme.primaryColor,
          Colors.white,
          BorderSide.none
        ),
      AppButtonStyle.secondary => (
          colors.card,
          colors.accent,
          BorderSide(color: colors.border)
        ),
      AppButtonStyle.tonal => (
          colors.accentSoft,
          colors.accent,
          BorderSide.none
        ),
      AppButtonStyle.danger => (
          AppTheme.errorColor,
          Colors.white,
          BorderSide.none
        ),
      AppButtonStyle.dangerTonal => (
          colors.dangerSoft,
          colors.danger,
          BorderSide.none
        ),
      AppButtonStyle.coral => (
          AppTheme.coralColor,
          Colors.white,
          BorderSide.none
        ),
    };
    final disabled = onPressed == null;

    final content = Row(
      key: ValueKey('$label${icon?.codePoint}'),
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 20, color: fg),
          const SizedBox(width: 8),
        ],
        // A long label gets a little smaller instead of being cut off.
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ),
      ],
    );

    final strong = style == AppButtonStyle.primary ||
        style == AppButtonStyle.coral ||
        style == AppButtonStyle.danger;
    final button = PressScale(
      enabled: !disabled,
      scale: 0.97,
      builder: (context, onHighlight) => AnimatedOpacity(
        opacity: disabled ? 0.5 : 1,
        duration: Motion.of(context, Motion.medium),
        child: Material(
          color: bg,
          shape: StadiumBorder(side: side),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onHighlightChanged: onHighlight,
            onTap: onPressed == null
                ? null
                : () {
                    if (strong) Haptics.tap();
                    onPressed!();
                  },
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: height),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: SwapIn(alignment: Alignment.center, child: content),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

class PillOption<T> {
  final T value;
  final String label;
  final IconData? icon;

  const PillOption(this.value, this.label, {this.icon});
}

/// Two or three equal segments in a rounded track; the selected one is a
/// filled indigo pill (e.g. Retail / Invoice, Monthly / Daily).
class PillToggle<T> extends StatelessWidget {
  final List<PillOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;

  /// Track colour. Defaults to the card colour (for grey pages); use
  /// [PosColors.stepperBg] when the toggle sits on a card.
  final Color? trackColor;

  const PillToggle({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.trackColor,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final index = options.indexWhere((o) => o.value == value);
    final n = options.length;
    final duration = Motion.of(context, const Duration(milliseconds: 320));
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: trackColor ?? colors.card,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: trackColor == null && colors.isDark
            ? Border.all(color: colors.border)
            : null,
      ),
      child: Stack(
        children: [
          // The selected pill slides between the options.
          if (index >= 0)
            Positioned.fill(
              child: AnimatedAlign(
                alignment: Alignment(n == 1 ? 0 : -1 + 2 * index / (n - 1), 0),
                duration: duration,
                curve: Motion.standard,
                child: FractionallySizedBox(
                  widthFactor: 1 / n,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppTheme.primaryColor,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.primaryColor.withValues(alpha: 0.25),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Row(
            children: [
              for (final option in options)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: option.value == value,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (option.value != value) Haptics.select();
                        onChanged(option.value);
                      },
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 40),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        alignment: Alignment.center,
                        child: TweenAnimationBuilder<Color?>(
                          tween: ColorTween(
                            end: option.value == value
                                ? Colors.white
                                : colors.textSecondary,
                          ),
                          duration: duration,
                          builder: (context, color, _) => Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (option.icon != null) ...[
                                Icon(option.icon, size: 18, color: color),
                                const SizedBox(width: 6),
                              ],
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    option.label,
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: option.value == value
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: color,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Rounded search box with a clear button and an optional scan button.
class AppSearchField extends StatefulWidget {
  final TextEditingController? controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onScan;
  final bool autofocus;

  /// Grey fill for use inside white cards and sheets.
  final bool onCard;

  const AppSearchField({
    super.key,
    this.controller,
    required this.hint,
    this.onChanged,
    this.onScan,
    this.autofocus = false,
    this.onCard = false,
  });

  @override
  State<AppSearchField> createState() => _AppSearchFieldState();
}

class _AppSearchFieldState extends State<AppSearchField> {
  late final TextEditingController _controller =
      widget.controller ?? TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onText);
  }

  @override
  void dispose() {
    _controller.removeListener(_onText);
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  void _onText() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final fill = widget.onCard ? colors.stepperBg : colors.card;
    final radius =
        BorderRadius.circular(widget.onCard ? AppRadius.pill : AppRadius.field);
    final border = OutlineInputBorder(
      borderRadius: radius,
      borderSide:
          widget.onCard ? BorderSide.none : BorderSide(color: colors.border),
    );
    return TextField(
      controller: _controller,
      autofocus: widget.autofocus,
      onChanged: widget.onChanged,
      textInputAction: TextInputAction.search,
      style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          letterSpacing: 0,
          color: colors.textPrimary),
      decoration: InputDecoration(
        hintText: widget.hint,
        hintStyle: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w400,
            letterSpacing: 0,
            color: colors.textMuted),
        filled: true,
        fillColor: fill,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 15),
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 15, right: 9),
          child: Icon(AppIcons.search, color: colors.textMuted, size: 21),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 45),
        suffixIcon: _controller.text.isNotEmpty
            ? IconButton(
                tooltip: tr('Clear search'),
                icon: Icon(AppIcons.close,
                    color: colors.textSecondary, size: 20),
                onPressed: () {
                  _controller.clear();
                  widget.onChanged?.call('');
                },
              )
            : widget.onScan == null
                ? null
                : IconButton(
                    tooltip: tr('Scan barcode'),
                    icon: Icon(AppIcons.scan,
                        color: colors.accent, size: 22),
                    onPressed: widget.onScan,
                  ),
        border: border,
        enabledBorder: border,
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: colors.accent, width: 1.4),
        ),
      ),
    );
  }
}

/// Large left-aligned title with round action buttons, for the top of each
/// bottom-bar tab (no back button).
class TabHeader extends StatelessWidget {
  final String title;
  final List<Widget> actions;

  /// Replaces the title text, e.g. a shop badge on Home.
  final Widget? leading;

  const TabHeader({
    super.key,
    required this.title,
    this.actions = const [],
    this.leading,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.page, 6, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: leading ??
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppSize.pageTitle,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    color: colors.textPrimary,
                  ),
                ),
          ),
          for (final action in actions) ...[
            const SizedBox(width: 8),
            action,
          ],
        ],
      ),
    );
  }
}

/// Round icon button for [TabHeader]: white, [tonal] (soft indigo), or
/// filled indigo for the main action ("Add").
class HeaderAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool filled;
  final bool tonal;

  /// Small count shown on the top-right (e.g. alerts).
  final int badge;

  /// Icon colour, when it isn't the usual one (e.g. red to delete).
  final Color? color;

  const HeaderAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.filled = false,
    this.tonal = false,
    this.badge = 0,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final button = Tooltip(
      message: tooltip,
      child: PressScale(
        enabled: onPressed != null,
        scale: 0.9,
        builder: (context, onHighlight) => Material(
          color: filled
              ? AppTheme.primaryColor
              : tonal
                  ? colors.accentSoft
                  : colors.card,
          shape: CircleBorder(
            side: !filled && !tonal && colors.isDark
                ? BorderSide(color: colors.border)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onHighlightChanged: onHighlight,
            onTap: onPressed,
            child: SizedBox(
              width: AppSize.headerAction,
              height: AppSize.headerAction,
              child: Icon(icon,
                  size: 22,
                  color: color ??
                      (filled
                          ? Colors.white
                          : tonal
                              ? colors.accent
                              : colors.textPrimary)),
            ),
          ),
        ),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        button,
        Positioned(
          top: -2,
          right: -2,
          // Taps on the count are for the button under it.
          child: IgnorePointer(
            child: AnimatedScale(
            scale: badge > 0 ? 1 : 0,
            duration: Motion.of(context, Motion.medium),
            curve: badge > 0 ? Curves.easeOutBack : Curves.easeIn,
            child: badge <= 0
                ? const SizedBox(width: 18, height: 18)
                : Container(
            constraints: const BoxConstraints(minWidth: 18),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: colors.danger,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: colors.panel, width: 2),
            ),
            child: Text(
              badge > 99 ? '99+' : '$badge',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w700),
            ),
          ),
          ),
          ),
        ),
      ],
    );
  }
}

/// Indigo gradient card for the headline number of a screen.
class HeroCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const HeroCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.xl),
  });

  @override
  Widget build(BuildContext context) {
    return FadeSlideIn(
      child: Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.card + 2),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF4F59D6), AppTheme.primaryDeep],
        ),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: child,
      ),
      ),
    );
  }
}

/// Translucent tile inside a [HeroCard]: icon, value, label.
class HeroStatTile extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;

  const HeroStatTile({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(AppRadius.tile),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Colors.white.withValues(alpha: 0.85)),
          const SizedBox(height: 8),
          // Tiles next to each other stay the same height when one has a
          // long value or label.
          SizedBox(
            height: MediaQuery.textScalerOf(context).scale(18) * 1.25,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: SwapIn(
                child: Text(
                  value,
                  key: ValueKey(value),
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          SizedBox(
            height: MediaQuery.textScalerOf(context).scale(13) * 1.3,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.white.withValues(alpha: 0.8),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Small translucent pill inside a [HeroCard], e.g. "Today ▾" or a status.
class HeroPill extends StatelessWidget {
  final String label;
  final IconData? trailingIcon;
  final VoidCallback? onTap;

  const HeroPill({
    super.key,
    required this.label,
    this.trailingIcon,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return PressScale(
      enabled: onTap != null,
      builder: (context, onHighlight) => Material(
      color: Colors.white.withValues(alpha: 0.16),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onHighlightChanged: onHighlight,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
              if (trailingIcon != null) ...[
                const SizedBox(width: 4),
                Icon(trailingIcon, size: 18, color: Colors.white),
              ],
            ],
          ),
        ),
      ),
      ),
    );
  }
}
