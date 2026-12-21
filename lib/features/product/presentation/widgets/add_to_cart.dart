import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../billing/presentation/bloc/billing_bloc.dart';
import '../../domain/entities/product.dart';

/// Puts one [product] in the cart and says so, with a way to the cart.
void addToCart(BuildContext context, Product product) {
  context.read<BillingBloc>().add(AddProductToCartEvent(product));
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(tr('Added {name} to the cart', {'name': product.name})),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 3),
      // A bar with a button would otherwise stay until it is tapped.
      persist: false,
      action: SnackBarAction(
        label: tr('View cart'),
        onPressed: () => context.push('/checkout'),
      ),
    ));
}
