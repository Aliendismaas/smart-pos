import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/qty.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../domain/expiry.dart';
import '../../domain/stock_move.dart';
import '../inventory_cubit.dart';
import '../widgets/expiry_widgets.dart';
import '../widgets/inventory_widgets.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/page_header.dart';
import '../../../desktop/widgets/table_parts.dart';
import '../../../desktop/widgets/total_card.dart';

part 'expiry_desktop.dart';

/// Stock that has expired or soon will, with ways to write it off or
/// correct a date. Route: /inventory/expiry.
class ExpiryPage extends StatefulWidget implements DesktopLayout {
  /// Fixed clock for tests.
  final DateTime? now;

  const ExpiryPage({super.key, this.now});

  @override
  State<ExpiryPage> createState() => _ExpiryPageState();
}

class _ExpiryPageState extends State<ExpiryPage> {
  int _days = ExpiryWarning.days;

  /// Computer only: the chip shown (expired, next days, later) and search.
  int? _tab;
  String _query = '';

  void _set(VoidCallback change) => setState(change);

  DateTime get _now => widget.now ?? DateTime.now();

  void _snack(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: AppTheme.successColor,
      behavior: SnackBarBehavior.floating,
    ));

  void _setDays(int days) {
    setState(() => _days = days);
    ExpiryWarning.save(days);
  }

  /// Puts a date on stock that was there before dates were used.
  Future<void> _addDate() async {
    final cubit = context.read<InventoryCubit>();
    final book = expiryBook(context, listen: false);
    final p = await pickProduct(context,
        title: tr('Which product?'), onlyTracked: true);
    if (p == null || !mounted) return;
    final undated = book.byProduct[p.id]?.undated ?? p.stock;
    if (undated <= 0) {
      _snack(p.stock <= 0
          ? tr('{name} is out of stock', {'name': p.name})
          : tr('All of {name} already has a date', {'name': p.name}));
      return;
    }
    final choice = await showExpirySheet(context,
        product: p, available: undated, now: widget.now);
    final expiry = choice?.expiry;
    if (choice == null || expiry == null) return;
    await cubit.addExpiry(
      product: p,
      quantity: choice.quantity,
      expiry: expiry,
      batchNo: choice.batchNo,
      time: widget.now,
    );
    if (mounted) _snack(tr('Date saved'));
  }

  Future<void> _changeDate(BatchLine line) async {
    final cubit = context.read<InventoryCubit>();
    final choice = await showExpirySheet(
      context,
      product: line.product,
      expiry: line.batch.expiry,
      batchNo: line.batch.batchNo,
      now: widget.now,
    );
    if (choice == null) return;
    await cubit.changeBatch(
      product: line.product,
      batch: line.batch,
      expiry: choice.expiry,
      batchNo: choice.batchNo,
    );
    if (mounted) {
      _snack(choice.expiry == null ? tr('Date removed') : tr('Date saved'));
    }
  }

  Future<void> _open(BatchLine line) async {
    final action = await showAppSheet<String>(
      context: context,
      title: line.product.name,
      subtitle: '${qtyWithUnit(line.batch.quantity, line.product.unit)} · '
          '${tr('Exp. {date}', {'date': expiryDate(line.batch.expiry)})}',
      builder: (sheet) {
        final colors = PosColors.of(sheet);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: MenuGroup(children: [
            MenuTile(
              icon: Icons.delete_sweep_outlined,
              title: tr('Write off'),
              subtitle: tr('Take it out of stock and count the loss'),
              iconColor: colors.danger,
              iconBackground: colors.dangerSoft,
              onTap: () => Navigator.of(sheet).pop('writeOff'),
            ),
            MenuTile(
              icon: Icons.edit_calendar_outlined,
              title: tr('Correct the date'),
              onTap: () => Navigator.of(sheet).pop('date'),
            ),
          ]),
        );
      },
    );
    if (!mounted) return;
    if (action == 'date') return _changeDate(line);
    if (action == 'writeOff') return _writeOffLine(line);
  }

  Future<void> _writeOffLine(BatchLine line) async {
    final move = await startWriteOff(context,
        product: line.product, batch: line.batch, now: widget.now);
    if (move != null && mounted) {
      _snack(tr('{quantity} × {productName} written off', {
        'quantity': formatQty(-move.quantity),
        'productName': move.productName,
      }));
    }
  }

  Future<void> _writeOffAll(List<BatchLine> expired) async {
    final cubit = context.read<InventoryCubit>();
    final products = context.read<ProductBloc>();
    final messenger = ScaffoldMessenger.of(context);
    final cost = ExpiryBook.cost(expired);
    final ok = await showConfirmSheet(
      context: context,
      title: tr('Write off everything expired?'),
      message: [
        trn(expired.length, '{n} batch is taken out of stock.',
            '{n} batches are taken out of stock.'),
        if (cost > 0)
          tr('It counts as a loss of {amount}.', {'amount': formatTzs(cost)}),
        tr('This can\'t be undone.'),
      ].join(' '),
      actionLabel: tr('Write off'),
    );
    if (!ok) return;
    try {
      for (final l in expired) {
        await cubit.writeOff(
          product: l.product,
          quantity: l.batch.quantity,
          kind: StockMoveKind.expired,
          batch: l.batch,
          time: widget.now,
        );
      }
      if (mounted) {
        _snack(trn(expired.length, '{n} batch written off',
            '{n} batches written off'));
      }
    } on InventoryException catch (e) {
      messenger.showSnackBar(SnackBar(
        content: Text(e.message),
        backgroundColor: AppTheme.errorColor,
        behavior: SnackBarBehavior.floating,
      ));
    } finally {
      products.add(LoadProducts());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopExpiry(this);
    final colors = PosColors.of(context);
    final book = expiryBook(context);
    final expired = book.expired(_now);
    final soon = book.soon(_now, _days);
    final later = book.later(_now, _days);

    Widget worth(List<BatchLine> lines) {
      final cost = ExpiryBook.cost(lines);
      return cost <= 0
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
              child: Text(
                tr('Worth {amount} at cost', {'amount': formatTzs(cost)}),
                style: TextStyle(fontSize: 14, color: colors.textSecondary),
              ),
            );
    }

    Widget group(List<BatchLine> lines, Color color, Color background) =>
        MenuGroup(children: [
          for (final l in lines)
            _BatchRow(
              line: l,
              now: _now,
              color: color,
              background: background,
              onTap: () => _open(l),
            ),
        ]);

    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(
              title: tr('Expiry dates'),
              actions: [
                HeaderAction(
                  icon: Icons.add_rounded,
                  tooltip: tr('Add a date to stock you have'),
                  onPressed: _addDate,
                ),
              ],
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                children: [
                  if (book.lines.isEmpty)
                    SectionCard(
                      child: EmptyState(
                        icon: Icons.event_available_outlined,
                        title: tr('No expiry dates yet'),
                        message: tr('Add the date when you receive stock, or '
                            'put one on stock you already have.'),
                        action: Column(
                          children: [
                            AppButton(
                              label: tr('Receive stock'),
                              icon: Icons.move_to_inbox_outlined,
                              onPressed: () =>
                                  context.push('/inventory/receive'),
                            ),
                            const SizedBox(height: 10),
                            AppButton(
                              label: tr('Add a date'),
                              icon: Icons.event_outlined,
                              style: AppButtonStyle.tonal,
                              onPressed: _addDate,
                            ),
                          ],
                        ),
                      ),
                    )
                  else ...[
                    Text(
                      tr('Warn me this many days before'),
                      style:
                          TextStyle(fontSize: 14, color: colors.textSecondary),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final d in ExpiryWarning.choices)
                          ChoiceChip(
                            key: ValueKey('warn-$d'),
                            label: Text('$d'),
                            selected: _days == d,
                            selectedColor: AppTheme.primaryColor,
                            showCheckmark: false,
                            labelStyle: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: _days == d
                                  ? Colors.white
                                  : colors.textPrimary,
                            ),
                            onSelected: (_) => _setDays(d),
                          ),
                      ],
                    ),
                    if (expired.isNotEmpty) ...[
                      SectionTitle(
                          tr('Expired ({count})', {'count': expired.length})),
                      worth(expired),
                      group(expired, colors.danger, colors.dangerSoft),
                      const SizedBox(height: 12),
                      AppButton(
                        key: const ValueKey('write-off-expired'),
                        label: tr('Write off all expired'),
                        icon: Icons.delete_sweep_outlined,
                        style: AppButtonStyle.dangerTonal,
                        onPressed: () => _writeOffAll(expired),
                      ),
                    ],
                    SectionTitle(tr('Next {days} days ({count})',
                        {'days': _days, 'count': soon.length})),
                    if (soon.isEmpty)
                      SectionCard(
                        color: colors.successSoft,
                        child: Text(
                          tr('Nothing expires in the next {days} days.',
                              {'days': _days}),
                          style: TextStyle(
                              fontSize: 15, color: colors.textPrimary),
                        ),
                      )
                    else ...[
                      worth(soon),
                      group(soon, colors.warning, colors.warningSoft),
                    ],
                    if (later.isNotEmpty) ...[
                      SectionTitle(
                          tr('Later ({count})', {'count': later.length})),
                      group(later, colors.success, colors.successSoft),
                    ],
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 14, 6, 0),
                      child: Text(
                        tr('What is left assumes the oldest stock is sold '
                            'first. Tap a line to write it off or correct '
                            'its date.'),
                        style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: colors.textSecondary),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BatchRow extends StatelessWidget {
  final BatchLine line;
  final DateTime now;
  final Color color;
  final Color background;
  final VoidCallback onTap;

  const _BatchRow({
    required this.line,
    required this.now,
    required this.color,
    required this.background,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final b = line.batch;
    return InkWell(
      key: ValueKey('batch-${line.product.id}-${b.key}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
        child: Row(
          children: [
            IconChip(
              icon: b.isExpired(now)
                  ? Icons.event_busy_rounded
                  : Icons.event_note_rounded,
              color: color,
              background: background,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  Text(
                    [
                      tr('{stock} left', {
                        'stock': qtyWithUnit(b.quantity, line.product.unit),
                      }),
                      if (b.batchNo.isNotEmpty) b.batchNo,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: colors.textSecondary),
                  ),
                  Text(
                    '${expiryDate(b.expiry)} · ${expiryIn(b.expiry, now)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, color: colors.textMuted),
          ],
        ),
      ),
    );
  }
}
