import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/data/app_files.dart';
import '../../../core/utils/on_web.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/services/xlsx.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../inventory/presentation/widgets/inventory_widgets.dart';
import '../activity_log.dart';
import '../data_export.dart';
import '../../desktop/desktop_frame.dart';
import '../../desktop/widgets/page_header.dart';

part 'export_desktop.dart';

/// Where an exported file goes (replaced in tests).
abstract final class ExportFiles {
  /// True unless the share sheet was closed.
  static Future<bool> Function(Uint8List bytes, String name) share = _share;

  /// True when saved.
  static Future<bool> Function(Uint8List bytes, String name) save = _save;

  static Future<bool> _share(Uint8List bytes, String name) async {
    final dir = await Directory.systemTemp.createTemp('trezora_export');
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    final result = await Share.shareXFiles(
      [XFile(file.path, mimeType: Xlsx.mimeType)],
      subject: name,
    );
    return result.status != ShareResultStatus.dismissed;
  }

  static Future<bool> _save(Uint8List bytes, String name) async {
    if (onWeb) {
      await AppFiles.download(bytes, name, Xlsx.mimeType);
      return true;
    }
    return await FilePicker.saveFile(
            dialogTitle: onWindows
                ? tr('Save to this computer')
                : tr('Save to this phone'),
            fileName: name,
            bytes: bytes) !=
        null;
  }
}

/// The shop's records as an Excel file. Route: /export.
class ExportPage extends StatefulWidget implements DesktopLayout {
  const ExportPage({super.key});

  @override
  State<ExportPage> createState() => _ExportPageState();
}

class _ExportPageState extends State<ExportPage> {
  ExportPeriod _period = ExportPeriod.thisMonth;
  bool _busy = false;

  void _set(VoidCallback change) => setState(change);

  /// The button that saves the file here.
  String get _saveLabel => onWeb
      ? (_busy ? tr('Please wait…') : tr('Download'))
      : onWindows
          ? tr('Save to this computer')
          : tr('Save to this phone');

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: error ? AppTheme.errorColor : AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> _export(
      Future<bool> Function(Uint8List bytes, String name) send) async {
    setState(() => _busy = true);
    final period = _period;
    try {
      final bytes = await DataExport.create(period);
      if (!await send(bytes, DataExport.fileName(period))) return;
      await ActivityLog.add(ActivityKind.dataExported, subject: period.label);
      if (mounted) _snack(tr('Excel file ready'));
    } catch (e) {
      debugPrint('Export: $e');
      if (mounted) {
        _snack(tr('Something went wrong: {e}', {'e': e}), error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopExport(this);
    final colors = PosColors.of(context);
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: tr('Export to Excel')),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                children: [
                  Text(
                    tr('One file for Excel or Google Sheets, with a page for '
                        'each part of the shop. Good for an accountant or '
                        'your own records.'),
                    style: TextStyle(
                        fontSize: 14, height: 1.4, color: colors.textSecondary),
                  ),
                  SectionTitle(tr('How far back?')),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in ExportPeriod.values)
                        ChoiceChip(
                          label: Text(p.label),
                          selected: _period == p,
                          selectedColor: AppTheme.primaryColor,
                          labelStyle: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: _period == p
                                ? Colors.white
                                : colors.textPrimary,
                          ),
                          showCheckmark: false,
                          onSelected:
                              _busy ? null : (_) => setState(() => _period = p),
                        ),
                    ],
                  ),
                  SectionTitle(tr('What is in the file')),
                  MenuGroup(children: [
                    for (final (icon, title, text) in _exportContents())
                      MenuTile(
                          icon: icon,
                          title: title,
                          subtitle: text,
                          showChevron: false),
                  ]),
                  const SizedBox(height: AppSpacing.lg),
                  if (!onComputer) ...[
                    AppButton(
                      label: _busy ? tr('Please wait…') : tr('Share or send'),
                      icon: Icons.share_outlined,
                      onPressed:
                          _busy ? null : () => _export(ExportFiles.share),
                    ),
                    const SizedBox(height: 10),
                  ],
                  AppButton(
                    label: _saveLabel,
                    icon: Icons.download_rounded,
                    style: onComputer
                        ? AppButtonStyle.primary
                        : AppButtonStyle.secondary,
                    onPressed: _busy ? null : () => _export(ExportFiles.save),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    tr('The file holds customer names and what they owe. Send '
                        'it only to people you trust.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 13, height: 1.4, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What the file holds, a page each: icon, title, what is on it.
List<(IconData, String, String)> _exportContents() => [
      (
        Icons.receipt_long_outlined,
        tr('Sales'),
        tr('Every sale and refund, and each item sold')
      ),
      (
        Icons.inventory_2_outlined,
        tr('Products'),
        tr('All products with prices, stock and its value')
      ),
      (
        Icons.warehouse_outlined,
        tr('Stock changes'),
        tr('Deliveries, counts and write-offs')
      ),
      (
        Icons.account_balance_wallet_outlined,
        tr('Expenses'),
        tr('What was spent and how it was paid')
      ),
      (
        Icons.people_alt_outlined,
        tr('Customers'),
        tr('What each one owes, and their payments')
      ),
      (
        Icons.description_outlined,
        tr('Invoices'),
        tr('Invoices and estimates with what is left to pay')
      ),
    ];
