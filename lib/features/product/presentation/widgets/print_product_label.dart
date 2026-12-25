import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../core/utils/on_web.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/services/label_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../settings/presentation/bloc/printer_bloc.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../../domain/entities/food_label.dart';
import '../../domain/entities/product.dart';

enum _Output { bluetooth, pdf, share }

typedef _Choice = ({
  _Output output,
  int copies,
  bool showPrice,
  DateTime packedOn
});

/// Prints labels from a product's page. Tests replace [service].
abstract final class ProductLabelPrinter {
  @visibleForTesting
  static LabelService service = LabelService();

  /// Labels with the product's code as a QR code.
  static Future<void> qr(BuildContext context, Product product) async {
    final choice = await _ask(context, product, title: tr('Print QR'));
    if (choice == null || !context.mounted) return;
    final requests = [_request(product, choice.copies)];
    await _run(
      context,
      choice,
      bluetooth: (mac) => service.printThermal(requests,
          showPrice: choice.showPrice, savedPrinterMac: mac, qr: true),
      pdf: () => service.buildPdf(requests,
          layout: LabelSheetLayout.stickers,
          showPrice: choice.showPrice,
          qr: true),
    );
  }

  /// Labels for a packed food: ingredients, dates, nutrition.
  static Future<void> food(BuildContext context, Product product) async {
    final details = product.foodLabel;
    if (details == null) return;
    final choice = await _ask(context, product,
        title: tr('Print food label'), food: details);
    if (choice == null || !context.mounted) return;
    final shop = context.read<ShopBloc>().state;
    final request = FoodLabelRequest(
      label: _request(product, choice.copies),
      details: details,
      packedOn: choice.packedOn,
      packedBy: shop is ShopLoaded
          ? [shop.shop.name.trim(), shop.shop.phoneNumber.trim()]
              .where((s) => s.isNotEmpty)
              .join(', ')
          : '',
    );
    await _run(
      context,
      choice,
      bluetooth: (mac) =>
          service.printFoodThermal(request, savedPrinterMac: mac),
      pdf: () => service.buildFoodPdf(request),
    );
  }

  static LabelRequest _request(Product p, int copies) => LabelRequest(
      name: p.name, barcode: p.barcode, price: p.price, copies: copies);

  static Future<_Choice?> _ask(BuildContext context, Product product,
          {required String title, FoodLabel? food}) =>
      showAppSheet<_Choice>(
        context: context,
        title: title,
        subtitle: product.name,
        builder: (_) => _PrintOptions(food: food),
      );

  static Future<void> _run(
    BuildContext context,
    _Choice choice, {
    required Future<String?> Function(String? mac) bluetooth,
    required Future<dynamic> Function() pdf,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text, {required bool ok}) => messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(text),
        backgroundColor: ok ? AppTheme.successColor : AppTheme.errorColor,
        behavior: SnackBarBehavior.floating,
      ));
    if (choice.output == _Output.bluetooth) {
      final error =
          await bluetooth(context.read<PrinterBloc>().state.connectedMac);
      say(
          error ??
              trn(choice.copies, 'Sent {n} label to the printer',
                  'Sent {n} labels to the printer'),
          ok: error == null);
      return;
    }
    try {
      final bytes = await pdf();
      await (choice.output == _Output.pdf
          ? service.printPdf(bytes)
          : service.sharePdf(bytes));
    } catch (e) {
      say(tr('Could not create the PDF: {e}', {'e': e}), ok: false);
    }
  }
}

class _PrintOptions extends StatefulWidget {
  final FoodLabel? food;

  const _PrintOptions({this.food});

  @override
  State<_PrintOptions> createState() => _PrintOptionsState();
}

class _PrintOptionsState extends State<_PrintOptions> {
  static final _date = DateFormat('d MMM y');
  int _copies = 1;
  bool _showPrice = false;
  DateTime _packedOn = DateUtils.dateOnly(DateTime.now());

  void _print(_Output output) => Navigator.of(context).pop((
        output: output,
        copies: _copies,
        showPrice: _showPrice,
        packedOn: _packedOn,
      ));

  Future<void> _pickDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _packedOn,
      firstDate: DateTime(today.year - 2),
      lastDate: today.add(const Duration(days: 60)),
    );
    if (picked != null && mounted) setState(() => _packedOn = picked);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final food = widget.food;
    final best = food?.bestBefore(_packedOn);

    Widget step(IconData icon, String tooltip, int by) {
      final next = math.min(99, math.max(1, _copies + by));
      return IconButton(
        tooltip: tooltip,
        onPressed:
            next == _copies ? null : () => setState(() => _copies = next),
        icon: Icon(icon, size: 20),
        color: colors.accent,
        disabledColor: colors.textMuted,
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          MenuGroup(children: [
            MenuTile(
              icon: AppIcons.copy,
              title: tr('Copies'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  step(AppIcons.minus, tr('One less'), -1),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 30),
                    child: Text(
                      '$_copies',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  step(AppIcons.add, tr('One more'), 1),
                ],
              ),
            ),
            if (food == null)
              MenuTile(
                icon: AppIcons.price,
                title: tr('Show price on label'),
                onTap: () => setState(() => _showPrice = !_showPrice),
                trailing: Switch(
                  value: _showPrice,
                  activeTrackColor: colors.accent,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: (v) => setState(() => _showPrice = v),
                ),
              )
            else
              MenuTile(
                icon: AppIcons.calendar,
                title: tr('Packed on'),
                subtitle: best == null
                    ? null
                    : tr('Best before {date}', {
                        // Kept on one line.
                        'date': _date.format(best).replaceAll(' ', '\u00A0'),
                      }),
                value: _date.format(_packedOn),
                onTap: _pickDate,
              ),
          ]),
          const SizedBox(height: 12),
          if (!onComputer) ...[
            AppButton(
              label: tr('Print on Bluetooth printer'),
              icon: AppIcons.printer,
              onPressed: () => _print(_Output.bluetooth),
            ),
            const SizedBox(height: 8),
          ],
          AppButton(
            label: tr('Print or save as PDF'),
            icon: AppIcons.note,
            style: onComputer ? AppButtonStyle.primary : AppButtonStyle.tonal,
            onPressed: () => _print(_Output.pdf),
          ),
          const SizedBox(height: 8),
          AppButton(
            label: tr('Share (WhatsApp, email…)'),
            icon: AppIcons.share,
            style: AppButtonStyle.tonal,
            onPressed: () => _print(_Output.share),
          ),
        ],
      ),
    );
  }
}
