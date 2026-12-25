import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../inventory/presentation/widgets/inventory_widgets.dart';
import '../../staff/staff.dart';
import '../recycle_bin.dart';
import '../../desktop/desktop_frame.dart';
import '../../desktop/widgets/page_header.dart';
import '../../desktop/widgets/table_parts.dart';

part 'recycle_bin_desktop.dart';

/// Deleted items that can still come back. Route: /recycle-bin.
class RecycleBinPage extends StatefulWidget implements DesktopLayout {
  const RecycleBinPage({super.key});

  @override
  State<RecycleBinPage> createState() => _RecycleBinPageState();
}

class _RecycleBinPageState extends State<RecycleBinPage> {
  String _query = '';

  /// Deleting for good is for the owner.
  bool get _canErase => StaffSession.instance.can(Permission.manageStaff);

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: error ? AppTheme.errorColor : AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> _open(TrashItem item) async {
    final children = RecycleBin.childrenOf(item);
    final action = await showAppSheet<String>(
      context: context,
      title: item.name.isEmpty ? item.typeLabel : item.name,
      subtitle: [
        item.typeLabel,
        if (item.amount != null) formatTzs(item.amount!),
      ].join(' · '),
      builder: (sheetContext) {
        final colors = PosColors.of(sheetContext);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                [
                  item.byName.isEmpty
                      ? tr('Deleted on {date}.', {'date': _date(item)})
                      : tr('Deleted on {date} by {name}.',
                          {'date': _date(item), 'name': item.byName}),
                  if (children > 0)
                    trn(children, '{n} payment comes back with it.',
                        '{n} payments come back with it.'),
                ].join(' '),
                style: TextStyle(
                    fontSize: 14.5, height: 1.4, color: colors.textSecondary),
              ),
              const SizedBox(height: AppSpacing.lg),
              AppButton(
                label: tr('Restore'),
                icon: Icons.restore_rounded,
                onPressed: () => Navigator.of(sheetContext).pop('restore'),
              ),
              if (_canErase) ...[
                const SizedBox(height: 10),
                AppButton(
                  label: tr('Delete for good'),
                  icon: Icons.delete_forever_outlined,
                  style: AppButtonStyle.dangerTonal,
                  onPressed: () => Navigator.of(sheetContext).pop('erase'),
                ),
              ],
            ],
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    if (action == 'erase') {
      final yes = await showConfirmSheet(
        context: context,
        title: tr('Delete {name} for good?', {'name': item.name}),
        message: tr('It cannot be restored after this.'),
        actionLabel: tr('Delete for good'),
      );
      if (!yes) return;
      await RecycleBin.erase(item);
      if (mounted) _snack(tr('Deleted for good'));
      return;
    }
    await _restore(item);
  }

  Future<void> _restore(TrashItem item) async {
    try {
      final notice = await RecycleBin.restore(item);
      if (mounted) {
        _snack(notice ?? tr('{name} is back', {'name': item.name}));
      }
    } on RestoreException catch (e) {
      if (mounted) _snack(e.message, error: true);
    }
  }

  void _set(VoidCallback change) => setState(change);

  Future<void> _empty(int count) async {
    final yes = await showConfirmSheet(
      context: context,
      title: tr('Empty the recycle bin?'),
      message: trn(count, '{n} item will be deleted for good.',
          '{n} items will be deleted for good.'),
      actionLabel: tr('Empty recycle bin'),
    );
    if (!yes) return;
    await RecycleBin.eraseAll();
    if (mounted) _snack(tr('The recycle bin is empty'));
  }

  static String _date(TrashItem i) =>
      DateFormat('d MMM, HH:mm').format(i.deletedAt);

  static IconData _icon(TrashItem i) => switch (i.collection) {
        'products' => Icons.inventory_2_outlined,
        'customers' => Icons.person_outline_rounded,
        'debt_payments' => Icons.payments_outlined,
        'expenses' => Icons.account_balance_wallet_outlined,
        'purchase_orders' => Icons.local_shipping_outlined,
        'workers' || 'pay_adjustments' => Icons.badge_outlined,
        'accounts' || 'account_entries' => Icons.account_balance_outlined,
        _ => Icons.description_outlined,
      };

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopRecycleBin(this);
    final colors = PosColors.of(context);
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: RecycleBin.changes ?? Listenable.merge(const []),
          builder: (context, _) {
            final all = RecycleBin.items();
            final q = _query.trim().toLowerCase();
            final shown = [
              for (final i in all)
                if (q.isEmpty ||
                    i.name.toLowerCase().contains(q) ||
                    i.typeLabel.toLowerCase().contains(q))
                  i,
            ];
            return Column(
              children: [
                InventoryHeader(
                  title: tr('Recycle bin'),
                  actions: [
                    if (all.isNotEmpty && _canErase)
                      HeaderAction(
                        icon: Icons.delete_forever_outlined,
                        tooltip: tr('Empty recycle bin'),
                        onPressed: () => _empty(all.length),
                      ),
                  ],
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                    children: [
                      Text(
                        tr('Deleted items stay here for 30 days, then they '
                            'are gone for good.'),
                        style: TextStyle(
                            fontSize: 14,
                            height: 1.4,
                            color: colors.textSecondary),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      if (all.length > 6) ...[
                        AppSearchField(
                          hint: tr('Search deleted items'),
                          onChanged: (v) => setState(() => _query = v),
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      if (shown.isEmpty)
                        SectionCard(
                          child: EmptyState(
                            icon: Icons.delete_outline_rounded,
                            title: all.isEmpty
                                ? tr('Nothing deleted')
                                : tr('No matches'),
                            message: all.isEmpty
                                ? tr('Products, customers, payments, expenses '
                                    'and estimates you delete wait here.')
                                : null,
                          ),
                        )
                      else
                        MenuGroup(children: [
                          for (final i in shown)
                            MenuTile(
                              key: ValueKey('trash-${i.id}'),
                              icon: _icon(i),
                              title: i.name.isEmpty ? i.typeLabel : i.name,
                              subtitle: [
                                i.typeLabel,
                                if (i.byName.isNotEmpty) i.byName,
                                trn(RecycleBin.daysLeft(i), '{n} day left',
                                    '{n} days left'),
                              ].join(' · '),
                              onTap: () => _open(i),
                            ),
                        ]),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
