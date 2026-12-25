import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:printing/printing.dart';

import '../../../core/utils/go_back.dart';
import '../../../core/widgets/ui/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../desktop/desktop_frame.dart';
import '../../desktop/widgets/detail_parts.dart';
import '../../desktop/widgets/page_header.dart';
import '../../shop/domain/entities/shop.dart';
import '../../shop/presentation/bloc/shop_bloc.dart';
import '../domain/invoice.dart';
import '../invoice_pdf.dart';
import '../../../core/l10n/l10n.dart';

/// The A4 PDF as it will look, before or after saving.
class InvoicePreviewPage extends StatelessWidget implements DesktopLayout {
  final Invoice invoice;

  /// Paid so far (saved invoices).
  final double paid;

  const InvoicePreviewPage({super.key, required this.invoice, this.paid = 0});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final state = context.watch<ShopBloc>().state;
    final shop = state is ShopLoaded ? state.shop : const Shop();
    if (DesktopScope.of(context)) return _desktop(context, shop);
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, AppSpacing.lg, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr('Back'),
                    onPressed: () => context.goBack('/invoices'),
                    icon: Icon(AppIcons.back,
                        size: 26, color: colors.textPrimary),
                  ),
                  Expanded(
                    child: Text(
                      '${invoice.kind.label} ${invoice.number}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PdfPreview(
                build: (_) => InvoicePdf.build(invoice, shop, paid: paid),
                pdfFileName: InvoicePdf.fileName(invoice),
                canChangeOrientation: false,
                canChangePageFormat: false,
                canDebug: false,
                allowPrinting: true,
                allowSharing: true,
                scrollViewDecoration: BoxDecoration(color: colors.panel),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// On a computer: the usual header with Print and Share, and the pages
  /// on the panel without the phone's button bar.
  Widget _desktop(BuildContext context, Shop shop) {
    final colors = PosColors.of(context);
    return Scaffold(
      backgroundColor: colors.panel,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 22, 28, 16),
            child: DetailHeader(
              title: '${invoice.kind.label} ${invoice.number}',
              backTo: '/invoices',
              actions: [
                BarAction(
                  key: const ValueKey('preview-share'),
                  icon: AppIcons.share,
                  label: tr('Share'),
                  onTap: () => InvoicePdf.share(invoice, shop, paid: paid),
                ),
              ],
              primary: BarAction(
                key: const ValueKey('preview-print'),
                icon: AppIcons.printer,
                label: tr('Print'),
                onTap: () => InvoicePdf.print(invoice, shop, paid: paid),
              ),
            ),
          ),
          Expanded(
            child: PdfPreview(
              key: const ValueKey('invoice-pdf-preview'),
              build: (_) => InvoicePdf.build(invoice, shop, paid: paid),
              pdfFileName: InvoicePdf.fileName(invoice),
              useActions: false,
              canChangeOrientation: false,
              canChangePageFormat: false,
              canDebug: false,
              maxPageWidth: 760,
              scrollViewDecoration: BoxDecoration(color: colors.panel),
            ),
          ),
        ],
      ),
    );
  }
}
