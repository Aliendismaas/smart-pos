import 'package:flutter/material.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/widgets/ui/app_icons.dart';
import '../../billing/presentation/bloc/billing_bloc.dart';
import '../desktop_sidebar.dart';

/// The bill being made now, in a list of bill tabs. Every other tab is the
/// id of a held bill.
const currentBill = '';

/// The tabs in the order they were opened: held bills are kept in the cart
/// logic (newest last), so the page keeps its own order, and a bill keeps
/// its place when another one is picked.
List<String> firstTabs(BillingState billing) => [
      for (final h in billing.heldCarts) h.id,
      currentBill,
    ];

/// The tabs after the cart went from [before] to [after].
List<String> nextTabs(
    List<String> tabs, BillingState before, BillingState after) {
  final was = {for (final h in before.heldCarts) h.id};
  final now = {for (final h in after.heldCarts) h.id};
  final added = now.difference(was);
  final removed = was.difference(now);
  final next = [
    for (final t in tabs)
      if (t == currentBill || was.contains(t)) t,
  ];
  // Held somewhere this page didn't see.
  for (final id in was) {
    if (!next.contains(id)) next.add(id);
  }
  if (!next.contains(currentBill)) next.add(currentBill);

  if (added.length == 1 && removed.length == 1) {
    // Another bill picked: the one being made is held in its tab.
    next[next.indexOf(currentBill)] = added.single;
    next[next.indexOf(removed.single)] = currentBill;
  } else if (added.length == 1 && removed.isEmpty) {
    // New bill: this one is held where it is, the new one goes last.
    next[next.indexOf(currentBill)] = added.single;
    next.add(currentBill);
  } else if (removed.length == 1 && added.isEmpty) {
    final gone = before.heldCarts.firstWhere((h) => h.id == removed.single);
    final picked =
        before.cartItems.isEmpty && after.cartItems == gone.items;
    if (picked) {
      // An empty bill isn't kept when another one is picked.
      next.remove(currentBill);
      next[next.indexOf(gone.id)] = currentBill;
    } else {
      next.remove(gone.id);
    }
  } else {
    next.removeWhere(removed.contains);
    for (final id in added) {
      next.insert(next.indexOf(currentBill), id);
    }
  }
  return next;
}

/// "Bill 1  Bill 2  + New bill F2", above the products and the bill.
class BillTabs extends StatelessWidget {
  final List<String> tabs;
  final BillingState billing;
  final ValueChanged<String> onPick;
  final VoidCallback onNew;
  final VoidCallback onKeys;

  const BillTabs({
    super.key,
    required this.tabs,
    required this.billing,
    required this.onPick,
    required this.onNew,
    required this.onKeys,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final held = {for (final h in billing.heldCarts) h.id: h};
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (i, id) in tabs.indexed) ...[
                    _Tab(
                      key: ValueKey('bill-tab-$i'),
                      label: _label(i, id == currentBill
                          ? billing.customer?.name
                          : held[id]?.customer?.name),
                      lines: id == currentBill
                          ? billing.cartItems.length
                          : held[id]?.itemCount ?? 0,
                      active: id == currentBill,
                      onTap: id == currentBill ? null : () => onPick(id),
                    ),
                    const SizedBox(width: 8),
                  ],
                  const SizedBox(width: 6),
                  _NewBill(onTap: onNew),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Tooltip(
            message: tr('Keyboard shortcuts'),
            child: IconButton(
              key: const ValueKey('sell-keys'),
              onPressed: onKeys,
              icon: Icon(AppIcons.keyboard,
                  size: 20, color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  static String _label(int index, String? customer) {
    final name = customer?.trim() ?? '';
    if (name.isNotEmpty) return name.split(' ').first;
    return tr('Bill {n}', {'n': index + 1});
  }
}

class _Tab extends StatelessWidget {
  final String label;
  final int lines;
  final bool active;
  final VoidCallback? onTap;

  const _Tab({
    super.key,
    required this.label,
    required this.lines,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Material(
      color: active ? colors.card : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: active ? colors.border : Colors.transparent),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? colors.textPrimary : colors.textSecondary,
                ),
              ),
              if (lines > 0) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: active ? colors.accent : colors.stepperBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '$lines',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: active ? Colors.white : colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _NewBill extends StatelessWidget {
  final VoidCallback onTap;

  const _NewBill({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: const ValueKey('new-bill'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: colors.accentSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(AppIcons.add, size: 15, color: colors.accent),
              ),
              const SizedBox(width: 8),
              Text(
                tr('New bill'),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colors.accent,
                ),
              ),
              const SizedBox(width: 8),
              KeyHint('F2',
                  color: colors.textSecondary, background: colors.stepperBg),
            ],
          ),
        ),
      ),
    );
  }
}
