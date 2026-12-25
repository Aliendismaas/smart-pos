import 'package:flutter/widgets.dart';

import '../../core/l10n/l10n.dart';
import '../../core/widgets/ui/app_icons.dart';
import '../staff/staff.dart';

/// One page in the computer's left menu.
class MenuLink {
  final String _label;
  final String path;

  /// Other addresses that light this link up (pages opened from it).
  final List<String> also;

  const MenuLink(this._label, this.path, {this.also = const []});

  String get label => tr(_label);

  /// How well [location] matches: the length of the matching address, or
  /// 0. The longest match wins, so "Receive stock" beats "Inventory".
  int match(String location) {
    var best = 0;
    for (final p in [path, ...also]) {
      final hit = location == p ||
          location.startsWith(p.endsWith('/') ? p : '$p/') ||
          location.startsWith('$p?');
      if (hit && p.length > best) best = p.length;
    }
    return best;
  }
}

/// A heading of the menu: a page of its own, or a group that opens.
class MenuGroup {
  final String _label;
  final IconData icon;
  final List<MenuLink> links;

  const MenuGroup(this._label, this.icon, this.links);

  String get label => tr(_label);

  /// A group with one page opens that page straight away.
  bool get single => links.length == 1;
}

bool _can(Permission p) => StaffSession.instance.can(p);

/// The menu for the person using the app: pages they can't use are left
/// out, and so are groups with nothing left.
List<MenuGroup> desktopMenu() {
  final groups = [
    const MenuGroup('Dashboard', AppIcons.dashboard,
        [MenuLink('Dashboard', '/home')]),
    MenuGroup('Sell', AppIcons.sales, [
      const MenuLink('Sales', '/sales', also: ['/sales/receipt', '/sales/return']),
      const MenuLink('Invoices & estimates', '/invoices'),
      if (_can(Permission.viewReports))
        const MenuLink('End of day', '/end-of-day'),
    ]),
    MenuGroup('Customers', AppIcons.customers, [
      const MenuLink('Customers', '/customers'),
      const MenuLink('Reminders', '/reminders'),
      if (_can(Permission.manageShop))
        const MenuLink('Loyalty points', '/loyalty'),
    ]),
    MenuGroup('Catalogue', AppIcons.products, [
      const MenuLink('Products', '/products',
          also: ['/products/view', '/products/edit', '/products/add']),
      if (_can(Permission.manageStock))
        const MenuLink('Inventory', '/inventory'),
      const MenuLink('Catalogue', '/catalogue'),
      if (_can(Permission.manageProducts))
        const MenuLink('Print labels', '/products/labels'),
    ]),
    if (_can(Permission.manageStock))
      const MenuGroup('Purchases', AppIcons.purchases, [
        MenuLink('Receive stock', '/inventory/received',
            also: ['/inventory/receive']),
        MenuLink('Purchase orders', '/inventory/orders'),
      ]),
    MenuGroup('Money', AppIcons.wallet, [
      if (_can(Permission.manageAccounts))
        const MenuLink('Cash & bank', '/accounts'),
      if (_can(Permission.manageExpenses))
        const MenuLink('Expenses', '/expenses'),
      if (_can(Permission.viewReports))
        const MenuLink('Profit & loss', '/profit-loss'),
    ]),
    if (_can(Permission.viewReports))
      const MenuGroup('Reports', AppIcons.chart, [MenuLink('Reports', '/dashboard')]),
    MenuGroup('Team', AppIcons.team, [
      if (_can(Permission.manageStaff)) const MenuLink('Staff', '/staff'),
      if (_can(Permission.manageAttendance))
        const MenuLink('Attendance & salary', '/workers'),
      if (_can(Permission.manageStaff))
        const MenuLink('Activity log', '/activity'),
    ]),
    MenuGroup('More', AppIcons.settings, [
      if (_can(Permission.manageShop)) ...const [
        MenuLink('Shop details', '/shop'),
        MenuLink('Receipt look', '/shop/receipt'),
      ],
      const MenuLink('Receipt printer', '/settings'),
      if (_can(Permission.manageAccount)) ...const [
        MenuLink('Backup & Restore', '/backup'),
        MenuLink('Export to Excel', '/export'),
        MenuLink('Online account', '/account'),
      ],
      if (_can(Permission.manageProducts))
        const MenuLink('Recycle bin', '/recycle-bin'),
      const MenuLink('My businesses', '/businesses'),
      const MenuLink('Help & support', '/help'),
      const MenuLink('About', '/about'),
    ]),
  ];
  return [for (final g in groups) if (g.links.isNotEmpty) g];
}

/// The link [location] belongs to, if any.
MenuLink? activeLink(List<MenuGroup> menu, String location) {
  MenuLink? best;
  var score = 0;
  for (final g in menu) {
    for (final l in g.links) {
      final m = l.match(location);
      if (m > score) {
        score = m;
        best = l;
      }
    }
  }
  return best;
}
