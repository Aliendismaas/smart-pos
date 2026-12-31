import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hive/hive.dart';
import 'package:intl/intl.dart';

import '../../../../core/data/hive_database.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/qty.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../product/domain/entities/product.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../../sales/domain/entities/sale_transaction.dart';
import '../../domain/expiry.dart';
import '../../domain/stock_move.dart';
import '../inventory_cubit.dart';
import '../../../sales/presentation/sales_of.dart';
import '../../../sales/domain/sales_queries.dart';

/// How many days before the date this phone starts to warn.
abstract final class ExpiryWarning {
  static const settingKey = 'expiry_warning_days';
  static const choices = [7, 14, 30, 60, 90];
  static const _default = 30;

  static Box? get _box => HiveDatabase.isOpen(HiveDatabase.settingsBoxName)
      ? HiveDatabase.settingsBox
      : null;

  static int get days {
    final v = _box?.get(settingKey);
    return v is int ? v : _default;
  }

  static Future<void> save(int days) async => _box?.put(settingKey, days);
}

/// The expiry dates on the shelf now. With [listen] the widget rebuilds
/// when products, stock moves or sales change.
ExpiryBook expiryBook(BuildContext context, {bool listen = true}) {
  // Only sales of products with dated stock matter.
  List<SaleTransaction> dated(SalesQueries sales, List<StockMove> moves) =>
      sales.withProducts({
        for (final m in moves)
          if (m.addsDatedStock) m.productId,
      });
  if (!listen) {
    final moves =
        context.read<InventoryCubit?>()?.state.moves ?? const <StockMove>[];
    return ExpiryBook.of(
      context.read<ProductBloc?>()?.state.products ?? const <Product>[],
      moves,
      dated(context.readSales(), moves),
    );
  }
  final moves =
      context.watch<InventoryCubit?>()?.state.moves ?? const <StockMove>[];
  return ExpiryBook.of(
    context.watch<ProductBloc?>()?.state.products ?? const <Product>[],
    moves,
    dated(context.watchSales(), moves),
  );
}

String expiryDate(DateTime d) => DateFormat('d MMM y').format(d);

/// "Expired yesterday", "Expires today", "In 12 days", "In 5 months".
String expiryIn(DateTime expiry, DateTime now) {
  final days = daysLeft(expiry, now);
  if (days == 0) return tr('Expires today');
  if (days == 1) return tr('Expires tomorrow');
  if (days == -1) return tr('Expired yesterday');
  if (days < 0) {
    return trn(-days, 'Expired {n} day ago', 'Expired {n} days ago');
  }
  if (days <= 90) return trn(days, 'In {n} day', 'In {n} days');
  return trn(days ~/ 30, 'In {n} month', 'In {n} months');
}

/// A warning under a product in the cart when some of it has expired, or
/// which date to hand over first. Empty when there is nothing to say.
class ExpiryHint extends StatelessWidget {
  final String productId;

  /// Fixed clock for tests.
  final DateTime? now;

  const ExpiryHint({super.key, required this.productId, this.now});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = expiryBook(context).byProduct[productId];
    if (p == null) return const SizedBox.shrink();
    final at = now ?? DateTime.now();
    final expired =
        roundQty(p.expired(at).fold(0.0, (sum, b) => sum + b.quantity));
    final next = p.next(at);

