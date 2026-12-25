part of 'recycle_bin_page.dart';

/// The recycle bin on a computer: deleted things as a table, a chip for
/// each kind, and Restore on every row.
class _DesktopRecycleBin extends StatefulWidget {
  final _RecycleBinPageState page;

  const _DesktopRecycleBin(this.page);

  @override
  State<_DesktopRecycleBin> createState() => _DesktopRecycleBinState();
}

class _DesktopRecycleBinState extends State<_DesktopRecycleBin> {
  String? _type;

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = widget.page;
    return Scaffold(
      backgroundColor: colors.panel,
      body: ListenableBuilder(
        listenable: RecycleBin.changes ?? Listenable.merge(const []),
        builder: (context, _) {
          final all = RecycleBin.items();
          final types = <String, int>{};
          for (final i in all) {
            types[i.typeLabel] = (types[i.typeLabel] ?? 0) + 1;
          }
          final type = types.containsKey(_type) ? _type : null;
          final q = p._query.trim().toLowerCase();
          final shown = [
            for (final i in all)
              if ((type == null || i.typeLabel == type) &&
                  (q.isEmpty ||
                      i.name.toLowerCase().contains(q) ||
                      i.typeLabel.toLowerCase().contains(q)))
                i,
          ];
          final header = DesktopPageHeader(
            icon: AppIcons.delete,
            title: tr('Recycle bin'),
            actions: [
              if (all.isNotEmpty && p._canErase)
                BarAction(
                  key: const ValueKey('bin-empty'),
                  icon: Icons.delete_forever_outlined,
                  label: tr('Empty recycle bin'),
                  onTap: () => p._empty(all.length),
                ),
            ],
          );
          final table = TableCard(
            child: LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth >= 900;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 18, 14),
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
                            CountChip(
                              key: const ValueKey('bin-type-all'),
                              label: tr('All'),
                              count: all.length,
                              selected: type == null,
                              onTap: () => setState(() => _type = null),
                            ),
                            for (final t in types.entries) ...[
                              CountChip(
                                key: ValueKey('bin-type-${t.key}'),
                                label: t.key,
                                count: t.value,
                                selected: type == t.key,
                                onTap: () =>
                                    setState(() => _type = t.key),
                              ),
                            ],
                          ]
                        ),
                        SizedBox(
                          width: wide ? 300 : 220,
                          child: AppSearchField(
                            key: const ValueKey('bin-search'),
                            hint: tr('Search deleted items'),
                            onChanged: (v) => p._set(() => p._query = v),
                          ),
                        ),
                      ],
                    ),
                  ),
                  TableHead(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                    columns: [
                      (tr('Item'), null, false),
                      if (wide) (tr('Deleted'), _deletedWidth, false),
                      if (wide) (tr('By'), _byWidth, false),
                      (tr('Time left'), _leftWidth, false),
                      ('', _actionsWidth, true),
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
                                icon: Icons.delete_outline_rounded,
                                title: all.isEmpty
                                    ? tr('Nothing deleted')
                                    : tr('No matches'),
                                message: all.isEmpty
                                    ? tr('Products, customers, payments, '
                                        'expenses and estimates you delete '
                                        'wait here.')
                                    : null,
                              ),
                            ),
                          )
                        : ListView.builder(
                            key: const ValueKey('bin-list'),
                            padding: EdgeInsets.zero,
                            itemCount: shown.length,
                            itemBuilder: (context, i) => _TrashLine(
                              key: ValueKey('trash-${shown[i].id}'),
                              item: shown[i],
                              wide: wide,
                              onOpen: () => p._open(shown[i]),
                              onRestore: () => p._restore(shown[i]),
                            ),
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
              key: const ValueKey('bin-page'),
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

const _deletedWidth = 140.0;
const _byWidth = 130.0;
const _leftWidth = 110.0;
const _actionsWidth = 130.0;

class _TrashLine extends StatelessWidget {
  final TrashItem item;
  final bool wide;
  final VoidCallback onOpen;
  final VoidCallback onRestore;

  const _TrashLine({
    super.key,
    required this.item,
    required this.wide,
    required this.onOpen,
    required this.onRestore,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final i = item;
    final cell = TextStyle(fontSize: 14, color: colors.textSecondary);
    final days = RecycleBin.daysLeft(i);
    return InkWell(
      onTap: onOpen,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.divider)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
          child: Row(
            children: [
              IconChip(icon: _RecycleBinPageState._icon(i)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(i.name.isEmpty ? i.typeLabel : i.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary)),
                    Text(
                        [
                          i.typeLabel,
                          if (i.amount != null) formatTzs(i.amount!),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary)),
                  ],
                ),
              ),
              if (wide)
                SizedBox(
                  width: _deletedWidth,
                  child: Text(_RecycleBinPageState._date(i),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: cell),
                ),
              if (wide)
                SizedBox(
                  width: _byWidth,
                  child: Text(i.byName.isEmpty ? '—' : i.byName,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: cell),
                ),
              SizedBox(
                width: _leftWidth,
                child: Text(trn(days, '{n} day left', '{n} days left'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: cell.copyWith(
                        color: days <= 3 ? colors.danger : null)),
              ),
              SizedBox(
                width: _actionsWidth,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    key: ValueKey('restore-${i.id}'),
                    onPressed: onRestore,
                    icon: const Icon(Icons.restore_rounded, size: 18),
                    label: Text(tr('Restore')),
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
