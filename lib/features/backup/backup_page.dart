import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/data/app_files.dart';
import '../../core/data/hive_database.dart';
import '../../core/services/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/utils/on_web.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../shop/presentation/widgets/shop_fields.dart';
import 'backup_service.dart';
import 'drive_backup.dart';
import '../../core/l10n/l10n.dart';
import '../desktop/desktop_frame.dart';
import '../desktop/widgets/page_header.dart';
import '../desktop/widgets/table_parts.dart';

part 'backup_desktop.dart';

/// Picking, saving and sharing backup files; replaceable in tests.
abstract final class BackupFiles {
  /// The chosen file's bytes, or null when cancelled.
  static Future<Uint8List?> Function() pick = _pick;

  /// True when saved.
  static Future<bool> Function(Uint8List bytes, String name) save = _save;

  /// True unless the shopkeeper closed the share sheet.
  static Future<bool> Function(Uint8List bytes, String name) share = _share;

  static void reset() {
    pick = _pick;
    save = _save;
    share = _share;
  }

  static Future<Uint8List?> _pick() async {
    final result = await FilePicker.pickFiles(withData: true);
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.single;
    if (file.bytes != null) return file.bytes;
    return file.path == null ? null : File(file.path!).readAsBytes();
  }

  static Future<bool> _save(Uint8List bytes, String name) async {
    if (onWeb) {
      await AppFiles.download(bytes, name, 'application/octet-stream');
      return true;
    }
    final path = await FilePicker.saveFile(
        dialogTitle: tr('Save backup'), fileName: name, bytes: bytes);
    return path != null;
  }

  static Future<bool> _share(Uint8List bytes, String name) async {
    final dir = await Directory.systemTemp.createTemp('trezora_share');
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    final result = await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/octet-stream')],
      subject: tr('Trezora backup'),
    );
    return result.status != ShareResultStatus.dismissed;
  }
}

/// Saving the shop's data and getting it back. Route: /backup.
class BackupPage extends StatefulWidget implements DesktopLayout {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  /// What's happening, shown over the page while it runs.
  String? _busy;
  int _points = 0;
  List<RestorePoint> _pointList = const [];

  @override
  void initState() {
    super.initState();
    _countPoints();
  }

