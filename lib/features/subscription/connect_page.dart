import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/data/businesses.dart';
import '../../core/l10n/l10n.dart';
import '../../core/services/sync_service.dart';
import '../../core/utils/on_web.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../../core/services/google_auth.dart';
import '../account/google_button.dart';
import '../account/google_flow.dart';
import '../businesses/business_choice.dart';
import '../shop/presentation/bloc/shop_bloc.dart';

/// Shown when this phone isn't signed in to the shop's online account
/// (an install from before accounts were needed, or after signing out).
/// Route: /connect.
class ConnectAccountPage extends StatefulWidget {
  const ConnectAccountPage({super.key});

  @override
  State<ConnectAccountPage> createState() => _ConnectAccountPageState();
}

class _ConnectAccountPageState extends State<ConnectAccountPage> {
  String _server = SyncService.serverUrl;
  bool _working = false;
  String? _error;

  Future<void> _google() async {
    setState(() {
      _working = true;
      _error = null;
    });
    final shop = context.read<ShopBloc>().state;
    final name = shop is ShopLoaded && shop.shop.name != 'My Shop'
        ? shop.shop.name.trim()
        : '';
    final phone = shop is ShopLoaded ? shop.shop.phoneNumber.trim() : '';
    final result = await continueWithGoogle(
      context,
      serverUrl: _server,
      businessName: name.isEmpty ? null : name,
      phone: phone.isEmpty ? null : phone,
    );
    if (!mounted) return;
    setState(() {
      _working = false;
      if (result != null && !result.success) _error = result.message;
    });
    if (result == null || !result.success) return;
    showSuccessBurst(context,
        title: tr('Signed in'),
        subtitle: result.deletionCancelled
            ? tr('The account will not be deleted')
            : SyncService.businessName);
    context.go('/home');
  }

  /// Why this phone is signed out, when it wasn't done here.
  static String? get _notice {
    final closing = SyncService.closingOn;
    if (closing != null) {
      return tr(
          'This shop\'s online account is erased on {date}. Sign in before '
          'then to keep it.',
          {'date': DateFormat('d MMM y').format(closing)});
    }
    if (!SyncService.isPaused) return null;
    final waiting = SyncService.unsentChanges;
    return waiting == 0
        ? tr('This phone was signed out from another phone.')
        : trn(
            waiting,
            'This phone was signed out from another phone. {n} change waits '
                'here and is sent when you sign in to the same account.',
            'This phone was signed out from another phone. {n} changes wait '
                'here and are sent when you sign in to the same account.');
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: colors.panel,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(height: 24),
                    Container(
                      width: 96,
                      height: 96,
                      decoration: BoxDecoration(
                        color: colors.accentSoft,
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: const Icon(Icons.cloud_done_rounded,
                          size: 48, color: AppTheme.primaryColor),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      onWindows
                          ? tr('Connect your account')
                          : tr('Connect your Google account'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 24,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      onComputer
                          ? tr('Trezora now keeps every shop in an online '
                              'account. Sign in to keep selling. Everything '
                              'on this computer stays and is backed up to '
                              'the account.')
                          : tr('Trezora now keeps every shop in an online '
                              'account. Sign in to keep selling. Everything '
                              'on this phone stays and is backed up to the '
                              'account.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.45,
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (_notice case final String notice) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: colors.warningSoft,
                          borderRadius: BorderRadius.circular(AppRadius.tile),
                        ),
                        child: Text(
                          notice,
                          style: TextStyle(
                              fontSize: 14,
                              height: 1.4,
                              color: colors.textPrimary),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    const AccountBenefits(),
                    const SizedBox(height: 24),
                    if (_error != null) ...[
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 14,
                            color: colors.danger,
                            fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (GoogleAuth.available) ...[
                      GoogleButton(onPressed: _google, busy: _working),
                      const SizedBox(height: 8),
                    ],
                    TextButton(
                      onPressed: _working
                          ? null
                          : () => context.push('/account?mode=signin'),
                      child: Text(
                        GoogleAuth.available
                            ? tr('Sign in with email instead')
                            : tr('Sign in with email'),
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (Businesses.others.isNotEmpty)
                      TextButton.icon(
                        key: const ValueKey('switch-business'),
                        onPressed: _working
                            ? null
                            : () => showPhoneBusinesses(context),
                        icon: const Icon(Icons.swap_horiz_rounded, size: 20),
                        label: Text(
                          tr('Open another business'),
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ServerAddressRow(
                      value: _server,
                      onChanged: (v) => setState(() => _server = v),
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Why sign in: free trial, online backup, more phones.
class AccountBenefits extends StatelessWidget {
  const AccountBenefits({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget row(IconData icon, String title, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconChip(icon: icon, size: 40, iconSize: 20),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        children: [
          row(Icons.celebration_outlined, tr('Free trial'),
              tr('Everything in the app, no payment needed to start.')),
          row(Icons.cloud_sync_outlined, tr('Safe online'),
              tr('Sales and stock are backed up as you work.')),
          row(Icons.devices_outlined, tr('More phones'),
              tr('Staff can sell on their own phones with a PIN.')),
        ],
      ),
    );
  }
}
