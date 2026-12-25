part of 'staff_edit_page.dart';

/// A person on a computer: a window over the staff list with their name,
/// role and PIN. Same saving as on a phone.
class _DesktopStaffEdit extends StatelessWidget {
  final _StaffEditPageState page;
  final String title;

  const _DesktopStaffEdit({required this.page, required this.title});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final w = p.widget;
    final canRemove = !p._isNew && !p._isOwner && !p._isMe;

    InputDecoration field(String hint, String? error, IconData icon) =>
        windowBox(colors,
                hint: hint,
                prefix: Icon(icon, size: 18, color: colors.textSecondary))
            .copyWith(errorText: error);

    Widget pin(String key, TextEditingController c, String hint,
            String? error) =>
        TextField(
          key: ValueKey(key),
          controller: c,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(StaffMember.maxPin),
          ],
          style: windowFieldText(colors),
          decoration: field(hint, error, Icons.pin_outlined),
        );

    return FormWindow(
      name: 'staff',
      title: title,
      maxWidth: 680,
      onClose: () => w.reset ? context.go('/home') : context.goBack('/staff'),
      onSave: p._valid && !p._saving ? p._save : null,
      saveLabel: w.setup
          ? tr('Turn on PIN login')
          : p._isNew
              ? tr('Add')
              : tr('Save changes'),
      summary: canRemove
          ? Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('staff-remove'),
                onPressed: p._remove,
                icon: Icon(Icons.person_remove_outlined,
                    size: 18, color: colors.danger),
                label: Text(tr('Remove'),
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.danger)),
              ),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (w.setup) ...[
            const SizedBox(height: 8),
            Text(
              tr('You are the owner. Your PIN opens everything, '
                  "including staff and shop settings. Don't share it."),
              style: TextStyle(
                  fontSize: 14.5, height: 1.4, color: colors.textSecondary),
            ),
          ],
          WindowSection(tr('Details')),
          Labelled(
            label: tr('Name'),
            child: TextField(
              key: const ValueKey('staff-name'),
              controller: p._name,
              autofocus: p._isNew,
              textCapitalization: TextCapitalization.words,
              style: windowFieldText(colors),
              decoration: field(tr('e.g. Neema'), p._nameError,
                  Icons.person_outline_rounded),
            ),
          ),
          if (!p._isOwner) ...[
            const SizedBox(height: 16),
            Labelled(
              label: tr('Role'),
              note: p._role.description,
              child: Row(
                children: [
                  for (final (role, label) in [
                    (StaffRole.cashier, tr('Cashier')),
                    (StaffRole.manager, tr('Manager')),
                  ]) ...[
                    ChoiceChip(
                      key: ValueKey('staff-role-${role.name}'),
                      label: Text(label),
                      selected: p._role == role,
                      selectedColor: colors.accent,
                      showCheckmark: false,
                      labelStyle: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: p._role == role
                            ? Colors.white
                            : colors.textPrimary,
                      ),
                      onSelected: (_) =>
                          p._set(() => p._role = role),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ],
          WindowSection(p._pinNeeded ? tr('PIN') : tr('Change PIN')),
          if (!p._pinNeeded)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(tr('Leave empty to keep the current PIN.'),
                  style:
                      TextStyle(fontSize: 14, color: colors.textSecondary)),
            ),
          FieldPair(
            first: Labelled(
              label: p._pinNeeded ? tr('PIN (4 to 6 numbers)') : tr('New PIN'),
              child: pin('staff-pin', p._pin, '••••', p._pinError),
            ),
            second: Labelled(
              label: tr('Repeat the PIN'),
              child: pin('staff-repeat', p._repeat, '••••', p._repeatError),
            ),
          ),
          if (canRemove) ...[
            const SizedBox(height: 12),
            ToggleRow(
              key: const ValueKey('staff-active'),
              title: tr('Can sign in'),
              subtitle: p._active
                  ? tr('Shown on the lock screen')
                  : tr('Hidden until you turn this on'),
              value: p._active,
              onChanged: (v) => p._set(() => p._active = v),
            ),
          ],
        ],
      ),
    );
  }
}
