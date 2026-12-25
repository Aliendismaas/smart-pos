import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/go_back.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../customers/domain/customer.dart';
import '../../customers/presentation/customers_cubit.dart';
import '../domain/invoice.dart';
import 'invoice_editor_page.dart';
import 'invoice_page.dart';
import 'invoices_cubit.dart';
import '../../../core/l10n/l10n.dart';
import '../../desktop/desktop_frame.dart';
import '../../desktop/widgets/page_header.dart';
import '../../desktop/widgets/table_parts.dart';
import '../../desktop/widgets/total_card.dart';

part 'invoices_desktop.dart';

/// Every invoice and estimate, with what is still to be collected.
class InvoicesPage extends StatefulWidget implements DesktopLayout {
  /// Open on estimates instead of invoices.
  final bool estimates;

  /// Fixed clock for tests.
  final DateTime? now;

  const InvoicesPage({super.key, this.estimates = false, this.now});

  @override
  State<InvoicesPage> createState() => _InvoicesPageState();
}

class _InvoicesPageState extends State<InvoicesPage> {
  late InvoiceKind _kind =
      widget.estimates ? InvoiceKind.estimate : InvoiceKind.invoice;
  String _query = '';
  InvoiceStatus? _status;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _set(VoidCallback change) => setState(change);

  void _new() {
    final draft = context.read<InvoicesCubit>().newDraft(_kind);
    context.push('/invoices/new', extra: InvoiceEditorArgs(draft));
  }

  List<InvoiceStatus> get _filters => _kind == InvoiceKind.invoice
      ? const [
          InvoiceStatus.unpaid,
          InvoiceStatus.partlyPaid,
          InvoiceStatus.overdue,
          InvoiceStatus.paid,
          InvoiceStatus.cancelled,
        ]
      : const [
          InvoiceStatus.open,
          InvoiceStatus.accepted,
          InvoiceStatus.expired,
          InvoiceStatus.declined,
        ];

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopInvoices(this);
    final colors = PosColors.of(context);
    final all = context.select((InvoicesCubit c) => c.state.of(_kind));
    final payments = context.select((CustomersCubit c) => c.state.payments);
    final now = widget.now;
    final statusOf = {for (final i in all) i.id: i.status(payments, now: now)};

    final q = _query.trim().toLowerCase();
    final shown = all.where((i) {
      if (_status != null && statusOf[i.id] != _status) return false;
      if (q.isEmpty) return true;
      return i.number.toLowerCase().contains(q) ||
          i.customerName.toLowerCase().contains(q);
    }).toList();

