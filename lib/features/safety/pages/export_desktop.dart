part of 'export_page.dart';

/// Export on a computer: how far back and the save button on the left,
/// what the file holds on the right. Same file as on a phone.
class _DesktopExport extends StatelessWidget {
  final _ExportPageState page;

  const _DesktopExport(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    void save() {
      if (!p._busy) p._export(ExportFiles.save);
    }

    final header = DesktopPageHeader(
      icon: AppIcons.sheet,
      title: tr('Export to Excel'),
      primary: BarAction(
        key: const ValueKey('export-save'),
        icon: Icons.download_rounded,
        label: p._saveLabel,
        onTap: p._busy ? null : save,
      ),
    );

    final period = SectionCard(
      key: const ValueKey('export-period'),
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardTitle(tr('How far back?')),
          const SizedBox(height: 14),
          for (final e in ExportPeriod.values) ...[
            _PeriodRow(
              key: ValueKey('export-${e.name}'),
              period: e,
              selected: p._period == e,
              onTap: p._busy ? null : () => p._set(() => p._period = e),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: colors.stepperBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(AppIcons.sheet, size: 20, color: colors.success),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    DataExport.fileName(p._period),
                    key: const ValueKey('export-file-name'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const ValueKey('export-download'),
            onPressed: p._busy ? null : save,
            style: FilledButton.styleFrom(
              backgroundColor: colors.accent,
              minimumSize: const Size(0, 50),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            icon: p._busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.2, color: Colors.white))
                : const Icon(Icons.download_rounded, size: 20),
            label: Text(p._saveLabel,
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.lock_outline_rounded,
                  size: 18, color: colors.textSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('The file holds customer names and what they owe. Send '
                      'it only to people you trust.'),
                  style: TextStyle(
                      fontSize: 13, height: 1.4, color: colors.textSecondary),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    final contents = SectionCard(
      key: const ValueKey('export-contents'),
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardTitle(tr('What is in the file')),
          const SizedBox(height: 6),
          Text(
            tr('One file for Excel or Google Sheets, with a page for '
                'each part of the shop. Good for an accountant or '
                'your own records.'),
            style: TextStyle(
                fontSize: 14, height: 1.4, color: colors.textSecondary),
          ),
          const SizedBox(height: 18),
          LayoutBuilder(builder: (context, box) {
            const gap = 12.0;
            final perRow = box.maxWidth >= 520 ? 2 : 1;
            final width = (box.maxWidth - gap * (perRow - 1)) / perRow;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final (icon, title, text) in _exportContents())
                  SizedBox(
                    width: width,
                    child: _SheetTile(icon: icon, title: title, text: text),
                  ),
              ],
            );
          }),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: colors.panel,
      body: SingleChildScrollView(
        key: const ValueKey('export-page'),
        primary: false,
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 20),
            LayoutBuilder(builder: (context, box) {
              if (box.maxWidth < 860) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [period, const SizedBox(height: 20), contents],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                      width: box.maxWidth >= 1000 ? 420 : 380, child: period),
                  const SizedBox(width: 20),
                  Expanded(child: contents),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _CardTitle extends StatelessWidget {
  final String text;

  const _CardTitle(this.text);

  @override
  Widget build(BuildContext context) => Text(text,
      style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: PosColors.of(context).textPrimary));
}

/// One choice of how far back, with the dates it covers.
class _PeriodRow extends StatelessWidget {
  final ExportPeriod period;
  final bool selected;
  final VoidCallback? onTap;

  const _PeriodRow(
      {super.key,
      required this.period,
      required this.selected,
      required this.onTap});

  static String _covers(ExportPeriod period) {
    final (from, to) = period.range(DateTime.now());
    if (from == null) return tr('Since you started');
    if (to != null) return DateFormat('MMMM yyyy').format(from);
    return tr('{date} to today', {'date': DateFormat('d MMM yyyy').format(from)});
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Material(
      color: selected ? colors.accentSoft : colors.card,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: selected ? colors.accent : colors.border,
                width: selected ? 1.4 : 1),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 20,
                color: selected ? colors.accent : colors.textMuted,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(period.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: selected ? colors.accent : colors.textPrimary)),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(_covers(period),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: 13, color: colors.textSecondary)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One page of the file.
class _SheetTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;

  const _SheetTile(
      {required this.icon, required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconChip(icon: icon),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary)),
                const SizedBox(height: 2),
                Text(text,
                    style: TextStyle(
                        fontSize: 13.5,
                        height: 1.35,
                        color: colors.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