    final String text;
    if (expired > 0) {
      text = next == null && p.undated == 0
          ? tr('All of it has expired. Don\'t sell it.')
          : tr('{n} on the shelf expired. Check the date.',
              {'n': qtyWithUnit(expired, p.product.unit)});
    } else if (next != null && p.batches.length > 1) {
      text =
          tr('Sell first: expires {date}', {'date': expiryDate(next.expiry)});
    } else if (next != null &&
        daysLeft(next.expiry, at) <= ExpiryWarning.days) {
      text = tr('Expires {date}', {'date': expiryDate(next.expiry)});
    } else {
      return const SizedBox.shrink();
    }
    final color = expired > 0 ? colors.danger : colors.warning;
    return Padding(
      key: ValueKey('expiry-hint-$productId'),
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            expired > 0 ? Icons.event_busy_rounded : Icons.event_note_rounded,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                height: 1.25,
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

/// What the expiry sheet returns; no [expiry] means "remove the date".
class ExpiryChoice {
  final DateTime? expiry;
  final String batchNo;

  /// Units that get the date, when the sheet asked for them.
  final double quantity;

  const ExpiryChoice(this.expiry, {this.batchNo = '', this.quantity = 0});
}

/// Asks for the expiry date and batch number printed on the pack. When
/// [available] is given it also asks how many units have that date.
Future<ExpiryChoice?> showExpirySheet(
  BuildContext context, {
  required Product product,
  DateTime? expiry,
  String batchNo = '',
  double? available,
  DateTime? now,
}) {
  return showAppSheet<ExpiryChoice>(
    context: context,
    title: tr('Expiry date'),
    subtitle: product.name.isEmpty ? null : product.name,
    builder: (_) => _ExpiryBody(
      product: product,
      expiry: expiry,
      batchNo: batchNo,
      available: available,
      now: now ?? DateTime.now(),
    ),
  );
}

class _ExpiryBody extends StatefulWidget {
  final Product product;
  final DateTime? expiry;
  final String batchNo;
  final double? available;
  final DateTime now;

  const _ExpiryBody({
    required this.product,
    required this.expiry,
    required this.batchNo,
    required this.available,
    required this.now,
  });

  @override
  State<_ExpiryBody> createState() => _ExpiryBodyState();
}

class _ExpiryBodyState extends State<_ExpiryBody> {
  late final _date = TextEditingController(
      text: widget.expiry == null ? '' : _typed(widget.expiry!));
  late final _batch = TextEditingController(text: widget.batchNo);
  late final _qty = TextEditingController(
      text: widget.available == null ? '' : plainQty(widget.available!));

  static String _typed(DateTime d) => DateFormat('dd/MM/yyyy').format(d);

  DateTime? get _expiry => parseExpiry(_date.text);
  double get _quantity => parseQty(_qty.text) ?? 0;

  bool get _valid {
    final available = widget.available;
    return _expiry != null &&
        (available == null || (_quantity > 0 && _quantity <= available));
  }

  @override
  void dispose() {
    _date.dispose();
    _batch.dispose();
    _qty.dispose();
    super.dispose();
  }

  Future<void> _calendar() async {
    final today = widget.now;
    final picked = await showDatePicker(
      context: context,
      initialDate: _expiry ?? today,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
    );
    if (picked != null && mounted) {
      setState(() => _date.text = _typed(picked));
    }
  }

  void _step(double by) {
    final next = (_quantity + by).clamp(1.0, widget.available!).toDouble();
    setState(() => _qty.text = plainQty(next));
  }

  void _save() {
    if (!_valid) return;
    Navigator.of(context).pop(ExpiryChoice(_expiry,
        batchNo: _batch.text.trim(), quantity: _quantity));
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final expiry = _expiry;
    final available = widget.available;
    final past = expiry != null && daysLeft(expiry, widget.now) < 0;
    InputDecoration field(String label, {String? hint, Widget? suffix}) =>
        InputDecoration(
          labelText: label,
          hintText: hint,
          suffixIcon: suffix,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadius.field),
          ),
        );
    final (String note, Color noteColor) = expiry == null
        ? (
            _date.text.trim().isEmpty
                ? tr('Type it as on the pack. Day is optional.')
                : tr('Not a date yet'),
            colors.textSecondary
          )
        : (
            '${DateFormat('EEE, d MMM y').format(expiry)} · '
                '${expiryIn(expiry, widget.now)}',
            past ? colors.danger : colors.success
          );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('expiry-field'),
            controller: _date,
            autofocus: true,
            keyboardType: TextInputType.datetime,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9/.\- ]')),
              LengthLimitingTextInputFormatter(10),
            ],
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
            decoration: field(
              tr('Expiry date'),
              hint: tr('e.g. 31/12/2027 or 12/2027'),
              suffix: IconButton(
                tooltip: tr('Choose on a calendar'),
                onPressed: _calendar,
                icon: Icon(Icons.calendar_month_rounded, color: colors.accent),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 14),
            child: Text(
              note,
              style: TextStyle(
                fontSize: 14,
                fontWeight: expiry == null ? FontWeight.w400 : FontWeight.w600,
                color: noteColor,
              ),
            ),
          ),
          TextField(
            key: const ValueKey('batch-field'),
            controller: _batch,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [LengthLimitingTextInputFormatter(30)],
            decoration: field(tr('Batch number (optional)')),
          ),
          if (available != null) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr('How many have this date?'),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _MiniStepper(
                  controller: _qty,
                  decimal: widget.product.allowsDecimals,
                  onMinus: _quantity > 1 ? () => _step(-1) : null,
                  onPlus: _quantity < available ? () => _step(1) : null,
                  onChanged: () => setState(() {}),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              tr('{n} in stock without a date',
                  {'n': qtyWithUnit(available, widget.product.unit)}),
              style: TextStyle(
                fontSize: 13,
                color: _quantity > available
                    ? colors.danger
                    : colors.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 16),
          AppButton(
            key: const ValueKey('save-expiry'),
            label: tr('Save date'),
            icon: Icons.check_rounded,
            onPressed: _valid ? _save : null,
          ),
          if (widget.expiry != null) ...[
            const SizedBox(height: 10),
            AppButton(
              label: tr('Remove date'),
              style: AppButtonStyle.dangerTonal,
              onPressed: () =>
                  Navigator.of(context).pop(const ExpiryChoice(null)),
            ),
          ],
        ],
      ),
    );
  }
}