    // Hero numbers.
    final isInvoice = _kind == InvoiceKind.invoice;
    var toCollect = 0.0;
    var overdue = 0.0;
    var overdueCount = 0;
    var openValue = 0.0;
    var openCount = 0;
    for (final i in all) {
      final s = statusOf[i.id]!;
      if (isInvoice) {
        final balance = i.balance(payments);
        if (s == InvoiceStatus.cancelled || balance <= 0) continue;
        toCollect += balance;
        if (s == InvoiceStatus.overdue) {
          overdue += balance;
          overdueCount++;
        }
      } else if (s == InvoiceStatus.open) {
        openValue += i.total;
        openCount++;
      }
    }

    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, AppSpacing.lg, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr('Back'),
                    onPressed: () => context.goBack('/manage'),
                    icon: Icon(AppIcons.back,
                        size: 26, color: colors.textPrimary),
                  ),
                  Expanded(
                    child: Text(
                      isInvoice ? tr('Invoices') : tr('Estimates'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppSize.pageTitle,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  HeaderAction(
                    key: const ValueKey('new-invoice'),
                    icon: Icons.add_rounded,
                    tooltip: isInvoice ? tr('New invoice') : tr('New estimate'),
                    filled: true,
                    onPressed: _new,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                children: [
                  PillToggle<InvoiceKind>(
                    options: [
                      PillOption(InvoiceKind.invoice, tr('Invoices')),
                      PillOption(InvoiceKind.estimate, tr('Estimates')),
                    ],
                    value: _kind,
                    onChanged: (v) => setState(() {
                      _kind = v;
                      _status = null;
                    }),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  HeroCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isInvoice ? tr('To collect') : tr('Open estimates'),
                          style: TextStyle(
                            fontSize: 15,
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: AnimatedAmount(
                            value: isInvoice ? toCollect : openValue,
                            format: formatTzs,
                            maxLines: 1,
                            style: const TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: isInvoice
                                ? [
                                    Expanded(
                                      child: HeroStatTile(
                                        icon: Icons.warning_amber_rounded,
                                        value: formatTzs(overdue),
                                        label: tr('{count} overdue', {'count': overdueCount}),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: HeroStatTile(
                                        icon: Icons.description_outlined,
                                        value: '${all.length}',
                                        label: all.length == 1
                                            ? tr('invoice')
                                            : tr('invoices'),
                                      ),
                                    ),
                                  ]
                                : [
                                    Expanded(
                                      child: HeroStatTile(
                                        icon: Icons.hourglass_top_rounded,
                                        value: '$openCount',
                                        label: tr('waiting for a yes'),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: HeroStatTile(
                                        icon: Icons.request_quote_outlined,
                                        value: '${all.length}',
                                        label: all.length == 1
                                            ? tr('estimate')
                                            : tr('estimates'),
                                      ),
                                    ),
                                  ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppSearchField(
                    hint: tr('Search number or customer'),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _Filter(
                          label: tr('All'),
                          selected: _status == null,
                          onTap: () => setState(() => _status = null),
                        ),
                        for (final s in _filters)
                          _Filter(
                            label: s.label,
                            count: statusOf.values.where((v) => v == s).length,
                            selected: _status == s,
                            onTap: () => setState(
                                () => _status = _status == s ? null : s),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (shown.isEmpty)
                    SectionCard(
                      child: all.isEmpty
                          ? EmptyState(
                              icon: isInvoice
                                  ? Icons.description_outlined
                                  : Icons.request_quote_outlined,
                              title: isInvoice
                                  ? tr('No invoices yet')
                                  : tr('No estimates yet'),
                              message: isInvoice
                                  ? tr('Send a customer a proper A4 invoice and '
                                      'track what they still owe.')
                                  : tr('Give a customer a price quote. Turn it '
                                      'into an invoice when they agree.'),
                              action: AppButton(
                                label:
                                    isInvoice ? tr('New invoice') : tr('New estimate'),
                                icon: Icons.add_rounded,
                                expand: false,
                                height: 44,
                                onPressed: _new,
                              ),
                            )
                          : EmptyState(
                              icon: Icons.search_off_rounded,
                              title: tr('Nothing matches'),
                              message: tr('Try another number, name or filter.'),
                            ),
                    )
                  else
                    SectionCard(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      child: Column(
                        children: [
                          for (final (i, inv) in shown.indexed) ...[
                            if (i > 0)
                              Divider(height: 1, color: colors.divider),
                            InvoiceRow(
                              invoice: inv,
                              status: statusOf[inv.id]!,
                              payments: payments,
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Filter extends StatelessWidget {
  final String label;
  final int? count;
  final bool selected;
  final VoidCallback onTap;

  const _Filter({
    required this.label,
    this.count,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(count == null || count == 0 ? label : '$label  $count'),
        selected: selected,
        showCheckmark: false,
        selectedColor: AppTheme.primaryColor,
        labelStyle: TextStyle(
          fontWeight: FontWeight.w600,
          color: selected ? Colors.white : colors.textPrimary,
        ),
        onSelected: (_) => onTap(),
      ),
    );
  }
}

/// One invoice or estimate in a list.
class InvoiceRow extends StatelessWidget {
  final Invoice invoice;
  final InvoiceStatus status;
  final List<DebtPayment> payments;

  const InvoiceRow({
    super.key,
    required this.invoice,
    required this.status,
    required this.payments,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final (color, background) = invoiceStatusColors(context, status);
    final balance = invoice.balance(payments);
    final showBalance = !invoice.isEstimate &&
        balance > 0 &&
        balance < invoice.total - 0.5 &&
        status != InvoiceStatus.cancelled;
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.tile),
      onTap: () => context.push('/invoices/${invoice.id}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Row(
          children: [
            IconChip(
              icon: invoice.isEstimate
                  ? Icons.request_quote_outlined
                  : Icons.description_outlined,
              color: color,
              background: background,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    invoice.customerName.isEmpty
                        ? tr('Walk-in customer')
                        : invoice.customerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${invoice.number} · '
                    '${DateFormat('d MMM').format(invoice.date)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      formatTzs(showBalance ? balance : invoice.total),
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        decoration: status == InvoiceStatus.cancelled
                            ? TextDecoration.lineThrough
                            : null,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: StatusTag(
                      label:
                          showBalance ? tr('{label} · due', {'label': status.label}) : status.label,
                      color: color,
                      background: background,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
