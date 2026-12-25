import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/on_web.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../inventory/presentation/widgets/inventory_widgets.dart';
import '../../../inventory/presentation/widgets/stock_ui.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../bloc/printer_bloc.dart';
import '../bloc/printer_event.dart';
import '../bloc/printer_state.dart';
import '../../../../core/data/hive_database.dart';
import '../../../../core/services/receipt_doc.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/page_header.dart';

part 'printer_desktop.dart';

/// Choose, test and forget the Bluetooth receipt printer.
/// Route: /settings.
class PrinterPage extends StatefulWidget implements DesktopLayout {
  const PrinterPage({super.key});

  @override
  State<PrinterPage> createState() => _PrinterPageState();
}

class _PrinterPageState extends State<PrinterPage> {
  @override
  void initState() {
    super.initState();
    // Computers print through the system print window: no Bluetooth.
    if (!onComputer) context.read<PrinterBloc>().add(InitPrinterEvent());
  }

  void _add(PrinterEvent event) => context.read<PrinterBloc>().add(event);

  void _said(BuildContext context, PrinterState state) {
    switch (state.status) {
      case PrinterStatus.connected:
        showStockMessage(context, tr('Connected to printer'));
      case PrinterStatus.testPrinted:
        showStockMessage(context, tr('Test page sent to the printer'));
      case PrinterStatus.scanFailure || PrinterStatus.connectionFailure:
        showStockMessage(
            context, state.errorMessage ?? tr('Failed to connect to printer'),
            error: true);
      default:
    }
  }

  Future<void> _forget() async {
    final ok = await showConfirmSheet(
      context: context,
      title: tr('Forget this printer?'),
      message: tr('Receipts will not print until you choose a printer again.'),
      actionLabel: tr('Forget'),
    );
    if (ok && mounted) _add(DisconnectPrinterEvent());
  }

  void _test() {
    final shop = context.read<ShopBloc>().state;
    _add(TestPrintEvent(shop is ShopLoaded ? shop.shop.name : ''));
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return const _DesktopPrinter();
    final colors = PosColors.of(context);
    context.watch<ShopBloc>();
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: tr('Receipt printer')),
            Expanded(
              child: onComputer
                  ? Center(
                      child: EmptyState(
                        icon: Icons.print_outlined,
                        title: onWindows
                            ? tr('Printing from this computer')
                            : tr('Printing from a browser'),
                        message: onWindows
                            ? tr('Receipts open in the Windows print window. '
                                'Choose any printer this computer has.')
                            : tr('Receipts open in the browser\'s print '
                                'window. Choose any printer this computer has.'),
                      ),
                    )
                  : BlocConsumer<PrinterBloc, PrinterState>(
                listenWhen: (p, c) => p.status != c.status,
                listener: _said,
                builder: (context, state) => _body(colors, state),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(PosColors colors, PrinterState state) {
    final busy = state.status == PrinterStatus.scanning ||
        state.status == PrinterStatus.connecting ||
        state.status == PrinterStatus.testPrinting;
    final mac = state.connectedMac;
    final name = (state.connectedName ?? '').trim();
    final others = [
      for (final d in state.devices)
        if (d.macAdress != mac) d,
    ];
    return ListView(
      padding: EdgeInsets.fromLTRB(AppSpacing.lg, 4, AppSpacing.lg,
          MediaQuery.paddingOf(context).bottom + 24),
      children: [
        MenuGroup(children: [
          MenuTile(
            key: const ValueKey('printer-mine'),
            icon: mac == null ? Icons.print_disabled_outlined : Icons.print_outlined,
            title: mac == null
                ? tr('No printer yet')
                : (name.isEmpty ? tr('Receipt printer') : name),
            subtitle: mac == null
                ? tr('Sales still work, and receipts can go by WhatsApp')
                : tr('Receipts print here'),
            iconColor: mac == null ? colors.textSecondary : colors.success,
            iconBackground: mac == null ? colors.stepperBg : colors.successSoft,
            showChevron: false,
          ),
        ]),
        if (mac != null) ...[
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  key: const ValueKey('printer-forget'),
                  label: tr('Forget'),
                  style: AppButtonStyle.secondary,
                  onPressed: busy ? null : _forget,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: AppButton(
                  key: const ValueKey('printer-test'),
                  label: state.status == PrinterStatus.testPrinting
                      ? tr('Printing…')
                      : tr('Print a test page'),
                  icon: Icons.receipt_long_outlined,
                  onPressed: busy ? null : _test,
                ),
              ),
            ],
          ),
        ],
        if (others.isNotEmpty) ...[
          SectionTitle(tr('Choose a printer')),
          MenuGroup(children: [
            for (final d in others)
              MenuTile(
                key: ValueKey('printer-${d.macAdress}'),
                icon: Icons.bluetooth_rounded,
                title: d.name.trim().isEmpty ? d.macAdress : d.name,
                subtitle: tr('Tap to connect'),
                onTap: busy
                    ? null
                    : () => _add(
                        ConnectPrinterEvent(mac: d.macAdress, name: d.name)),
              ),
          ]),
        ],
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          key: const ValueKey('printer-find'),
          label: switch (state.status) {
            PrinterStatus.scanning => tr('Looking…'),
            PrinterStatus.connecting => tr('Connecting…'),
            _ => tr('Find printers'),
          },
          icon: Icons.bluetooth_searching_rounded,
          style: mac == null ? AppButtonStyle.primary : AppButtonStyle.tonal,
          onPressed: busy ? null : () => _add(ScanPrintersEvent()),
        ),
        SectionTitle(tr('A new printer')),
        SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, step) in [
                tr('Switch the printer on and keep it close.'),
                tr('Open the phone\'s Bluetooth settings and pair with it. '
                    'The PIN is often 0000 or 1234.'),
                tr('Come back here and tap Find printers.'),
              ].indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text('${i + 1}. $step',
                      style: TextStyle(
                          fontSize: 14.5,
                          height: 1.4,
                          color: colors.textSecondary)),
                ),
              const SizedBox(height: 4),
              AppButton(
                label: tr('Bluetooth settings'),
                icon: Icons.settings_bluetooth_rounded,
                style: AppButtonStyle.secondary,
                onPressed: () => AppSettings.openAppSettings(
                    type: AppSettingsType.bluetooth),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
