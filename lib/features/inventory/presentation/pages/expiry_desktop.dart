part of 'expiry_page.dart';

/// Expiry dates on a computer: what has expired or soon will across the
/// top, and the batches as a table with Expired, Next days and Later chips.
/// Each row can be written off or have its date corrected. Same saving as
/// on a phone.
class _DesktopExpiry extends StatelessWidget {
  final _ExpiryPageState page;

  const _DesktopExpiry(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final now = p._now;
    final book = expiryBook(context);
    final expired = book.expired(now);
    final soon = book.soon(now, p._days);
    final later = book.later(now, p._days);
    final tab = p._tab ?? (expired.isNotEmpty ? 0 : 1);
    final shown = [expired, soon, later][tab];
    final q = p._query.trim().toLowerCase();
    final rows = q.isEmpty
        ? shown
        : shown
            .where((l) =>
                l.product.name.toLowerCase().contains(q) ||
                l.batch.batchNo.toLowerCase().contains(q))
            .toList();
    String worth(List<BatchLine> lines) {
      final cost = ExpiryBook.cost(lines);
      return cost <= 0
          ? trn(lines.length, '{n} batch', '{n} batches')
          : tr('Worth {amount} at cost', {'amount': formatTzs(cost)});
    }

    final header = DesktopPageHeader(
      icon: AppIcons.expiry,
      title: tr('Expiry dates'),
      actions: [
        BarAction(
          key: const ValueKey('expiry-receive'),
          icon: AppIcons.receive,
          label: tr('Receive stock'),
          onTap: () => context.push('/inventory/receive'),
        ),
      ],
      primary: BarAction(
        key: const ValueKey('expiry-add'),
        icon: AppIcons.add,
        label: tr('Add a date'),
        onTap: p._addDate,
      ),
    );

    if (book.lines.isEmpty) {
      return Scaffold(
        backgroundColor: colors.panel,
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              const SizedBox(height: 20),
              SectionCard(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: EmptyState(
                    icon: Icons.event_available_outlined,
                    title: tr('No expiry dates yet'),
                    message: tr('Add the date when you receive stock, or '
                        'put one on stock you already have.'),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final totals = TotalGrid(children: [
      TotalCard(
        key: const ValueKey('expiry-total-expired'),
        icon: Icons.event_busy_outlined,
        title: tr('Expired'),
        value: '${expired.length}',
        note: worth(expired),
        color: colors.danger,
        tinted: tab == 0,
        onTap: () => p._set(() => p._tab = 0),
      ),
      TotalCard(
        key: const ValueKey('expiry-total-soon'),
        icon: AppIcons.expiry,
        title: tr('Next {days} days', {'days': p._days}),
        value: '${soon.length}',
        note: worth(soon),
        color: colors.warning,
        tinted: tab == 1,
        onTap: () => p._set(() => p._tab = 1),
      ),
      TotalCard(
        key: const ValueKey('expiry-total-later'),
        icon: Icons.event_available_outlined,
        title: tr('Later'),
        value: '${later.length}',
        note: worth(later),
        color: colors.success,
        tinted: tab == 2,
        onTap: () => p._set(() => p._tab = 2),
      ),
    ]);

    final (color, background) = switch (tab) {
      0 => (colors.danger, colors.dangerSoft),
      1 => (colors.warning, colors.warningSoft),
      _ => (colors.success, colors.successSoft),
    };

    final table = TableCard(
      child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 860;
        final chips = Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            CountChip(
              key: const ValueKey('expiry-expired'),
              label: tr('Expired'),
              count: expired.length,
              selected: tab == 0,
              onTap: () => p._set(() => p._tab = 0),
            ),
            CountChip(
              key: const ValueKey('expiry-soon'),
              label: tr('Next {days} days', {'days': p._days}),
              count: soon.length,
              selected: tab == 1,
              onTap: () => p._set(() => p._tab = 1),
            ),
            CountChip(
              key: const ValueKey('expiry-later'),
              label: tr('Later'),
              count: later.length,
              selected: tab == 2,
              onTap: () => p._set(() => p._tab = 2),
            ),
          ],
        );
        final warn = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('Warn me'),
                style: TextStyle(
                    fontSize: 14, color: colors.textSecondary)),
            const SizedBox(width: 10),
            SizedBox(
              width: 280,
              child: PillToggle<int>(
                key: const ValueKey('expiry-warn'),
                trackColor: colors.stepperBg,
                value: p._days,
                options: [
                  for (final d in ExpiryWarning.choices)
                    PillOption(d, tr('{n} d', {'n': d})),
                ],
                onChanged: p._setDays,
              ),
            ),
          ],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 18, 14),
              child: wide
                  ? Row(children: [
                      Expanded(child: chips),
                      const SizedBox(width: 12),
                      warn,
                    ])
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [chips, const SizedBox(height: 12), warn],
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 18, 14),
              child: Row(
                children: [
                  SizedBox(
                    width: wide ? 320 : 260,
                    child: AppSearchField(
                      key: const ValueKey('expiry-search'),
                      hint: tr('Search product or batch'),
                      onChanged: (v) => p._set(() => p._query = v),
                    ),
                  ),
                  const Spacer(),
                  if (tab == 0 && expired.isNotEmpty)
                    FilledButton.icon(
                      key: const ValueKey('write-off-expired'),
                      onPressed: () => p._writeOffAll(expired),
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.dangerSoft,
                        foregroundColor: colors.danger,
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.delete_sweep_outlined, size: 20),
                      label: Text(tr('Write off all expired'),
                          style: const TextStyle(
                              fontSize: 14.5, fontWeight: FontWeight.w600)),
                    ),
                ],
              ),
            ),
            TableHead(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              columns: [
                (tr('Product'), null, false),
                (tr('Batch'), _batchWidth, false),
                (tr('Left'), _leftWidth, false),
                (tr('Expires'), _dateWidth, false),
                if (wide) (tr('Worth'), _worthWidth, true),
                ('', _actionsWidth, false),
              ],
            ),
            Divider(height: 1, color: colors.divider),
            Expanded(
              child: rows.isEmpty
                  ? SingleChildScrollView(
                      primary: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: EmptyState(
                          icon: Icons.event_available_outlined,
                          title: q.isNotEmpty
                              ? tr('Nothing matches')
                              : switch (tab) {
                                  0 => tr('Nothing has expired'),
                                  1 => tr(
                                      'Nothing expires in the next {days} days.',
                                      {'days': p._days}),
                                  _ => tr('Nothing later'),
                                },
                        ),
                      ),
                    )
                  : ListView.builder(
                      key: const ValueKey('expiry-list'),
                      primary: false,
                      padding: EdgeInsets.zero,
                      itemCount: rows.length,
                      itemBuilder: (context, i) => _ExpiryLine(
                        key: ValueKey(
                            'batch-${rows[i].product.id}-${rows[i].batch.key}'),
                        line: rows[i],
                        now: now,
                        wide: wide,
                        color: color,
                        background: background,
                        onOpen: () => p._open(rows[i]),
                        onWriteOff: () => p._writeOffLine(rows[i]),
                        onDate: () => p._changeDate(rows[i]),
                      ),
                    ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: colors.divider)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                child: Text(
                  tr('What is left assumes the oldest stock is sold first.'),
                  style: TextStyle(
                      fontSize: 13, height: 1.35, color: colors.textSecondary),
                ),
              ),
            ),
          ],
        );
      }),
    );

    return Scaffold(
      backgroundColor: colors.panel,
      body: LayoutBuilder(builder: (context, box) {
        const padding = EdgeInsets.fromLTRB(28, 24, 28, 24);
        if (box.maxHeight >= 600) {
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
          key: const ValueKey('expiry-page'),
          primary: false,
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              const SizedBox(height: 20),
              totals,
              const SizedBox(height: 20),
              SizedBox(height: 520, child: table),
            ],
          ),
        );
      }),
    );
  }
}

