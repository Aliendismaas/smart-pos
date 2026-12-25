part of 'reminders_page.dart';

/// Reminder settings on a computer: what to be reminded about on the
/// left, how early on the right. Changes are kept as soon as they are made.
class _DesktopReminderSettings extends StatelessWidget {
  final _ReminderSettingsPageState page;

  const _DesktopReminderSettings(this.page);

  /// What each kind looks at, in a line.
  static String _about(ReminderKind kind) => switch (kind) {
        ReminderKind.debts =>
          tr('Debts that are old, or due on the day promised'),
        ReminderKind.stock => tr('Products that are low or out of stock'),
        ReminderKind.expiry => tr('Batches that expired or expire soon'),
        ReminderKind.orders => tr('Orders from suppliers due to arrive'),
        ReminderKind.expenses =>
          tr('Expenses paid last month and not added yet'),
      };

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final s = p._settings;
    final kinds = [
      for (final k in ReminderKind.values)
        if (k.allowed) k,
    ];
    final on = kinds.where((k) => !s.off.contains(k)).length;

    final about = _Card(
      key: const ValueKey('reminders-about'),
      title: tr('Remind me about'),
      trailing: Text(
        tr('{on} of {all} on', {'on': on, 'all': kinds.length}),
        style: TextStyle(fontSize: 13, color: colors.textSecondary),
      ),
      children: [
        for (final (i, kind) in kinds.indexed) ...[
          if (i > 0) Divider(height: 1, color: colors.divider),
          InkWell(
            key: ValueKey('reminders-${kind.name}'),
            onTap: () => p._flip(kind),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                children: [
                  IconChip(
                    icon: kind.icon,
                    color: colors.accent,
                    background: colors.accentSoft,
                    size: 38,
                    iconSize: 19,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(kind.label,
                            style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary)),
                        const SizedBox(height: 2),
                        Text(_about(kind),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12.5,
                                color: colors.textSecondary)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Switch(
                    value: !s.off.contains(kind),
                    onChanged: (_) => p._flip(kind),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );

    Widget when({
      required Key key,
      required IconData icon,
      required String title,
      required String hint,
      required List<int> choices,
      required int value,
      required ValueChanged<int> onChanged,
    }) =>
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 19, color: colors.textSecondary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(title,
                        style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary)),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 29, top: 2, bottom: 12),
                child: Text(hint,
                    style: TextStyle(
                        fontSize: 12.5, color: colors.textSecondary)),
              ),
              PillToggle<int>(
                key: key,
                trackColor: colors.stepperBg,
                value: value,
                options: [
                  for (final d in choices)
                    PillOption(d, trn(d, '{n} day', '{n} days')),
                ],
                onChanged: onChanged,
              ),
            ],
          ),
        );

    final whenCard = _Card(
      key: const ValueKey('reminders-when'),
      title: tr('When'),
      children: [
        when(
          key: const ValueKey('reminders-debt-days'),
          icon: Icons.people_alt_outlined,
          title: tr('Remind about a debt after'),
          hint: tr('Or on the day they promised to pay'),
          choices: ReminderSettings.debtChoices,
          value: s.debtDays,
          onChanged: (d) => p._save(s.copyWith(debtDays: d)),
        ),
        if (ReminderKind.expiry.allowed) ...[
          Divider(height: 1, color: colors.divider),
          when(
            key: const ValueKey('reminders-expiry-days'),
            icon: Icons.event_busy_outlined,
            title: tr('Warn before the date'),
            hint: tr('For products with an expiry date'),
            choices: ExpiryWarning.choices,
            value: ExpiryWarning.days,
            onChanged: p._setExpiryDays,
          ),
        ],
      ],
    );

    final where = SectionCard(
      key: const ValueKey('reminders-where'),
      color: colors.accentSoft,
      padding: const EdgeInsets.all(18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(AppIcons.bell, size: 20, color: colors.accent),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              tr('On this computer, reminders show under the bell at the top '
                  'and on the Reminders page. Changes are kept right away.'),
              style: TextStyle(
                  fontSize: 13, height: 1.45, color: colors.textPrimary),
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: colors.panel,
      body: SingleChildScrollView(
        key: const ValueKey('reminder-settings-page'),
        primary: false,
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DesktopPageHeader(
              icon: Icons.tune_rounded,
              title: tr('Reminder settings'),
              actions: [
                BarAction(
                  key: const ValueKey('reminders-open'),
                  icon: AppIcons.bell,
                  label: tr('Reminders'),
                  onTap: () => context.goBack('/reminders'),
                ),
              ],
            ),
            const SizedBox(height: 20),
            LayoutBuilder(builder: (context, box) {
              final right = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [whenCard, const SizedBox(height: 16), where],
              );
              if (box.maxWidth < 900) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [about, const SizedBox(height: 20), right],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: about),
                  const SizedBox(width: 20),
                  SizedBox(
                      width: box.maxWidth >= 1200 ? 500 : 420, child: right),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }
}

/// A card with a title row and rows under it.
class _Card extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final List<Widget> children;

  const _Card(
      {super.key, required this.title, this.trailing, required this.children});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SectionCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(title,
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary)),
                ),
                if (trailing != null) trailing!,
              ],
            ),
          ),
          Divider(height: 1, color: colors.divider),
          ...children,
        ],
      ),
    );
  }
}
