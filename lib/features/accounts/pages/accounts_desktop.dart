part of 'accounts_page.dart';

/// Cash & bank on a computer: the money in each kind of account across
/// the top, the accounts as a table, and beside it what was moved by hand.
/// A row opens the account's history.
class _DesktopAccounts extends StatelessWidget {
  final AccountsPage page;

  const _DesktopAccounts(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Scaffold(
      backgroundColor: colors.panel,
      body: AccountBookBuilder(builder: (context, book) {
        final unchecked =
            book.accounts.where((a) => !book.isChecked(a.id)).toList();
        final entries = AccountStore.entries().take(12).toList();
        final header = DesktopPageHeader(
          icon: AppIcons.bank,
          title: tr('Cash & bank'),
          actions: [
            BarAction(
              key: const ValueKey('accounts-in'),
              icon: Icons.south_west_rounded,
              label: tr('Money in'),
              onTap: () => moveMoney(context, EntryKind.moneyIn, book),
            ),
            BarAction(
              key: const ValueKey('accounts-out'),
              icon: Icons.north_east_rounded,
              label: tr('Money out'),
              onTap: () => moveMoney(context, EntryKind.moneyOut, book),
            ),
            BarAction(
              key: const ValueKey('accounts-new'),
              icon: AppIcons.add,
              label: tr('New account'),
              onTap: () => editAccount(context),
            ),
          ],
          primary: BarAction(
            key: const ValueKey('accounts-move'),
            icon: Icons.swap_horiz_rounded,
            label: tr('Move money'),
            onTap: () => moveMoney(context, EntryKind.transfer, book),
          ),
        );
        int count(AccountKind k) =>
            book.accounts.where((a) => a.kind == k).length;
        final totals = TotalGrid(children: [
          TotalCard(
            key: const ValueKey('accounts-total'),
            icon: AppIcons.safe,
            title: tr('Money in the shop'),
            value: formatTzs(book.total),
            note: trn(book.accounts.length, '{n} account', '{n} accounts'),
            color: colors.accent,
            tinted: true,
          ),
          for (final k in AccountKind.values)
            TotalCard(
              key: ValueKey('accounts-kind-${k.name}'),
              icon: k.icon,
              title: k.label,
              value: formatTzs(AccountsPage._kindTotal(book, k)),
              note: trn(count(k), '{n} account', '{n} accounts'),
              color: accountStyle(colors, k).$2,
            ),
        ]);
        final table = _AccountTable(book: book);
        final side = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (unchecked.isNotEmpty) ...[
              _CheckCard(account: unchecked.first, book: book),
              const SizedBox(height: 20),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text(tr('Moved by hand'),
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary)),
            ),
            if (entries.isEmpty)
              SectionCard(
                child: Text(
                  tr('Money you put in, take out or move between accounts '
                      'shows here.'),
                  style: TextStyle(
                      fontSize: 13.5, height: 1.4, color: colors.textSecondary),
                ),
              )
            else
              MenuGroup(
                key: const ValueKey('accounts-moves'),
                children: [
                  for (final e in entries) page._entry(context, colors, book, e),
                ],
              ),
            const SizedBox(height: 20),
            SectionCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded,
                      size: 20, color: colors.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('Sales, refunds, credit payments, expenses and salaries '
                          'change these by themselves, by how they were paid. '
                          'Card payments go to the bank. The app is not connected '
                          'to your bank, so check the balances now and then.'),
                      style: TextStyle(
                          fontSize: 13.5,
                          height: 1.4,
                          color: colors.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        return LayoutBuilder(builder: (context, box) {
          const padding = EdgeInsets.fromLTRB(28, 24, 28, 24);
          if (box.maxWidth >= 1100 && box.maxHeight >= 560) {
            return Padding(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: 20),
                  totals,
                  const SizedBox(height: 20),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: table),
                        const SizedBox(width: 20),
                        SizedBox(
                          width: 360,
                          child: SingleChildScrollView(child: side),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }
          return SingleChildScrollView(
            key: const ValueKey('accounts-page'),
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                const SizedBox(height: 20),
                totals,
                const SizedBox(height: 20),
                SizedBox(height: 420, child: table),
                const SizedBox(height: 20),
                side,
              ],
            ),
          );
        });
      }),
    );
  }
}

const _typeWidth = 130.0;
const _numberWidth = 140.0;
const _balanceWidth = 140.0;

class _AccountTable extends StatelessWidget {
  final AccountBook book;

  const _AccountTable({required this.book});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return TableCard(
      child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 760;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Text(tr('Accounts'),
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary)),
            ),
            TableHead(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              columns: [
                (tr('Account'), null, false),
                if (wide) (tr('Number'), _numberWidth, false),
                (tr('Type'), _typeWidth, false),
                (tr('Balance'), _balanceWidth, true),
              ],
            ),
            Divider(height: 1, color: colors.divider),
            Expanded(
              child: ListView.builder(
                key: const ValueKey('accounts-list'),
                padding: EdgeInsets.zero,
                itemCount: book.accounts.length,
                itemBuilder: (context, i) {
                  final a = book.accounts[i];
                  return _AccountLine(
                    key: ValueKey('account-${a.id}'),
                    account: a,
                    balance: book.balance(a.id),
                    checked: book.isChecked(a.id),
                    wide: wide,
                  );
                },
              ),
            ),
          ],
        );
      }),
    );
  }
}

class _AccountLine extends StatelessWidget {
  final MoneyAccount account;
  final double balance;
  final bool checked;
  final bool wide;

  const _AccountLine({
    super.key,
    required this.account,
    required this.balance,
    required this.checked,
    required this.wide,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final a = account;
    final (icon, color, soft) = accountStyle(colors, a.kind);
    final cell = TextStyle(fontSize: 14.5, color: colors.textSecondary);
    return InkWell(
      onTap: () => context.push('/accounts/${a.id}'),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.divider)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Row(
            children: [
              IconChip(icon: icon, color: color, background: soft),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary)),
                    if (!checked)
                      Text(tr('Balance not checked yet'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13, color: colors.warning)),
                  ],
                ),
              ),
              if (wide)
                SizedBox(
                  width: _numberWidth,
                  child: Text(a.number.isEmpty ? '—' : a.number,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: cell),
                ),
              SizedBox(
                width: _typeWidth,
                child: Text(a.kind.label,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: cell),
              ),
              SizedBox(
                width: _balanceWidth,
                child: Text(formatTzs(balance),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: balance < 0
                            ? colors.danger
                            : colors.textPrimary)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
