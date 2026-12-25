part of 'customers_page.dart';

/// Customers on a computer: what is owed across the top, then everyone as
/// a table with who owes, since when and what they promised. A row opens
/// the customer as a window.
class _DesktopCustomers extends StatelessWidget {
  final _CustomersPageState page;

  const _DesktopCustomers(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            p._searchFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.f1):
            p._searchFocus.requestFocus,
      },
      child: Scaffold(
        backgroundColor: colors.panel,
        body: AccountsBuilder(builder: (context, accounts) {
          final now = DateTime.now();
          final all = accounts.values.toList()
            ..sort((a, b) => a.customer.name
                .toLowerCase()
                .compareTo(b.customer.name.toLowerCase()));
          final owing = all.where((a) => a.balance > 0.5).toList();
          final owed = owing.fold<double>(0, (sum, a) => sum + a.balance);
          final month = DateTime(now.year, now.month);
          final collected = all.fold<double>(
              0,
              (sum, a) =>
                  sum +
                  a.payments
                      .where((x) => !x.time.isBefore(month))
                      .fold<double>(0, (s, x) => s + x.amount));
          final today = DateTime(now.year, now.month, now.day);
          final late = owing.where((a) {
            final day = a.promise;
            return day != null && day.isBefore(today);
          }).length;

          final q = p._query.trim().toLowerCase();
          final digits = q.replaceAll(RegExp(r'\D'), '');
          final shown = (p._owingOnly ? owing : all).where((a) {
            if (q.isEmpty) return true;
            if (a.customer.name.toLowerCase().contains(q)) return true;
            final phone = a.customer.phone.replaceAll(RegExp(r'\D'), '');
            return digits.isNotEmpty && phone.contains(digits);
          }).toList();

          final header = DesktopPageHeader(
            icon: AppIcons.customers,
            title: tr('Customers'),
            primary: BarAction(
              key: const ValueKey('customers-add'),
              icon: AppIcons.addCustomer,
              label: tr('Add customer'),
              onTap: p._add,
            ),
          );
          final totals = TotalGrid(children: [
            TotalCard(
              key: const ValueKey('customers-owed'),
              icon: AppIcons.cash,
              title: tr('Owed to you'),
              value: formatTzs(owed),
              color: colors.accent,
              tinted: true,
              onTap: () => p._set(() => p._owingOnly = true),
            ),
            TotalCard(
              key: const ValueKey('customers-owing'),
              icon: AppIcons.clock,
              title: tr('Owe money'),
              value: '${owing.length}',
              note: late > 0
                  ? trn(late, '{n} past their promise',
                      '{n} past their promise')
                  : null,
              color: colors.danger,
              onTap: () => p._set(() => p._owingOnly = true),
            ),
            TotalCard(
              key: const ValueKey('customers-collected'),
              icon: AppIcons.done,
              title: tr('Collected this month'),
              value: formatTzs(collected),
              color: colors.success,
            ),
            TotalCard(
              key: const ValueKey('customers-count'),
              icon: AppIcons.customers,
              title: tr('Customers'),
              value: '${all.length}',
              color: colors.coral,
              onTap: () => p._set(() => p._owingOnly = false),
            ),
          ]);
          final table = _CustomerTable(
            page: p,
            all: all,
            owing: owing,
            shown: shown,
            now: now,
          );

          return LayoutBuilder(builder: (context, box) {
            const padding = EdgeInsets.fromLTRB(28, 24, 28, 24);
            if (box.maxHeight >= 560) {
              return Padding(
                padding: padding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    const SizedBox(height: 20),
                    totals,
                    const SizedBox(height: 20),
                    Expanded(child: table),
                  ],
                ),
              );
            }
            return SingleChildScrollView(
              key: const ValueKey('customers-page'),
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: 20),
                  totals,
                  const SizedBox(height: 20),
                  SizedBox(height: 460, child: table),
                ],
              ),
            );
          });
        }),
      ),
    );
  }
}

const _phoneWidth = 150.0;
const _sinceWidth = 130.0;
const _promiseWidth = 130.0;
const _spentWidth = 140.0;
const _owesWidth = 150.0;

class _CustomerTable extends StatelessWidget {
  final _CustomersPageState page;
  final List<CustomerAccount> all;
  final List<CustomerAccount> owing;
  final List<CustomerAccount> shown;
  final DateTime now;

