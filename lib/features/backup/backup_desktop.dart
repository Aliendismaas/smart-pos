part of 'backup_page.dart';

/// Backup on a computer: how safe the data is and the daily switch on the
/// left, the restore points as a table on the right, each with Restore.
class _DesktopBackup extends StatelessWidget {
  final _BackupPageState page;

  const _DesktopBackup(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final header = DesktopPageHeader(
      icon: AppIcons.safe,
      title: tr('Backup & Restore'),
      actions: [
        BarAction(
          key: const ValueKey('backup-restore-file'),
          icon: Icons.file_open_outlined,
          label: tr('Restore from a file'),
          onTap: p._restoreFromFile,
        ),
      ],
      primary: BarAction(
        key: const ValueKey('backup-save'),
        icon: Icons.save_alt_rounded,
        label: tr('Save a backup file'),
        onTap: p._saveFile,
      ),
    );
    final left = ValueListenableBuilder(
      valueListenable: HiveDatabase.settingsBox.listenable(),
      builder: (context, _, __) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StatusCard(onBackUp: p._saveFile, ago: _BackupPageState._ago),
          if (SyncService.isConnected) ...[
            const SizedBox(height: 16),
            _Note(
              icon: Icons.cloud_done_outlined,
              text: tr(
                  'Signed in to {account}: your data is kept online too, '
                  'and comes back when you sign in on any phone. To '
                  'restore a backup instead, sign out first.',
                  {
                    'account': SyncService.businessName.isEmpty
                        ? tr('an online account')
                        : SyncService.businessName
                  }),
            ),
          ],
          SectionTitle(tr('Automatic')),
          MenuGroup(children: [
            MenuTile(
              icon: Icons.update_rounded,
              title: tr('Daily restore point'),
              subtitle:
                  tr('A copy on this computer each day; the last 7 are kept'),
              showChevron: false,
              trailing: _Toggle(
                key: const ValueKey('daily-points'),
                value: BackupService.dailyPoints,
                onChanged: BackupService.setDailyPoints,
              ),
            ),
          ]),
        ],
      ),
    );
    final table = TableCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
            child: Text(tr('Restore points'),
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(tr('Copies kept on this computer, without photos'),
                style: TextStyle(fontSize: 13.5, color: colors.textSecondary)),
          ),
          TableHead(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            columns: [
              (tr('Saved'), null, false),
              (tr('Type'), 200, false),
              ('', 130, true),
            ],
          ),
          Divider(height: 1, color: colors.divider),
          Expanded(
            child: p._pointList.isEmpty
                ? SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: EmptyState(
                        icon: Icons.history_rounded,
                        title: tr('No restore points yet. One is saved each '
                            'day.'),
                      ),
                    ),
                  )
                : ListView.builder(
                    key: const ValueKey('backup-points'),
                    padding: EdgeInsets.zero,
                    itemCount: p._pointList.length,
                    itemBuilder: (context, i) {
                      final point = p._pointList[i];
                      return DecoratedBox(
                        key: ValueKey('point-$i'),
                        decoration: BoxDecoration(
                          border: Border(
                              bottom: BorderSide(color: colors.divider)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                          child: Row(
                            children: [
                              IconChip(
                                  icon: point.beforeRestore
                                      ? Icons.undo_rounded
                                      : Icons.history_rounded),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(_BackupPageState._when(point.created),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: colors.textPrimary)),
                              ),
                              SizedBox(
                                width: 200,
                                child: Text(
                                    point.beforeRestore
                                        ? tr('Saved just before a restore')
                                        : tr('Daily restore point'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 14,
                                        color: colors.textSecondary)),
                              ),
                              SizedBox(
                                width: 130,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    key: ValueKey('point-restore-$i'),
                                    onPressed: () => p._restorePoint(point),
                                    icon: const Icon(Icons.restore_rounded,
                                        size: 18),
                                    label: Text(tr('Restore')),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );

    return PopScope(
      canPop: p._busy == null,
      child: Scaffold(
        backgroundColor: colors.panel,
        body: Stack(
          children: [
            LayoutBuilder(builder: (context, box) {
              const padding = EdgeInsets.fromLTRB(28, 24, 28, 24);
              if (box.maxWidth >= 940 && box.maxHeight >= 560) {
                return Padding(
                  padding: padding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      const SizedBox(height: 20),
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: box.maxWidth >= 1200 ? 420 : 360,
                              child: SingleChildScrollView(child: left),
                            ),
                            const SizedBox(width: 20),
                            Expanded(child: table),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }
              return SingleChildScrollView(
                key: const ValueKey('backup-page'),
                padding: padding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    const SizedBox(height: 20),
                    left,
                    const SizedBox(height: 20),
                    SizedBox(height: 380, child: table),
                  ],
                ),
              );
            }),
            if (p._busy != null) _BusyCover(label: p._busy!),
          ],
        ),
      ),
    );
  }
}
