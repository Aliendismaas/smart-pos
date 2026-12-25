part of 'worker_edit_page.dart';

/// Adding or changing a worker on a computer: a window over the workers
/// with who they are, their pay and their dates. Same saving as on a phone.
class _DesktopWorkerEdit extends StatelessWidget {
  final _WorkerEditPageState page;
  final bool missing;
  final StaffMember? login;
  final String payNote;
  final String? joinNote;
  final String Function(DateTime) date;

  const _DesktopWorkerEdit({
    required this.page,
    required this.missing,
    required this.login,
    required this.payNote,
    required this.joinNote,
    required this.date,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final old = p._old;
    final left = p._left;

    InputDecoration box(String hint, IconData icon) => windowBox(colors,
        hint: hint, prefix: Icon(icon, size: 18, color: colors.textSecondary));
    Widget note(String text) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(text,
              style: TextStyle(
                  fontSize: 13, height: 1.35, color: colors.textMuted)),
        );

    return FormWindow(
      name: 'worker',
      title: old?.name ?? tr('Add worker'),
      onClose: () => context.goBack('/workers'),
      onSave: !missing && p._valid && !p._saving ? p._save : null,
      saveLabel: old == null ? tr('Add worker') : tr('Save changes'),
      summary: old == null
          ? null
          : Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('worker-delete'),
                onPressed: p._delete,
                icon: Icon(AppIcons.delete, size: 18, color: colors.danger),
                label: Text(tr('Delete'),
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.danger)),
              ),
            ),
      child: missing
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: EmptyState(
                icon: Icons.person_off_outlined,
                title: tr('Worker not found'),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                WindowSection(tr('Details')),
                FieldPair(
                  first: Labelled(
                    label: tr('Name'),
                    child: TextField(
                      key: const ValueKey('worker-name'),
                      controller: p._name,
                      autofocus: old == null,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      onChanged: (_) => p._set(() {}),
                      style: windowFieldText(colors),
                      decoration:
                          box(tr('e.g. Neema'), Icons.person_outline_rounded),
                    ),
                  ),
                  second: Labelled(
                    label: tr('WhatsApp number'),
                    child: TextField(
                      key: const ValueKey('worker-phone'),
                      controller: p._phone,
                      keyboardType: TextInputType.phone,
                      style: windowFieldText(colors),
                      decoration: box(tr('Optional, for the salary slip'),
                          Icons.phone_outlined),
                    ),
                  ),
                ),
                if (StaffSession.instance.enabled) ...[
                  const SizedBox(height: 16),
                  Labelled(
                    label: tr('PIN login'),
                    note: login == null
                        ? tr('Choose their PIN login so they can clock '
                            'in and out themselves.')
                        : tr('They can clock in and out themselves '
                            'after typing their PIN.'),
                    child: ChoiceBox(
                      key: const ValueKey('worker-login'),
                      value: login?.name ?? tr("Doesn't use the app"),
                      options: [
                        ('', tr("Doesn't use the app")),
                        for (final m in p._logins) (m.id, m.name),
                      ],
                      selected: p._staffId ?? '',
                      onPicked: (id) => p._set(() {
                        p._staffId = id.isEmpty ? null : id;
                        final member = StaffSession.instance.store.byId(id);
                        if (member != null && p._name.text.trim().isEmpty) {
                          p._name.text = member.name;
                        }
                      }),
                    ),
                  ),
                ],
                WindowSection(tr('Pay')),
                Row(
                  children: [
                    for (final (kind, label) in [
                      (PayKind.monthly, tr('Monthly salary')),
                      (PayKind.daily, tr('Daily wage')),
                    ]) ...[
                      ChoiceChip(
                        key: ValueKey('worker-kind-${kind.name}'),
                        label: Text(label),
                        selected: p._kind == kind,
                        selectedColor: colors.accent,
                        showCheckmark: false,
                        labelStyle: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: p._kind == kind
                              ? Colors.white
                              : colors.textPrimary,
                        ),
                        onSelected: (_) => p._set(() => p._kind = kind),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                FieldPair(
                  first: Labelled(
                    label: p._kind == PayKind.monthly
                        ? tr('Salary a month')
                        : tr('Pay a day'),
                    child: TextField(
                      key: const ValueKey('worker-pay'),
                      controller: p._amount,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      ],
                      onChanged: (_) => p._set(() {}),
                      style: windowFieldText(colors)
                          .copyWith(fontWeight: FontWeight.w700),
                      decoration: windowBox(colors,
                          hint: '0',
                          prefix: Padding(
                            padding:
                                const EdgeInsets.only(left: 16, right: 10),
                            child: Text('TZS',
                                style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: colors.textSecondary)),
                          )),
                    ),
                  ),
                  second: Labelled(
                    label: tr('Paid leave days a month'),
                    child: TextField(
                      key: const ValueKey('worker-leave'),
                      controller: p._leave,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(2),
                      ],
                      style: windowFieldText(colors),
                      decoration: box('0', Icons.beach_access_outlined),
                    ),
                  ),
                ),
                note(payNote),
                WindowSection(tr('Dates')),
                FieldPair(
                  first: Labelled(
                    label: tr('Joined on'),
                    child: PickField(
                      key: const ValueKey('worker-joined'),
                      icon: Icons.calendar_today_outlined,
                      value: date(p._joined),
                      onTap: () => p._pickDate(joining: true),
                    ),
                  ),
                  second: old == null
                      ? const SizedBox()
                      : Labelled(
                          label: tr('Last day'),
                          note: left == null
                              ? tr('Still works here')
                              : tr('Pay stops after this day'),
                          child: Row(
                            children: [
                              Expanded(
                                child: PickField(
                                  key: const ValueKey('worker-left'),
                                  icon: Icons.person_off_outlined,
                                  value: left == null
                                      ? tr('Still works here')
                                      : date(left),
                                  placeholder: left == null,
                                  onTap: () => p._pickDate(joining: false),
                                ),
                              ),
                              if (left != null) ...[
                                const SizedBox(width: 8),
                                IconButton(
                                  key: const ValueKey('worker-left-clear'),
                                  tooltip: tr('Still works here'),
                                  onPressed: () =>
                                      p._set(() => p._left = null),
                                  icon: Icon(AppIcons.close,
                                      size: 20, color: colors.textSecondary),
                                ),
                              ],
                            ],
                          ),
                        ),
                ),
                if (joinNote != null) note(joinNote!),
              ],
            ),
    );
  }
}