const _batchWidth = 120.0;
const _leftWidth = 120.0;
const _dateWidth = 170.0;
const _worthWidth = 130.0;
const _actionsWidth = 96.0;

class _ExpiryLine extends StatelessWidget {
  final BatchLine line;
  final DateTime now;
  final bool wide;
  final Color color;
  final Color background;
  final VoidCallback onOpen;
  final VoidCallback onWriteOff;
  final VoidCallback onDate;

  const _ExpiryLine({
    super.key,
    required this.line,
    required this.now,
    required this.wide,
    required this.color,
    required this.background,
    required this.onOpen,
    required this.onWriteOff,
    required this.onDate,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final b = line.batch;
    final cell = TextStyle(fontSize: 14, color: colors.textSecondary);
    final cost = b.quantity * line.product.costPrice;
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
              IconChip(
                icon: b.isExpired(now)
                    ? Icons.event_busy_rounded
                    : Icons.event_note_rounded,
                color: color,
                background: background,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(line.product.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary)),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: _batchWidth,
                child: Text(b.batchNo.isEmpty ? '—' : b.batchNo,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: cell),
              ),
              SizedBox(
                width: _leftWidth,
                child: Text(qtyWithUnit(b.quantity, line.product.unit),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: cell.copyWith(color: colors.textPrimary)),
              ),
              SizedBox(
                width: _dateWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(expiryDate(b.expiry),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: cell.copyWith(color: colors.textPrimary)),
                    Text(expiryIn(b.expiry, now),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: color)),
                  ],
                ),
              ),
              if (wide)
                SizedBox(
                  width: _worthWidth,
                  child: Text(cost > 0 ? formatTzs(cost) : '—',
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: cell.copyWith(color: colors.textPrimary)),
                ),
              SizedBox(
                width: _actionsWidth,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      key: ValueKey('date-${line.product.id}-${b.key}'),
                      tooltip: tr('Correct the date'),
                      onPressed: onDate,
                      icon: Icon(AppIcons.edit,
                          size: 19, color: colors.textSecondary),
                    ),
                    IconButton(
                      key: ValueKey('writeoff-${line.product.id}-${b.key}'),
                      tooltip: tr('Write off'),
                      onPressed: onWriteOff,
                      icon: Icon(AppIcons.delete,
                          size: 19, color: colors.danger),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