  const _CustomerTable({
    required this.page,
    required this.all,
    required this.owing,
    required this.shown,
    required this.now,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final q = p._query.trim();
    return TableCard(
      child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 860;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 18, 14),
              child: Row(
                children: [
                  CountChip(
                    key: const ValueKey('customers-filter-all'),
                    label: tr('Everyone'),
                    count: all.length,
                    selected: !p._owingOnly,
                    onTap: () => p._set(() => p._owingOnly = false),
                  ),
                  const SizedBox(width: 8),
                  CountChip(
                    key: const ValueKey('customers-filter-owing'),
                    label: tr('Owe money'),
                    count: owing.length,
                    selected: p._owingOnly,
                    onTap: () => p._set(() => p._owingOnly = true),
                  ),
                  const Spacer(),
                  SizedBox(
                    width: wide ? 280 : 220,
                    child: TableSearchBox(
                      key: const ValueKey('customers-search'),
                      controller: p._search,
                      focusNode: p._searchFocus,
                      hint: tr('Name or phone'),
                      onChanged: () =>
                          p._set(() => p._query = p._search.text),
                    ),
                  ),
                ],
              ),
            ),
            TableHead(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              columns: [
                (tr('Customer'), null, false),
                if (wide) (tr('Phone'), _phoneWidth, false),
                (tr('Owes since'), _sinceWidth, false),
                (tr('Promised'), _promiseWidth, false),
                if (wide) (tr('Bought in all'), _spentWidth, true),
                (tr('Owes'), _owesWidth, true),
              ],
            ),
            Divider(height: 1, color: colors.divider),
            Expanded(
              child: shown.isEmpty
                  ? SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: all.isEmpty
                            ? EmptyState(
                                icon: Icons.people_alt_outlined,
                                title: tr('No customers yet'),
                                message: tr(
                                    'Add customers to sell on credit and '
                                    'keep track of who owes you.'),
                                action: AppButton(
                                  label: tr('Add customer'),
                                  icon: Icons.person_add_alt_1_rounded,
                                  expand: false,
                                  height: 44,
                                  onPressed: p._add,
                                ),
                              )
                            : EmptyState(
                                icon: p._owingOnly && q.isEmpty
                                    ? Icons.check_circle_outline_rounded
                                    : Icons.search_off_rounded,
                                title: p._owingOnly && q.isEmpty
                                    ? tr('Nobody owes you')
                                    : tr('Nothing matches'),
                                message: p._owingOnly && q.isEmpty
                                    ? tr('All credit has been paid back.')
                                    : tr('Try another name or phone number.'),
                              ),
                      ),
                    )
                  : ListView.builder(
                      key: const ValueKey('customers-list'),
                      padding: EdgeInsets.zero,
                      itemCount: shown.length,
                      itemBuilder: (context, i) => _CustomerLine(
                        key: ValueKey('customer-${shown[i].customer.id}'),
                        account: shown[i],
                        wide: wide,
                        now: now,
                      ),
                    ),
            ),
          ],
        );
      }),
    );
  }
}

class _CustomerLine extends StatelessWidget {
  final CustomerAccount account;
  final bool wide;
  final DateTime now;