/// − [count] +, small enough to share a row with its label.
class _MiniStepper extends StatelessWidget {
  final TextEditingController controller;
  final bool decimal;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;
  final VoidCallback onChanged;

  const _MiniStepper({
    required this.controller,
    required this.decimal,
    required this.onMinus,
    required this.onPlus,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget round(IconData icon, String tooltip, VoidCallback? onTap) =>
        IconButton(
          tooltip: tooltip,
          onPressed: onTap,
          visualDensity: VisualDensity.compact,
          style: IconButton.styleFrom(backgroundColor: colors.stepperBg),
          icon: Icon(icon, size: 18),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        round(Icons.remove_rounded, tr('One less'), onMinus),
        SizedBox(
          width: 56,
          child: TextField(
            key: const ValueKey('expiry-quantity'),
            controller: controller,
            textAlign: TextAlign.center,
            keyboardType: TextInputType.numberWithOptions(decimal: decimal),
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                  decimal ? RegExp(r'[0-9.,]') : RegExp(r'[0-9]')),
            ],
            onChanged: (_) => onChanged(),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(vertical: 8),
            ),
          ),
        ),
        round(Icons.add_rounded, tr('One more'), onPlus),
      ],
    );
  }
}

/// "Add expiry date", or the date once there is one. Tap to change it.
class ExpiryButton extends StatelessWidget {
  final DateTime? expiry;
  final String batchNo;
  final VoidCallback onTap;

  /// Fixed clock for tests.
  final DateTime? now;

  const ExpiryButton({
    super.key,
    required this.expiry,
    required this.onTap,
    this.batchNo = '',
    this.now,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final e = expiry;
    final past = e != null && daysLeft(e, now ?? DateTime.now()) < 0;
    final (Color fg, Color bg) = e == null
        ? (colors.accent, colors.accentSoft)
        : past
            ? (colors.danger, colors.dangerSoft)
            : (colors.success, colors.successSoft);
    return Material(
      color: bg,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                e == null
                    ? Icons.event_outlined
                    : past
                        ? Icons.event_busy_rounded
                        : Icons.event_available_rounded,
                size: 18,
                color: fg,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  e == null
                      ? tr('Add expiry date')
                      : [
                          tr('Exp. {date}', {'date': expiryDate(e)}),
                          if (batchNo.isNotEmpty) batchNo,
                        ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: fg,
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
