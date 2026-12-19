import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/widgets/ui/motion.dart';
import '../../../core/l10n/l10n.dart';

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
  final IconData activeIcon;

  const _NavItem(this._label, this.icon, this.activeIcon);

  String get label => tr(_label);
}

const _items = [
  _NavItem('Home', Icons.home_outlined, Icons.home_rounded),
  _NavItem('Products', Icons.inventory_2_outlined, Icons.inventory_2_rounded),
  _NavItem('Sales', Icons.receipt_long_outlined, Icons.receipt_long_rounded),
  _NavItem('Manage', Icons.grid_view_outlined, Icons.grid_view_rounded),
];

/// Floating rounded bar: Home · Products · [Scan] · Sales · Manage.
class AppNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTab;
  final VoidCallback onScan;

  static const double barHeight = 66;
  static const double scanSize = 62;

  /// How far the scan button rises above the bar.
  static const double scanRise = 14;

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
    final color = selected ? colors.accent : colors.textMuted;
    final duration = Motion.of(context, const Duration(milliseconds: 300));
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
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Indicator pill that grows out behind the selected icon.
            Stack(
              alignment: Alignment.center,
              children: [
                AnimatedContainer(
                  duration: duration,
                  curve: Motion.standard,
                  width: selected ? 52 : 24,
                  height: 30,
                  decoration: BoxDecoration(
                    color: selected
                        ? colors.accentSoft
                        : colors.accentSoft.withValues(alpha: 0),
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                ),
                AnimatedScale(
                  scale: selected ? 1.08 : 1,
                  duration: duration,
                  curve: Curves.easeOutBack,
                  child: AnimatedSwitcher(
                    duration: duration,
                    switchInCurve: Curves.easeOutBack,
                    transitionBuilder: (child, animation) => ScaleTransition(
                      scale: Tween(begin: 0.6, end: 1.0).animate(animation),
                      child: FadeTransition(opacity: animation, child: child),
                    ),
                    child: Icon(
                      selected ? item.activeIcon : item.icon,
                      key: ValueKey(selected),
                      size: 24,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: AnimatedDefaultTextStyle(
                duration: duration,
                style: TextStyle(
                  fontFamily: DefaultTextStyle.of(context).style.fontFamily,
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: color,
                ),
                child: Text(item.label, maxLines: 1),
              ),
            ),
          ],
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
        builder: (context, onHighlight) => Container(
          width: AppNavBar.scanSize,
          height: AppNavBar.scanSize,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Color(0x554953CF),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Material(
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: Ink(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF6A72F0), AppTheme.primaryColor],
                ),
              ),
              child: InkWell(
                onHighlightChanged: onHighlight,
                onTap: () {
                  Haptics.tap();
                  onTap();
                },
                child: const Icon(Icons.qr_code_scanner_rounded,
                    size: 28, color: Colors.white),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
