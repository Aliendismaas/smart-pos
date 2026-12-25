part of 'reminders_page.dart';

/// Reminders on a computer: one table of everything that needs the shop
/// now, with a chip for each kind. A row opens what it is about.
class _DesktopReminders extends StatefulWidget {
  final RemindersPage page;

  const _DesktopReminders(this.page);

  @override
  State<_DesktopReminders> createState() => _DesktopRemindersState();
}

class _DesktopRemindersState extends State<_DesktopReminders> {
  ReminderKind? _kind;

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final page = widget.page;
    context.watch<ShopBloc>();
    return Scaffold(
      backgroundColor: colors.panel,
      body: ListenableBuilder(
        listenable: ReminderSettings.changes,
        builder: (context, _) {
          final items = remindersNow(context, now: page.now);
          final kinds = [
            for (final k in ReminderKind.values)
              if (items.any((i) => i.kind == k)) k,
          ];
          final kind = kinds.contains(_kind) ? _kind : null;
          final shown = [
            for (final i in items)
              if (kind == null || i.kind == kind) i,
          ];
          final header = DesktopPageHeader(
            icon: AppIcons.bell,
            title: tr('Reminders'),
            actions: [
              if (page._canChange)
                BarAction(
                  key: const ValueKey('reminders-settings'),
                  icon: Icons.tune_rounded,
                  label: tr('Reminder settings'),
                  onTap: () => context.push('/reminders/settings'),
                ),
            ],
          );
          final table = TableCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 18, 14),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                        CountChip(
                          key: const ValueKey('reminders-kind-all'),
                          label: tr('All'),
                          count: items.length,
                          selected: kind == null,
                          onTap: () => setState(() => _kind = null),
                        ),
                        for (final k in kinds) ...[
                          CountChip(
                            key: ValueKey('reminders-kind-${k.name}'),
                            label: k.label,
                            count: items.where((i) => i.kind == k).length,
                            selected: kind == k,
                            onTap: () => setState(() => _kind = k),
                          ),
                        ],
                      ]
                  ),
                ),
                Divider(height: 1, color: colors.divider),
                Expanded(
                  child: shown.isEmpty
                      ? SingleChildScrollView(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: EmptyState(
                              icon: Icons.check_circle_outline_rounded,
                              title: tr('Nothing to do now'),
                              message: tr('Debts, low stock and expiry dates '
                                  'show here when they need you.'),
                            ),
                          ),
                        )
                      : ListView.builder(
                          key: const ValueKey('reminders-list'),
                          padding: EdgeInsets.zero,
                          itemCount: shown.length,
                          itemBuilder: (context, i) => _ReminderLine(
                            key: ValueKey('reminder-$i'),
                            item: shown[i],
                            onOpen: () => page._open(context, shown[i].route),
                            onRemind: shown[i].account == null
                                ? null
                                : () => page._remind(context, shown[i]),
                          ),
                        ),
                ),
              ],
            ),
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
                    Expanded(child: table),
                  ],
                ),
              );
            }
            return SingleChildScrollView(
              key: const ValueKey('reminders-page'),
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: 20),
                  SizedBox(height: 460, child: table),
                ],
              ),
            );
          });
        },
      ),
    );
  }
}

class _ReminderLine extends StatelessWidget {
  final ReminderItem item;
  final VoidCallback onOpen;
  final VoidCallback? onRemind;

  const _ReminderLine({
    super.key,
    required this.item,
    required this.onOpen,
    required this.onRemind,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final color = item.urgent ? colors.danger : colors.warning;
    return InkWell(
      onTap: onOpen,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.divider)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
          child: Row(
            children: [
              IconChip(
                icon: item.kind.icon,
                color: color,
                background: item.urgent ? colors.dangerSoft : colors.warningSoft,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary)),
                    Text(item.detail,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13.5, color: colors.textSecondary)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 190,
                child: Text(item.kind.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: 14, color: colors.textSecondary)),
              ),
              SizedBox(
                width: 48,
                child: onRemind == null
                    ? null
                    : IconButton(
                        tooltip: tr('Remind on WhatsApp'),
                        onPressed: onRemind,
                        icon: Icon(Icons.chat_outlined, color: colors.success),
                      ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
