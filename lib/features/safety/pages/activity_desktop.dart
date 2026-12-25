part of 'activity_page.dart';

/// The activity log on a computer: one table, newest first, with the kinds
/// as chips and a search above it.
class _DesktopActivity extends StatelessWidget {
  final _ActivityPageState page;

  const _DesktopActivity(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    return Scaffold(
      backgroundColor: colors.panel,
      body: ListenableBuilder(
        listenable: ActivityLog.changes ?? Listenable.merge(const []),
        builder: (context, _) {
          final all = ActivityLog.all();
          bool inGroup(ActivityEntry e, ActivityGroup? g) =>
              g == null || e.kind.group == g;
          final shown = all.where(p._matches).toList();
          final header = DesktopPageHeader(
            icon: AppIcons.history,
            title: tr('Activity log'),
          );
          final table = TableCard(
            child: LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth >= 900;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 18, 14),
                    // Chips and search share a line when they fit; on a
                    // narrower window the search moves under the chips.
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 16,
                      runSpacing: 12,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final g in [null, ...ActivityGroup.values])
                              CountChip(
                                key: ValueKey(
                                    'activity-group-${g?.name ?? 'all'}'),
                                label: g?.label ?? tr('All'),
                                count: all.where((e) => inGroup(e, g)).length,
                                selected: p._group == g,
                                onTap: () => p._set(() => p._group = g),
                              ),
                          ],
                        ),
                        SizedBox(
                          width: wide ? 300 : 220,
                          child: AppSearchField(
                            key: const ValueKey('activity-search'),
                            hint: tr('Search person or item'),
                            onChanged: (v) => p._set(() => p._query = v),
                          ),
                        ),
                      ],
                    ),
                  ),
                  TableHead(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                    columns: [
                      (tr('When'), _whenWidth, false),
                      (tr('What happened'), null, false),
                      (tr('By'), _byWidth, false),
                      if (wide) (tr('Device'), _deviceWidth, false),
                    ],
                  ),
                  Divider(height: 1, color: colors.divider),
                  Expanded(
                    child: shown.isEmpty
                        ? SingleChildScrollView(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(vertical: 24),
                              child: EmptyState(
                                icon: Icons.manage_search_rounded,
                                title: tr('Nothing here yet'),
                                message: tr('Price changes, deletes, refunds, '
                                    'stock, cash and staff changes show here.'),
                              ),
                            ),
                          )
                        : ListView.builder(
                            key: const ValueKey('activity-list'),
                            padding: EdgeInsets.zero,
                            itemCount: shown.length
                                .clamp(0, _ActivityPageState._limit),
                            itemBuilder: (context, i) => _ActivityLine(
                              key: ValueKey('activity-${shown[i].id}'),
                              entry: shown[i],
                              wide: wide,
                            ),
                          ),
                  ),
                  if (shown.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                      child: Text(
                        shown.length > _ActivityPageState._limit
                            ? tr(
                                'Showing the latest {limit}. Search to find '
                                'older ones.',
                                {'limit': _ActivityPageState._limit})
                            : tr('Kept for 6 months. Sales are on the Sales '
                                'tab, with who served.'),
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary),
                      ),
                    ),
                ],
              );
            }),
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
              key: const ValueKey('activity-page'),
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

const _whenWidth = 140.0;
const _byWidth = 150.0;
const _deviceWidth = 160.0;

class _ActivityLine extends StatelessWidget {
  final ActivityEntry entry;
  final bool wide;

  const _ActivityLine({super.key, required this.entry, required this.wide});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final row = ActivityRow(entry: entry);
    final (color, background) = ActivityRow._colors(entry.kind, colors);
    final subject = row._subject;
    final note = row._note;
    final now = ActivityLog.now();
    final t = entry.time;
    final today = t.year == now.year && t.month == now.month && t.day == now.day;
    final small =
        TextStyle(fontSize: 13.5, height: 1.35, color: colors.textSecondary);
    final cell = TextStyle(fontSize: 14, color: colors.textSecondary);
    final details = [
      if (subject.isNotEmpty || entry.amount != null)
        [
          if (subject.isNotEmpty) subject,
          if (entry.amount != null) formatTzs(entry.amount!),
        ].join(' · '),
      for (final c in entry.changes) ActivityRow._change(c),
      if (note.isNotEmpty) note,
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.divider)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: _whenWidth,
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                    today
                        ? tr('Today, {time}',
                            {'time': DateFormat('HH:mm').format(t)})
                        : DateFormat(
                                t.year == now.year ? 'd MMM, HH:mm' : 'd MMM y')
                            .format(t),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: cell),
              ),
            ),
            IconChip(
                icon: ActivityRow._icon(entry.kind),
                color: color,
                background: background),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.kind.label,
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary)),
                  for (final (i, d) in details.indexed)
                    Text(d,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: i == 0 && (subject.isNotEmpty ||
                                entry.amount != null)
                            ? small.copyWith(color: colors.textPrimary)
                            : small),
                ],
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: _byWidth,
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(entry.byName.isEmpty ? '—' : entry.byName,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: cell),
              ),
            ),
            if (wide)
              SizedBox(
                width: _deviceWidth,
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(entry.device.isEmpty ? '—' : entry.device,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: cell),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
