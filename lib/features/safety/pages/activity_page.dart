import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/qty.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../inventory/domain/stock_move.dart';
import '../../inventory/presentation/widgets/inventory_widgets.dart';
import '../activity_log.dart';
import '../recycle_bin.dart';
import '../../desktop/desktop_frame.dart';
import '../../desktop/widgets/page_header.dart';
import '../../desktop/widgets/table_parts.dart';

part 'activity_desktop.dart';

/// Who did what, newest first. Route: /activity.
class ActivityPage extends StatefulWidget implements DesktopLayout {
  const ActivityPage({super.key});

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  static const _limit = 300;
  String _query = '';
  ActivityGroup? _group;

  bool _matches(ActivityEntry e) {
    if (_group != null && e.kind.group != _group) return false;
    final q = _query.trim().toLowerCase();
    return q.isEmpty ||
        '${e.subject} ${e.byName} ${e.kind.label} ${e.note} ${e.device}'
            .toLowerCase()
            .contains(q);
  }

  void _set(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopActivity(this);
    final colors = PosColors.of(context);
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: ActivityLog.changes ?? Listenable.merge(const []),
          builder: (context, _) {
            final shown = ActivityLog.all().where(_matches).toList();
            final now = ActivityLog.now();
            final today = DateTime(now.year, now.month, now.day);
            final yesterday = DateTime(now.year, now.month, now.day - 1);
            final days = <(DateTime, List<ActivityEntry>)>[];
            for (final e in shown.take(_limit)) {
              final d = DateTime(e.time.year, e.time.month, e.time.day);
              if (days.isEmpty || days.last.$1 != d) days.add((d, []));
              days.last.$2.add(e);
            }
            String dayLabel(DateTime d) {
              if (d == today) return tr('Today');
              if (d == yesterday) return tr('Yesterday');
              return DateFormat(
                      d.year == now.year ? 'EEE, d MMM' : 'EEE, d MMM y')
                  .format(d);
            }

            return Column(
              children: [
                InventoryHeader(title: tr('Activity log')),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                    children: [
                      AppSearchField(
                        hint: tr('Search person or item'),
                        onChanged: (v) => setState(() => _query = v),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final g in [null, ...ActivityGroup.values])
                            ChoiceChip(
                              label: Text(g?.label ?? tr('All')),
                              selected: _group == g,
                              selectedColor: AppTheme.primaryColor,
                              labelStyle: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: _group == g
                                    ? Colors.white
                                    : colors.textPrimary,
                              ),
                              showCheckmark: false,
                              onSelected: (_) => setState(() => _group = g),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      if (shown.isEmpty)
                        SectionCard(
                          child: EmptyState(
                            icon: Icons.manage_search_rounded,
                            title: tr('Nothing here yet'),
                            message: tr('Price changes, deletes, refunds, '
                                'stock, cash and staff changes show here.'),
                          ),
                        )
                      else
                        for (final (day, entries) in days) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                            child: Text(
                              dayLabel(day),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                          MenuGroup(children: [
                            for (final e in entries) ActivityRow(entry: e),
                          ]),
                          const SizedBox(height: AppSpacing.md),
                        ],
                      if (shown.isNotEmpty)
                        Text(
                          shown.length > _limit
                              ? tr(
                                  'Showing the latest {limit}. Search to find '
                                  'older ones.',
                                  {'limit': _limit})
                              : tr('Kept for 6 months. Sales are on the Sales '
                                  'tab, with who served.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 13, color: colors.textSecondary),
                        ),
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

/// One line of the log.
class ActivityRow extends StatelessWidget {
  final ActivityEntry entry;

  const ActivityRow({super.key, required this.entry});

  static const _money = {
    'Price',
    'Cost price',
    'Wholesale price',
    'Pack price',
    'Amount',
    'Expected and counted',
    'Pay',
    'Balance',
    'Spend for 1 point',
    '1 point is worth',
  };

  /// Fields whose values are the app's own words, not typed by someone.
  static const _words = {
    'Role',
    'Can sign in',
    'PIN',
    'Type',
    'Loyalty points',
    'Points on Pay later sales',
  };

  static String _value(String field, Object? v) {
    if (v == null || v == '') return '–';
    if (_money.contains(field) && v is num) return formatTzs(v.toDouble());
    if (field == 'Reason') return StockMoveKind.parse('$v').label;
    if (v is num) return plainQty(v);
    return _words.contains(field) ? trData('$v') : '$v';
  }

  static String _change(ActivityChange c) {
    final to = _value(c.field, c.to);
    final hadValue = c.from != null && c.from != '';
    return '${trData(c.field)}: '
        '${hadValue ? '${_value(c.field, c.from)} → $to' : to}';
  }

  String get _subject => switch (entry.kind) {
        ActivityKind.dayClosed ||
        ActivityKind.dayReopened ||
        ActivityKind.floatChanged =>
          switch (DateTime.tryParse(entry.subject)) {
            final DateTime d => DateFormat('EEE, d MMM').format(d),
            _ => entry.subject,
          },
        _ => entry.subject,
      };

  /// For deletes the note is the kind of thing (its sync collection).
  String get _note => switch (entry.kind) {
        ActivityKind.deleted ||
        ActivityKind.restored ||
        ActivityKind.erased =>
          TrashItem.labelOf(entry.note),
        _ => entry.note,
      };

  static IconData _icon(ActivityKind kind) => switch (kind) {
        ActivityKind.refund => Icons.keyboard_return_rounded,
        ActivityKind.discount => Icons.sell_outlined,
        ActivityKind.debtPaid ||
        ActivityKind.cashIn =>
          Icons.south_west_rounded,
        ActivityKind.expenseAdded ||
        ActivityKind.expenseChanged =>
          Icons.account_balance_wallet_outlined,
        ActivityKind.cashOut => Icons.north_east_rounded,
        ActivityKind.cashMoveRemoved ||
        ActivityKind.floatChanged =>
          Icons.point_of_sale_rounded,
        ActivityKind.dayClosed => Icons.lock_clock_outlined,
        ActivityKind.dayReopened => Icons.lock_open_rounded,
        ActivityKind.moneyIn => Icons.south_west_rounded,
        ActivityKind.moneyOut => Icons.north_east_rounded,
        ActivityKind.moneyMoved => Icons.swap_horiz_rounded,
        ActivityKind.balanceSet => Icons.account_balance_outlined,
        ActivityKind.bonusGiven => Icons.card_giftcard_rounded,
        ActivityKind.payTakenOff => Icons.remove_circle_outline_rounded,
        ActivityKind.pointsGiven => Icons.stars_outlined,
        ActivityKind.pointsTaken => Icons.remove_circle_outline_rounded,
        ActivityKind.loyaltyChanged => Icons.stars_outlined,
        ActivityKind.productAdded => Icons.add_box_outlined,
        ActivityKind.productChanged => Icons.edit_outlined,
        ActivityKind.stockReceived => Icons.move_to_inbox_outlined,
        ActivityKind.stockCounted => Icons.fact_check_outlined,
        ActivityKind.stockWrittenOff => Icons.report_gmailerrorred_rounded,
        ActivityKind.stockMoved => Icons.swap_horiz_rounded,
        ActivityKind.orderMade => Icons.local_shipping_outlined,
        ActivityKind.orderCancelled => Icons.cancel_outlined,
        ActivityKind.productsImported => Icons.upload_file_outlined,
        ActivityKind.importUndone => Icons.undo_rounded,
        ActivityKind.deleted => Icons.delete_outline_rounded,
        ActivityKind.restored => Icons.restore_rounded,
        ActivityKind.erased => Icons.delete_forever_outlined,
        ActivityKind.staffAdded => Icons.person_add_alt_rounded,
        ActivityKind.staffChanged => Icons.manage_accounts_outlined,
        ActivityKind.staffRemoved => Icons.person_remove_outlined,
        ActivityKind.workerAdded => Icons.person_add_alt_rounded,
        ActivityKind.workerChanged => Icons.badge_outlined,
        ActivityKind.attendanceChanged => Icons.event_available_outlined,
        ActivityKind.wrongPins => Icons.gpp_maybe_outlined,
        ActivityKind.shopChanged => Icons.storefront_outlined,
        ActivityKind.dataExported => Icons.file_download_outlined,
        ActivityKind.backupRestored => Icons.settings_backup_restore_rounded,
        ActivityKind.phonesSignedOut => Icons.phonelink_erase_rounded,
      };

  static (Color, Color) _colors(ActivityKind kind, PosColors colors) =>
      switch (kind) {
        ActivityKind.refund ||
        ActivityKind.cashOut ||
        ActivityKind.moneyOut ||
        ActivityKind.cashMoveRemoved ||
        ActivityKind.deleted ||
        ActivityKind.erased ||
        ActivityKind.stockWrittenOff ||
        ActivityKind.staffRemoved ||
        ActivityKind.wrongPins =>
          (colors.danger, colors.dangerSoft),
        ActivityKind.discount ||
        ActivityKind.productChanged ||
        ActivityKind.stockCounted ||
        ActivityKind.dayReopened ||
        ActivityKind.floatChanged ||
        ActivityKind.balanceSet ||
        ActivityKind.payTakenOff ||
        ActivityKind.pointsTaken ||
        ActivityKind.attendanceChanged ||
        ActivityKind.backupRestored =>
          (colors.warning, colors.warningSoft),
        ActivityKind.debtPaid ||
        ActivityKind.cashIn ||
        ActivityKind.moneyIn ||
        ActivityKind.stockReceived ||
        ActivityKind.restored ||
        ActivityKind.dayClosed =>
          (colors.success, colors.successSoft),
        _ => (colors.accent, colors.accentSoft),
      };

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final (color, background) = _colors(entry.kind, colors);
    final small =
        TextStyle(fontSize: 13.5, height: 1.35, color: colors.textSecondary);
    final subject = _subject;
    final note = _note;
    return Padding(
      padding:
          const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconChip(
              icon: _icon(entry.kind), color: color, background: background),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.kind.label,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                if (subject.isNotEmpty || entry.amount != null)
                  Text(
                    [
                      if (subject.isNotEmpty) subject,
                      if (entry.amount != null) formatTzs(entry.amount!),
                    ].join(' · '),
                    style: small.copyWith(color: colors.textPrimary),
                  ),
                for (final c in entry.changes) Text(_change(c), style: small),
                if (note.isNotEmpty)
                  Text(note,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: small),
                const SizedBox(height: 2),
                Text(
                  [
                    DateFormat('HH:mm').format(entry.time),
                    if (entry.byName.isNotEmpty) entry.byName,
                    if (entry.device.isNotEmpty) entry.device,
                  ].join(' · '),
                  style: TextStyle(fontSize: 12.5, color: colors.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
