import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../domain/entities/product.dart';
import '../bloc/product_bloc.dart';

/// Asks first, then moves [product] to the recycle bin. True when deleted.
Future<bool> deleteProduct(BuildContext context, Product product) async {
  final bloc = context.read<ProductBloc>();
  final ok = await showAppSheet<bool>(
    context: context,
    title: tr('Delete product?'),
    subtitle: tr('"{name}" goes to the recycle bin for 30 days. Past '
        'receipts keep their records.', {'name': product.name}),
    builder: (sheetContext) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Row(
        children: [
          Expanded(
            child: AppButton(
              label: tr('Keep'),
              style: AppButtonStyle.secondary,
              onPressed: () => Navigator.of(sheetContext).pop(false),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: AppButton(
              label: tr('Delete'),
              icon: AppIcons.delete,
              style: AppButtonStyle.danger,
              onPressed: () => Navigator.of(sheetContext).pop(true),
            ),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return false;
  bloc.add(DeleteProduct(product.id));
  return true;
}