  const _CustomerLine({
    super.key,
    required this.account,
    required this.wide,
    required this.now,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final a = account;
    final c = a.customer;
    final cell = TextStyle(fontSize: 14.5, color: colors.textSecondary);
    final date = DateFormat('d MMM y');
    final since = a.owingSince;
    final promise = a.promise;
    final today = DateTime(now.year, now.month, now.day);
    final broken = promise != null && promise.isBefore(today);
    return InkWell(
      onTap: () => context.push('/customers/${c.id}'),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.divider)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
          child: Row(
            children: [
              LetterAvatar(text: c.name),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary)),
                    if (!wide && c.phone.isNotEmpty)
                      Text(c.phone,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13, color: colors.textMuted)),
                  ],
                ),
              ),
              if (wide)
                SizedBox(
                  width: _phoneWidth,
                  child: Text(c.phone.isEmpty ? '—' : c.phone,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: cell),
                ),
              SizedBox(
                width: _sinceWidth,
                child: Text(since == null ? '—' : date.format(since),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: cell),
              ),
              SizedBox(
                width: _promiseWidth,
                child: Text(promise == null ? '—' : date.format(promise),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: broken
                        ? cell.copyWith(
                            color: colors.danger, fontWeight: FontWeight.w600)
                        : cell),
              ),
              if (wide)
                SizedBox(
                  width: _spentWidth,
                  child: Text(formatTzs(a.totalSpent),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: cell),
                ),
              SizedBox(
                width: _owesWidth,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: OwedTag(balance: a.balance),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One customer on a computer: what they owe and have bought on top, the
/// history beside their details.
class _DesktopCustomer extends StatelessWidget {
  final _CustomerView view;
  final LoyaltyRules rules;
  final int points;
  final List<Widget> history;
  final bool late;
  final bool canGive;

  const _DesktopCustomer({
    required this.view,
    required this.rules,
    required this.points,
    required this.history,
    required this.late,
    required this.canGive,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final account = view.account;
    final c = account.customer;
    final balance = account.balance;
    final owes = balance > 0.5;
    final promise = account.promise;

    final (String tag, Color tagColor, Color tagBackground) = owes
        ? (tr('Owes you'), colors.danger, colors.dangerSoft)
        : balance < -0.5
            ? (tr('Paid in advance'), colors.accent, colors.accentSoft)
            : (tr('All paid up'), colors.success, colors.successSoft);

    final details = DetailPanel(
      key: const ValueKey('customer-details'),
      title: tr('Details'),
      child: Column(children: [
        FactRow(tr('Phone'), c.phone.isEmpty ? '—' : c.phone),
        FactRow(tr('Customer since'), DateFormat('d MMM y').format(c.createdAt)),
        if (owes)
          FactRow(
            key: const ValueKey('promise'),
            tr('Promised to pay'),
            promise == null
                ? tr('No date')
                : DateFormat('d MMM y').format(promise),
            onTap: () => view._pickPromise(context),
          ),
        if (owes && late)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                Icon(AppIcons.warning, size: 16, color: colors.danger),
                const SizedBox(width: 6),
                Text(tr('That day has passed'),
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: colors.danger)),
              ],
            ),
          ),
        if (rules.on || points != 0)
          FactRow(
            key: const ValueKey('customer-points'),
            tr('Loyalty points'),
            '${formatAmount(points.toDouble())} · '
                '${formatTzs(rules.worth(points))}',
            onTap: canGive ? () => view._givePoints(context, points) : null,
          ),
      ]),
    );

    final historyPanel = DetailPanel(
      key: const ValueKey('customer-history'),
      title: tr('History'),
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
      child: history.isEmpty
          ? Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              child: EmptyState(
                icon: Icons.history_rounded,
                title: tr('Nothing yet'),
                message: tr('Sales to this customer and payments '
                    'they make will show here.'),
              ),
            )
          : Column(
              children: [
                for (final (i, row) in history.indexed) ...[
                  if (i > 0) Divider(height: 1, color: colors.divider),
                  row,
                ],
              ],
            ),
    );

    return DetailScaffold(
      listKey: const ValueKey('customer-page'),
      header: DetailHeader(
        title: c.name,
        backTo: '/customers',
        tag: DetailTag(
            label: tag, color: tagColor, background: tagBackground),
        actions: [
          if (owes)
            BarAction(
              key: const ValueKey('remind-debt'),
              icon: Icons.chat_outlined,
              label: tr('Remind on WhatsApp'),
              onTap: () => view._remind(context),
            ),
          BarAction(
            key: const ValueKey('customer-edit'),
            icon: AppIcons.edit,
            label: tr('Edit'),
            onTap: () => showCustomerForm(context, existing: c),
          ),
        ],
        danger: BarAction(
          key: const ValueKey('customer-delete'),
          icon: AppIcons.delete,
          label: owes
              ? tr('Customers who owe money can\'t be deleted.')
              : tr('Delete customer'),
          onTap: owes ? null : () => view._deleteCustomer(context),
        ),
        primary: BarAction(
          key: const ValueKey('customer-record-payment'),
          icon: Icons.payments_outlined,
          label: tr('Record payment'),
          onTap: () => view._recordPayment(context),
        ),
      ),
      children: [
        TotalGrid(children: [
          TotalCard(
            key: const ValueKey('customer-balance'),
            icon: AppIcons.wallet,
            title: owes
                ? tr('Owes you')
                : balance < -0.5
                    ? tr('Paid in advance')
                    : tr('Balance'),
            value: formatTzs(balance.abs()),
            note: owes && promise != null
                ? tr('Promised for {day}',
                    {'day': DateFormat('d MMM').format(promise)})
                : null,
            color: owes ? colors.danger : colors.success,
            tinted: true,
          ),
          TotalCard(
            key: const ValueKey('customer-bought'),
            icon: Icons.shopping_bag_outlined,
            title: tr('Total bought'),
            value: formatTzs(account.totalSpent),
            note: trn(account.sales.where((s) => !s.isReturn).length,
                '{n} sale', '{n} sales'),
            color: colors.accent,
          ),
          TotalCard(
            key: const ValueKey('customer-credit'),
            icon: Icons.schedule_rounded,
            title: tr('Bought on credit'),
            value: formatTzs(account.onCredit),
            color: colors.warning,
          ),
          TotalCard(
            key: const ValueKey('customer-paid'),
            icon: Icons.check_circle_outline_rounded,
            title: tr('Paid back'),
            value: formatTzs(account.paid),
            note: trn(account.payments.length, '{n} payment', '{n} payments'),
            color: colors.success,
          ),
        ]),
        const SizedBox(height: 20),
        DetailColumns(main: historyPanel, side: details, sideWidth: 380),
      ],
    );
  }
}
