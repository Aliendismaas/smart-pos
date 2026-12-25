import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/pos_colors.dart';
import '../../../core/widgets/ui/app_icons.dart';
import '../../../core/widgets/ui/motion.dart';
import '../../../core/l10n/l10n.dart';
import '../../desktop/desktop_frame.dart';

/// Frame around the four main tabs: the floating bottom bar with the raised
/// scan button in the middle.
///
/// The body extends behind the bar, so tab pages add
/// `MediaQuery.paddingOf(context).bottom` to the end of their lists.
class AppShell extends StatelessWidget {
  final StatefulNavigationShell navigationShell;

  const AppShell({super.key, required this.navigationShell});

  /// Extra bottom space a tab page needs so its content and buttons clear
  /// the floating bar. Zero on screens outside the shell.
  static double barInset(BuildContext context) {
    final extra = MediaQuery.paddingOf(context).bottom -
        MediaQuery.viewPaddingOf(context).bottom;
    return extra > 0 ? extra : 0;
  }

  void _onTab(int index) {
    if (index != navigationShell.currentIndex) Haptics.select();
    navigationShell.goBranch(
      index,
      // Tapping the current tab again returns it to its first screen.
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    // On a computer the left menu does the bottom bar's job.
    if (DesktopScope.of(context)) return Scaffold(body: navigationShell);
    final onHome = navigationShell.currentIndex == 0;
    return PopScope(
      // Back on another tab returns to Home; back on Home leaves the app.
      canPop: onHome,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) navigationShell.goBranch(0);
      },
      child: Scaffold(
        extendBody: true,
        body: navigationShell,
        bottomNavigationBar: AppNavBar(
          currentIndex: navigationShell.currentIndex,
          onTab: _onTab,
          onScan: () => context.push('/scan'),
        ),
      ),
    );
  }
}

class _NavItem {
  final String _label;
  final IconData icon;

  const _NavItem(this._label, this.icon);

  String get label => tr(_label);
}

const _items = [
  _NavItem('Home', AppIcons.home),
  _NavItem('Products', AppIcons.products),
  _NavItem('Sales', AppIcons.sales),
  _NavItem('Manage', AppIcons.manage),
];

/// Floating rounded bar: Home · Products · [Scan] · Sales · Manage.
class AppNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTab;
  final VoidCallback onScan;

  static const double barHeight = 66;
  static const double scanSize = 60;

  /// How far the scan button rises above the bar.
  static const double scanRise = 12;

  const AppNavBar({
    super.key,
    required this.currentIndex,
    required this.onTab,
    required this.onScan,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    Widget item(int index) => Expanded(
          child: _NavButton(
            item: _items[index],
            selected: currentIndex == index,
            onTap: () => onTab(index),
          ),
        );

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 10 + bottomInset),
      child: SizedBox(
        height: barHeight + scanRise,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.bottomCenter,
          children: [
            Container(
              height: barHeight,
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(barHeight / 2),
                border: colors.isDark ? Border.all(color: colors.border) : null,
                boxShadow: [
                  BoxShadow(
                    color: colors.shadow,
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  item(0),
                  item(1),
                  const SizedBox(width: scanSize + 12),
                  item(2),
                  item(3),
                ],
              ),
            ),
            Positioned(
              top: 0,
              child: _ScanButton(onTap: onScan),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;

  const _NavButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 36,
        highlightShape: BoxShape.rectangle,
        highlightColor: Colors.transparent,
        // Only the colour shows which tab is open.
        child: TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: selected ? colors.accent : colors.textMuted),
          duration: Motion.of(context, const Duration(milliseconds: 220)),
          curve: Motion.standard,
          builder: (context, color, _) => Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(item.icon, size: 24, color: color),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  item.label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.2,
                    letterSpacing: 0,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScanButton extends StatelessWidget {
  final VoidCallback onTap;

  const _ScanButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr('Scan & sell'),
      child: PressScale(
        scale: 0.9,
        builder: (context, onHighlight) => SizedBox.square(
          dimension: AppNavBar.scanSize,
          child: Material(
            color: PosColors.of(context).accent,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onHighlightChanged: onHighlight,
              onTap: () {
                Haptics.tap();
                onTap();
              },
              child: const Icon(AppIcons.scan, size: 30, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}
