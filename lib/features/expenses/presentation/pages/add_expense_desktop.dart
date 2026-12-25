part of 'add_expense_page.dart';

/// Recording an expense on a computer: a window over the expenses, with
/// the amount and date side by side, then what it was for and how it was
/// paid. Same saving as on a phone.
class _DesktopExpense extends StatelessWidget {
  final _AddExpensePageState page;
  final String dateLabel;

  const _DesktopExpense({required this.page, required this.dateLabel});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final expenses = context.select((ExpenseBloc b) => b.state.allExpenses);
    final types = ExpenseTypes.all(expenses);
    final type = p._type;
    final value = p._value;

    return FormWindow(
      name: 'expense',
      title: p._editing == null ? tr('Add expense') : tr('Edit expense'),
      onClose: () => context.goBack('/expenses'),
      onSave: p._canSave ? p._save : null,
      saveLabel: p._editing == null ? tr('Save expense') : tr('Save changes'),
      summary: value == null || value <= 0
          ? null
          : Text(formatTzs(value),
              key: const ValueKey('expense-summary'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WindowSection(tr('Details')),
          FieldPair(
            first: Labelled(
              label: tr('Amount spent'),
              child: TextField(
                key: const ValueKey('expense-amount'),
                controller: p._amount,
                autofocus: p._editing == null && p.widget.template == null,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                onChanged: (_) => p._set(() {}),
                style: windowFieldText(colors).copyWith(
                    fontSize: 18, fontWeight: FontWeight.w700),
                decoration: windowBox(colors,
                    hint: '0',
                    prefix: Padding(
                      padding: const EdgeInsets.only(left: 16, right: 10),
                      child: Text('TZS',
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: colors.textSecondary)),
                    )),
              ),
            ),
            second: Labelled(
              label: tr('Date'),
              child: PickField(
                key: const ValueKey('expense-date'),
                icon: Icons.calendar_today_outlined,
                value: dateLabel,
                onTap: p._pickDate,
              ),
            ),
          ),
          const SizedBox(height: 16),
          FieldPair(
            first: Labelled(
              label: tr('Spent on'),
              note: p._isSalary
                  ? tr('This is a salary payment. Changing the amount '
                      'changes what is left to pay them.')
                  : null,
              child: p._isSalary
                  ? PickField(
                      icon: ExpenseTypes.iconFor(type ?? ''),
                      value: type == null ? '' : trData(type),
                      onTap: null,
                    )
                  : ChoiceBox(
                      key: const ValueKey('expense-type'),
                      value: type == null ? tr('Choose a type') : trData(type),
                      options: [
                        for (final t in types) (t.name, trData(t.name)),
                      ],
                      selected: type ?? '',
                      onPicked: (name) => p._set(() => p._type = name),
                      newLabel: tr('New type'),
                      onNew: p._newType,
                    ),
            ),
            second: Labelled(
              label: tr('Paid by'),
              child: ChoiceBox(
                key: const ValueKey('expense-paid-by'),
                value: paidByLabel(p._paidBy),
                options: [
                  for (final (value, label) in expensePaidBy)
                    (value, tr(label)),
                ],
                selected: p._paidBy,
                onPicked: (v) => p._set(() {
                  p._paidBy = v;
                  p._fromDrawer = v == 'Cash';
                }),
              ),
            ),
          ),
          if (p._paidBy == 'Cash') ...[
            const SizedBox(height: 6),
            ToggleRow(
              key: const ValueKey('expense-from-drawer'),
              title: tr('Taken from the cash drawer'),
              subtitle: tr('End of day will expect this much less cash'),
              value: p._fromDrawer,
              onChanged: (v) => p._set(() => p._fromDrawer = v),
            ),
          ],
          const SizedBox(height: 12),
          Labelled(
            label: tr('Note'),
            child: TextField(
              key: const ValueKey('expense-note'),
              controller: p._note,
              textCapitalization: TextCapitalization.sentences,
              style: windowFieldText(colors),
              decoration:
                  windowBox(colors, hint: tr('Note (e.g. October rent)')),
            ),
          ),
          if (!p._isSalary) ...[
            const SizedBox(height: 6),
            ToggleRow(
              key: const ValueKey('expense-repeats'),
              title: tr('Repeats every month'),
              subtitle: tr('Reminds you to add it next month'),
              value: p._repeats,
              onChanged: (v) => p._set(() => p._repeats = v),
            ),
          ],
          WindowSection(tr('Bill photo')),
          _PhotoRow(path: p._photoPath, onTap: p._pickPhoto),
        ],
      ),
    );
  }
}