  Future<void> _countPoints() async {
    final points = await BackupService.restorePoints();
    if (mounted) {
      setState(() {
        _points = points.length;
        _pointList = points;
      });
    }
  }

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: error ? AppTheme.errorColor : AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  /// Runs [task] with a "please wait" cover; errors become a red message.
  Future<T?> _run<T>(String label, Future<T> Function() task) async {
    setState(() => _busy = label);
    try {
      return await task();
    } on BackupException catch (e) {
      if (mounted) _snack(e.message, error: true);
    } catch (e) {
      debugPrint('Backup: $e');
      if (mounted) _snack(tr('Something went wrong: {e}', {'e': e}), error: true);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
    return null;
  }

  // ------------------------------------------------------------- backup

  Future<void> _saveFile() async {
    final choice = await showAppSheet<_BackupChoice>(
      context: context,
      title: tr('Save a backup file'),
      builder: (_) => _BackupOptions(
        intro: onWindows
            ? tr('Choose where to keep it. A USB stick or another computer '
                'is safest.')
            : onWeb
            ? tr('It goes to this computer\'s Downloads. Keep a copy '
                'somewhere else too.')
            : tr('Save it to Files or Google Drive, or send it to yourself on '
                'WhatsApp. Keep it off this phone.'),
        action: tr('Create backup'),
      ),
    );
    if (choice == null || !mounted) return;
    final name = BackupService.fileName();
    final bytes = await _run(
        tr('Creating backup…'),
        () => BackupService.create(
            includePhotos: choice.includePhotos, password: choice.password));
    if (bytes == null || !mounted) return;
    if (onComputer) {
      if (await BackupFiles.save(bytes, name)) {
        await BackupService.markBackedUp('file');
        if (mounted) _snack(tr('Backup saved'));
      }
      return;
    }
    await showAppSheet<void>(
      context: context,
      title: tr('Backup ready'),
      subtitle: '$name · ${_size(bytes.length)}',
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppButton(
              label: tr('Share or send'),
              icon: Icons.share_outlined,
              onPressed: () async {
                if (await BackupFiles.share(bytes, name)) {
                  await BackupService.markBackedUp('file');
                  if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                }
              },
            ),
            const SizedBox(height: 10),
            AppButton(
              label: tr('Save to this phone'),
              icon: Icons.download_rounded,
              style: AppButtonStyle.secondary,
              onPressed: () async {
                if (await BackupFiles.save(bytes, name)) {
                  await BackupService.markBackedUp('file');
                  if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                  if (mounted) _snack(tr('Backup saved'));
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _backUpToDrive() async {
    final choice = await showAppSheet<_BackupChoice>(
      context: context,
      title: tr('Back up to Google Drive'),
      builder: (_) => _BackupOptions(
        intro: tr('Goes to a private folder in your Google Drive that only this '
            'app can open. The 5 newest backups are kept.'),
        action: tr('Back up now'),
      ),
    );
    if (choice == null || !mounted) return;
    final done = await _run(tr('Backing up to Google Drive…'), () async {
      final bytes = await BackupService.create(
          includePhotos: choice.includePhotos, password: choice.password);
      return DriveBackup.upload(bytes, BackupService.fileName());
    });
    if (done == true && mounted) _snack(tr('Backed up to Google Drive'));
  }

  // ------------------------------------------------------------ restore

  bool _canRestore() {
    if (!SyncService.isConnected) return true;
    _snack(
        tr('This phone is signed in to an online account, which already keeps '
        'your data. Sign out first to restore a backup.'),
        error: true);
    return false;
  }

  Future<void> _restoreFromFile() async {
    if (!_canRestore()) return;
    final Uint8List? bytes;
    try {
      bytes = await BackupFiles.pick();
    } catch (e) {
      _snack(tr("Couldn't open the file: {e}", {'e': e}), error: true);
      return;
    }
    if (bytes == null || !mounted) return;
    await _confirmRestore(bytes);
  }

  Future<void> _restoreFromDrive() async {
    if (!_canRestore()) return;
    final files = await _run(tr('Looking in Google Drive…'), DriveBackup.list);
    if (files == null || !mounted) return;
    if (files.isEmpty) {
      _snack(tr('No backups in Google Drive yet.'), error: true);
      return;
    }
    final picked = await showAppSheet<DriveFile>(
      context: context,
      title: tr('Restore from Google Drive'),
      subtitle: DriveBackup.email,
      builder: (sheetContext) => _ChoiceList(children: [
        for (final f in files)
          MenuTile(
            icon: Icons.cloud_outlined,
            title: _when(f.created),
            subtitle: _size(f.size),
            onTap: () => Navigator.of(sheetContext).pop(f),
          ),
      ]),
    );
    if (picked == null || !mounted) return;
    final bytes =
        await _run(tr('Downloading backup…'), () => DriveBackup.download(picked));
    if (bytes == null || !mounted) return;
    await _confirmRestore(bytes);
  }

  Future<void> _restoreFromPoint() async {
    if (!_canRestore()) return;
    final points = await BackupService.restorePoints();
    if (!mounted) return;
    if (points.isEmpty) {
      _snack(tr('No restore points yet. One is saved each day.'), error: true);
      return;
    }
    final picked = await showAppSheet<RestorePoint>(
      context: context,
      title: tr('Restore points'),
      subtitle: tr('Copies kept on this phone, without photos'),
      builder: (sheetContext) => _ChoiceList(children: [
        for (final p in points)
          MenuTile(
            icon: p.beforeRestore ? Icons.undo_rounded : Icons.history_rounded,
            title: _when(p.created),
            subtitle: p.beforeRestore
                ? tr('Saved just before a restore')
                : tr('Daily restore point'),
            onTap: () => Navigator.of(sheetContext).pop(p),
          ),
      ]),
    );
    if (picked == null || !mounted) return;
    await _confirmRestore(await AppFiles.read(picked.file.path));
  }

  /// Restores [point] straight from the computer's table.
  Future<void> _restorePoint(RestorePoint point) async {
    if (!_canRestore()) return;
    await _confirmRestore(await AppFiles.read(point.file.path));
  }

  Future<void> _confirmRestore(Uint8List bytes) async {
    final BackupInfo info;
    try {
      info = BackupService.readInfo(bytes);
    } on BackupException catch (e) {
      _snack(e.message, error: true);
      return;
    }
    final restored = await showAppSheet<bool>(
      context: context,
      title: tr('Restore this backup?'),
      builder: (_) => _RestoreSheet(info: info, bytes: bytes),
    );
    if (restored != true || !mounted) return;
    await _countPoints();
    if (!mounted) return;
    _snack(tr('Restored. Your shop is back as it was on '
        '{date}.', {'date': DateFormat('d MMM yyyy, HH:mm').format(info.created)}));
    context.go('/home');
  }

  // ----------------------------------------------------------------- UI

  static String _size(int bytes) {
    if (bytes < 1024 * 1024) return tr('{ceil} KB', {'ceil': (bytes / 1024).ceil()});
    return tr('{bytes} MB', {'bytes': (bytes / (1024 * 1024)).toStringAsFixed(1)});
  }

  static String _when(DateTime time) {
    final now = BackupService.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(time.year, time.month, time.day);
    final clock = DateFormat('HH:mm').format(time);
    if (day == today) return tr('Today, {clock}', {'clock': clock});
    if (today.difference(day).inDays == 1) return tr('Yesterday, {clock}', {'clock': clock});
    return DateFormat('d MMM yyyy, HH:mm').format(time);
  }

  static String _ago(DateTime time) {
    final diff = BackupService.now().difference(time);
    if (diff.inMinutes < 1) return tr('just now');
    if (diff.inMinutes < 60) return tr('{inMinutes} min ago', {'inMinutes': diff.inMinutes});
    if (diff.inHours < 24) return tr('{inHours} h ago', {'inHours': diff.inHours});
    if (diff.inDays == 1) return tr('yesterday');
    return tr('{inDays} days ago', {'inDays': diff.inDays});
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopBackup(this);
    final colors = PosColors.of(context);
    return PopScope(
      canPop: _busy == null,
      child: Scaffold(
        backgroundColor: colors.panel,
        body: Stack(
          children: [
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  _header(context, colors),
                  Expanded(
                    child: ValueListenableBuilder(
                      valueListenable: HiveDatabase.settingsBox.listenable(),
                      builder: (context, _, __) => _body(context, colors),
                    ),
                  ),
                ],
              ),
            ),
            if (_busy != null) _BusyCover(label: _busy!),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context, PosColors colors) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 16, 12),
        child: Row(
          children: [
            IconButton(
              tooltip: tr('Back'),
              onPressed: () =>
                  context.canPop() ? context.pop() : context.go('/manage'),
              icon: Icon(AppIcons.back,
                  size: 26, color: colors.textPrimary),
            ),
            Expanded(
              child: Text(
                tr('Backup & Restore'),
                style: TextStyle(
                  fontSize: AppSize.pageTitle,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _body(BuildContext context, PosColors colors) {
    final signedIn = SyncService.isConnected;
    final driveProblem = DriveBackup.daily ? DriveBackup.problem : null;
    return ListView(
      padding: EdgeInsets.fromLTRB(AppSpacing.page, 4, AppSpacing.page,
          MediaQuery.paddingOf(context).bottom + 24),
      children: [
        _StatusCard(
            onBackUp: onComputer ? _saveFile : _backUpToDrive, ago: _ago),
        const SizedBox(height: 16),
        MenuGroup(children: [
          // Google Drive backups are made and restored on a phone.
          if (!onComputer)
          MenuTile(
            icon: Icons.add_to_drive_outlined,
            title: tr('Back up to Google Drive'),
            subtitle: DriveBackup.lastBackup == null
                ? (DriveBackup.email ?? tr('A private folder in your Drive'))
                : [
                    tr('Last: {when}', {'when': _ago(DriveBackup.lastBackup!)}),
                    if (DriveBackup.email != null) DriveBackup.email!,
                  ].join(' · '),
            onTap: _backUpToDrive,
          ),
          MenuTile(
            icon: Icons.save_alt_rounded,
            title: tr('Save a backup file'),
            subtitle: tr('Share it, or keep it on a memory card or computer'),
            onTap: _saveFile,
          ),
        ]),
        SectionTitle(tr('Restore')),
        if (signedIn) ...[
          _Note(
            icon: Icons.cloud_done_outlined,
            text:
                tr(
                    'Signed in to {account}: your data is kept online too, '
                    'and comes back when you sign in on any phone. To '
                    'restore a backup instead, sign out first.',
                    {
                      'account': SyncService.businessName.isEmpty
                          ? tr('an online account')
                          : SyncService.businessName
                    }),
          ),
          const SizedBox(height: 10),
        ],
        MenuGroup(children: [
          MenuTile(
            icon: Icons.file_open_outlined,
            title: tr('Restore from a file'),
            onTap: _restoreFromFile,
          ),
          if (!onComputer)
          MenuTile(
            icon: Icons.cloud_download_outlined,
            title: tr('Restore from Google Drive'),
            onTap: _restoreFromDrive,
          ),
          MenuTile(
            icon: Icons.history_rounded,
            title: tr('Restore points'),
            subtitle: _points == 0
                ? tr('Copies on this phone, to undo mistakes')
                : tr('{points} kept on this phone', {'points': _points}),
            onTap: _restoreFromPoint,
          ),
        ]),
        SectionTitle(tr('Automatic')),
        MenuGroup(children: [
          MenuTile(
            icon: Icons.update_rounded,
            title: tr('Daily restore point'),
            subtitle: tr('A copy on this phone each day; the last 7 are kept'),
            showChevron: false,
            trailing: _Toggle(
              key: const ValueKey('daily-points'),
              value: BackupService.dailyPoints,
              onChanged: BackupService.setDailyPoints,
            ),
          ),
          if (!onComputer)
          MenuTile(
            icon: Icons.cloud_sync_outlined,
            title: tr('Daily Google Drive backup'),
            subtitle: driveProblem ??
                tr('Once a day when the app opens, with your photo choice'),
            iconColor: driveProblem == null ? null : colors.warning,
            iconBackground: driveProblem == null ? null : colors.warningSoft,
            showChevron: false,
            trailing: _Toggle(
              key: const ValueKey('daily-drive'),
              value: DriveBackup.daily,
              onChanged: _setDailyDrive,
            ),
          ),
        ]),
      ],
    );
  }

  Future<void> _setDailyDrive(bool on) async {
    if (!on) return DriveBackup.setDaily(false);
    // Asks Google once now, so the daily backup can run quietly later.
    final token = await _run(tr('Connecting Google Drive…'),
        () => DriveBackup.accessToken(prompt: true));
    if (token == null) return;
    await DriveBackup.setDaily(true);
    await DriveBackup.dailyBackup();
  }
}

/// Green when backed up in the last week, amber when older, red when never.
class _StatusCard extends StatelessWidget {
  final VoidCallback onBackUp;
  final String Function(DateTime) ago;

  const _StatusCard({required this.onBackUp, required this.ago});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final last = BackupService.lastBackup;
    final old = last != null &&
        BackupService.now().difference(last) > const Duration(days: 7);
    final (Color fg, Color bg, IconData icon, String title, String text) =
        last == null
            ? (
                colors.danger,
                colors.dangerSoft,
                Icons.gpp_maybe_outlined,
                tr('Not backed up yet'),
                tr('If this phone is lost or reset, your data goes with it.'),
              )
            : old
                ? (
                    colors.warning,
                    colors.warningSoft,
                    Icons.schedule_rounded,
                    tr('Last backup {last}', {'last': ago(last)}),
                    tr('Back up again so recent sales are safe too.'),
                  )
                : (
                    colors.success,
                    colors.successSoft,
                    Icons.verified_user_outlined,
                    tr('Your shop is backed up'),
                    BackupService.lastWhere == 'drive'
                        ? tr('Last backup {when} to Google Drive',
                            {'when': ago(last)})
                        : tr('Last backup {when}', {'when': ago(last)}),
                  );
    return SectionCard(
      color: bg,
      side: BorderSide(color: fg.withValues(alpha: 0.25)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconChip(icon: icon, color: fg, background: colors.card),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary)),
                    const SizedBox(height: 2),
                    Text(text,
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          AppButton(
            label: onComputer
                ? tr('Save a backup file')
                : tr('Back up to Google Drive'),
            icon: onComputer ? Icons.save_alt_rounded : Icons.add_to_drive_outlined,
            onPressed: onBackUp,
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  final IconData icon;
  final String text;

  const _Note({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SectionCard(
      color: colors.accentSoft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: colors.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: TextStyle(fontSize: 13, color: colors.textPrimary)),
          ),
        ],
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const _Toggle({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Switch(
        value: value,
        onChanged: onChanged,
        activeThumbColor: Colors.white,
        activeTrackColor: AppTheme.primaryColor,
      );
}

class _ChoiceList extends StatelessWidget {
  final List<Widget> children;

  const _ChoiceList({required this.children});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: MenuGroup(children: children),
      );
}

class _BusyCover extends StatelessWidget {
  final String label;

  const _BusyCover({required this.label});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.35),
        child: Center(
          child: SectionCard(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                const SizedBox(width: 16),
                Text(label,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BackupChoice {
  final bool includePhotos;
  final String? password;

  const _BackupChoice(this.includePhotos, this.password);
}

/// Photos and password, before a backup is made.
class _BackupOptions extends StatefulWidget {
  final String intro;
  final String action;

  const _BackupOptions({required this.intro, required this.action});

  @override
  State<_BackupOptions> createState() => _BackupOptionsState();
}

class _BackupOptionsState extends State<_BackupOptions> {
  late bool _photos = BackupService.includePhotos;
  bool _lock = false;
  bool _show = false;
  final _password = TextEditingController();
  final _again = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  void _create() {
    String? password;
    if (_lock) {
      password = _password.text;
      if (password.length < 6) {
        setState(() => _error = tr('Use at least 6 characters.'));
        return;
      }
      if (password != _again.text) {
        setState(() => _error = tr("The two passwords don't match."));
        return;
      }
    }
    BackupService.setIncludePhotos(_photos);
    Navigator.of(context).pop(_BackupChoice(_photos, password));
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget field(String key, TextEditingController c, String label,
            {String? error}) =>
        TextField(
          key: ValueKey(key),
          controller: c,
          obscureText: !_show,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          decoration:
              shopField(context, label, '', icon: Icons.lock_outline).copyWith(
            errorText: error,
            suffixIcon: key == 'backup-password'
                ? IconButton(
                    tooltip: _show ? tr('Hide password') : tr('Show password'),
                    icon: Icon(_show
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined),
                    onPressed: () => setState(() => _show = !_show),
                  )
                : null,
          ),
        );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.intro,
              style: TextStyle(fontSize: 14, color: colors.textSecondary)),
          const SizedBox(height: 14),
          MenuGroup(children: [
            MenuTile(
              icon: Icons.photo_library_outlined,
              title: tr('Include product photos'),
              subtitle: tr('Bigger file, but photos come back on a new phone'),
              showChevron: false,
              trailing: _Toggle(
                key: const ValueKey('include-photos'),
                value: _photos,
                onChanged: (v) => setState(() => _photos = v),
              ),
            ),
            MenuTile(
              icon: Icons.lock_outline,
              title: tr('Lock with a password'),
              subtitle: tr('Needed to open the backup'),
              showChevron: false,
              trailing: _Toggle(
                key: const ValueKey('lock-backup'),
                value: _lock,
                onChanged: (v) => setState(() {
                  _lock = v;
                  _error = null;
                }),
              ),
            ),
          ]),
          if (_lock) ...[
            const SizedBox(height: 14),
            field('backup-password', _password, tr('Password (6+ characters)')),
            const SizedBox(height: 10),
            field('backup-password-again', _again, tr('Type it again'),
                error: _error),
            const SizedBox(height: 8),
            Text(
              tr("Write this password down. Without it the backup can't be "
              'opened, not even by us.'),
              style: TextStyle(fontSize: 12.5, color: colors.warning),
            ),
          ],
          const SizedBox(height: 18),
          AppButton(
            label: widget.action,
            icon: Icons.backup_outlined,
            onPressed: _create,
          ),
        ],
      ),
    );
  }
}

/// What's in the backup, a password if it's locked, and the last word.
class _RestoreSheet extends StatefulWidget {
  final BackupInfo info;
  final Uint8List bytes;

  const _RestoreSheet({required this.info, required this.bytes});

  @override
  State<_RestoreSheet> createState() => _RestoreSheetState();
}

class _RestoreSheetState extends State<_RestoreSheet> {
  final _password = TextEditingController();
  bool _working = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await BackupService.restore(widget.bytes,
          password: widget.info.locked ? _password.text : null);
      if (mounted) Navigator.of(context).pop(true);
    } on BackupException catch (e) {
      if (mounted) {
        setState(() {
          _working = false;
          _error = e.message;
        });
      }
    } catch (e) {
      debugPrint('Restore: $e');
      if (mounted) {
        setState(() {
          _working = false;
          _error = tr('Something went wrong: {e}', {'e': e});
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final info = widget.info;
    final counts = info.counts;
    final details = [
      if (counts['products'] != null)
        trn(counts['products']!, '{n} product', '{n} products'),
      if (counts['sales'] != null)
        trn(counts['sales']!, '{n} sale', '{n} sales'),
      if (counts['expenses'] != null)
        trn(counts['expenses']!, '{n} expense', '{n} expenses'),
      if (info.photos > 0) tr('{photos} photos', {'photos': info.photos}),
      if (info.locked) tr('Locked with a password'),
    ].join(' · ');
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionCard(
            color: colors.panel,
            child: Row(
              children: [
                IconChip(
                    icon: info.locked
                        ? Icons.lock_outline
                        : Icons.inventory_2_outlined),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        info.shopName.isEmpty
                            ? tr('Trezora shop')
                            : info.shopName,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary),
                      ),
                      Text(
                        tr('Backed up {date}', {'date': DateFormat('d MMM yyyy, HH:mm').format(info.created)}),
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary),
                      ),
                      if (details.isNotEmpty)
                        Text(details,
                            style: TextStyle(
                                fontSize: 13, color: colors.textSecondary)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            tr('Everything on this phone is replaced with this backup. A restore '
            'point is saved first, so you can undo it.'),
            style: TextStyle(fontSize: 14, color: colors.textSecondary),
          ),
          if (info.locked) ...[
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('restore-password'),
              controller: _password,
              obscureText: true,
              autofocus: true,
              onSubmitted: (_) => _working ? null : _restore(),
              decoration: shopField(context, tr('Backup password'), '',
                  icon: Icons.lock_outline),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!,
                style: TextStyle(fontSize: 13.5, color: colors.danger)),
          ],
          const SizedBox(height: 18),
          AppButton(
            label: _working ? tr('Restoring…') : tr('Restore'),
            icon: Icons.settings_backup_restore_rounded,
            style: AppButtonStyle.danger,
            onPressed: _working ? null : _restore,
          ),
        ],
      ),
    );
  }
}
