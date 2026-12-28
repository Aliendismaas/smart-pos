import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/data/businesses.dart';
import '../../core/l10n/l10n.dart';
import '../../core/services/sync_service.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../billing/presentation/bloc/billing_bloc.dart';
import '../subscription/subscription.dart';

/// "Free trial · 23 days left", "Ended"… for a business in the list.
String businessStatus(OwnedBusiness b) {
  final status = SubStatus.values.where((s) => s.name == b.status).firstOrNull;
  return switch (status) {
    null => '',
    SubStatus.trial => trn(b.daysLeft, 'Free trial · {n} day left',
        'Free trial · {n} days left'),
    SubStatus.active ||
    SubStatus.expiring =>
      trn(b.daysLeft, 'Active · {n} day left', 'Active · {n} days left'),
    _ => status.label,
  };
}

/// When a sign-in answers with several businesses, asks which one this
/// phone is for and signs in again with it. Null when they back out.
Future<SyncResult?> chooseBusiness(
  BuildContext context,
  SyncResult result,
  Future<SyncResult> Function(String businessId) signIn,
) async {
  if (result.choices.isEmpty) return result;
  final picked = await showAppPickerSheet<String>(
    context: context,
    title: tr('Which business is this phone for?'),
    searchHint: tr('Search'),
    options: [
      for (final b in result.choices)
        PickerOption(b.id, b.name, icon: Icons.storefront_outlined, tag: b.code),
    ],
  );
  return picked == null ? null : signIn(picked);
}

/// Other businesses on this phone, for when this one is signed out.
Future<void> showPhoneBusinesses(BuildContext context) async {
  final others = Businesses.others;
  final picked = await showAppPickerSheet<String>(
    context: context,
    title: tr('Open another business'),
    searchHint: tr('Search'),
    options: [
      for (final b in others)
        PickerOption(b.key, b.name,
            icon: Icons.storefront_outlined, tag: b.code),
    ],
  );
  if (picked == null || !context.mounted) return;
  if (!await leaveCart(context)) return;
  final b = others.firstWhere((b) => b.key == picked);
  await Businesses.open(b.key, name: b.name);
}

/// The cart isn't saved, so leaving loses it; sales on hold stay with
/// this business. True when the cart is empty or the person is fine with
/// that.
Future<bool> leaveCart(BuildContext context) async {
  final cart = context.read<BillingBloc?>()?.state;
  if (cart == null || cart.cartItems.isEmpty) return true;
  return showConfirmSheet(
    context: context,
    title: tr('Leave the sale you started?'),
    message: tr('Items in the cart are cleared when you switch to another '
        'business. Put the sale on hold to keep it for later.'),
    actionLabel: tr('Switch anyway'),
    keepLabel: tr('Stay here'),
  );
}
