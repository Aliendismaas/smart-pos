import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';

import 'account_photo.dart';
import '../../core/data/hive_database.dart';
import '../../core/services/google_auth.dart';
import '../../core/services/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/on_web.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../businesses/business_choice.dart';
import '../onboarding/onboarding.dart';
import '../shop/presentation/bloc/shop_bloc.dart';
import '../shop/presentation/widgets/shop_fields.dart';
import 'delete_account.dart';
import 'google_button.dart';
import 'phones_section.dart';
import '../../core/l10n/l10n.dart';
import '../desktop/desktop_frame.dart';
import '../desktop/widgets/page_header.dart';
import '../desktop/widgets/total_card.dart';

part 'account_desktop.dart';

/// The shop's online account: create one or sign in, then see sync status,
/// sync now or sign out. Route: /account (`?mode=signin` opens on Sign in,
/// `?from=welcome` goes home after signing in).
class AccountPage extends StatefulWidget implements DesktopLayout {
  final bool signIn;
  final bool fromWelcome;

  const AccountPage({super.key, this.signIn = false, this.fromWelcome = false});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

enum _Mode { create, signIn }

class _AccountPageState extends State<AccountPage> {
  late _Mode _mode = widget.signIn ? _Mode.signIn : _Mode.create;
  final _business = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _server = TextEditingController(text: SyncService.serverUrl);
  bool _showPassword = false;
  bool _showServer = false;
  bool _working = false;
  bool _googleWorking = false;
  String? _error;
  String? _syncMessage;

  @override
  void initState() {
    super.initState();
    final shop = context.read<ShopBloc>().state;
    if (shop is ShopLoaded && shop.shop.name != 'My Shop') {
      _business.text = shop.shop.name;
    }
    for (final c in [_business, _name, _email, _password, _server]) {
      c.addListener(() => setState(() => _error = null));
    }
  }

  @override
  void dispose() {
    for (final c in [_business, _name, _email, _phone, _password, _server]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _valid {
    final emailOk = _mode == _Mode.signIn
        ? _email.text.trim().isNotEmpty
        : RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim());
    final base = emailOk &&
        _password.text.length >= (_mode == _Mode.create ? 6 : 1) &&
        _server.text.trim().isNotEmpty;
    if (_mode == _Mode.signIn) return base;
    return base &&
        _business.text.trim().isNotEmpty &&
        _name.text.trim().isNotEmpty;
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _working = true;
      _error = null;
    });
    SyncResult? result = _mode == _Mode.create
        ? await SyncService.register(
            serverUrl: _server.text,
            businessName: _business.text,
            name: _name.text,
            email: _email.text,
            phone: _phone.text,
            password: _password.text,
          )
        : await SyncService.connect(
            serverUrl: _server.text,
            email: _email.text,
            password: _password.text,
          );
    if (!mounted) return;
    result = await chooseBusiness(
      context,
      result,
      (id) => SyncService.connect(
        serverUrl: _server.text,
        email: _email.text,
        password: _password.text,
        businessId: id,
      ),
    );
    if (!mounted) return;
    if (result == null) {
      setState(() => _working = false);
      return;
    }
    await _finish(result);
  }

  /// Continue with Google: Google's account picker, then the server. A new
  /// account is asked for its shop name (unless typed in already).
  Future<void> _google() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _googleWorking = true;
      _error = null;
    });
    String? idToken;
    try {
      idToken = await GoogleAuth.getIdToken();
    } on GoogleAuthError catch (e) {
      idToken = null;
      if (mounted) setState(() => _error = e.message);
    }
    if (!mounted) return;
    if (idToken == null) {
      setState(() => _googleWorking = false);
      return;
    }
    final creating = _mode == _Mode.create;
    var result = await SyncService.signInWithGoogle(
      serverUrl: _server.text,
      idToken: idToken,
      businessName: creating ? _business.text : null,
      phone: creating ? _phone.text : null,
    );
    if (!mounted) return;
    if (result.needsBusinessName) {
      setState(() => _googleWorking = false);
      final business = await showTextPromptSheet(
        context: context,
        title: tr('Name your shop'),
        subtitle: tr(
            'No account uses {email} yet. A new one will be made for your '
            'shop.',
            {'email': result.googleEmail ?? tr('this Google account')}),
        hint: tr('e.g. Duka la Asha'),
        actionLabel: tr('Create account'),
      );
      if (!mounted) return;
      if (business == null || business.trim().isEmpty) {
        setState(() => _googleWorking = false);
        return;
      }
      result = await SyncService.signInWithGoogle(
        serverUrl: _server.text,
        idToken: idToken,
        businessName: business,
      );
      if (!mounted) return;
    }
    final chosen = await chooseBusiness(
      context,
      result,
      (id) => SyncService.signInWithGoogle(
          serverUrl: _server.text, idToken: idToken!, businessId: id),
    );
    if (!mounted) return;
    if (chosen == null) {
      setState(() => _googleWorking = false);
      return;
    }
    await _finish(chosen);
  }

  Future<void> _finish(SyncResult result) async {
    setState(() {
      _working = false;
      _googleWorking = false;
      if (!result.success) _error = result.message;
    });
    if (!result.success) return;

    _password.clear();
    showSuccessBurst(
      context,
      title: result.message == tr('Account created')
          ? tr('Account created')
          : tr('Signed in'),
      subtitle: result.deletionCancelled
          ? tr('The account will not be deleted')
          : SyncService.businessName,
    );
    if (result.message != tr('Account created') &&
        result.message != tr('Signed in')) {
      setState(() => _syncMessage = result.message);
    }
    // In a browser this page may be the first one opened.
    if (widget.fromWelcome || (onWeb && Onboarding.needed)) {
      await Onboarding.markDone();
      if (mounted) context.go('/home');
    }
  }

  Future<void> _syncNow() async {
    final result = await SyncService.performSync();
    if (!mounted) return;
    setState(() => _syncMessage = result.message);
    if (!SyncService.isConnected) setState(() {});
  }

  Future<void> _signOut() async {
    final pending = SyncService.unsentChanges;
    final yes = await showConfirmSheet(
      context: context,
      title: tr('Sign out of {businessName}?', {'businessName': SyncService.businessName}),
      message: pending > 0
          ? trn(
              pending,
              'Everything stays on this phone, but {n} change has not '
                  'reached the account yet and will not be sent.',
              'Everything stays on this phone, but {n} changes have not '
                  'reached the account yet and will not be sent.')
          : tr('Everything stays on this phone. Sign in again to keep syncing.'),
      actionLabel: tr('Sign out'),
    );
    if (!yes) return;
    await SyncService.disconnect();
    if (mounted) {
      setState(() {
        _syncMessage = null;
        _mode = _Mode.signIn;
      });
    }
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(widget.fromWelcome ? '/welcome' : '/manage');
    }
  }

  @override
  Widget build(BuildContext context) {
    // Also before set-up, when the page stands alone on a computer.
    if (DesktopScope.of(context) ||
        (onComputer &&
            MediaQuery.sizeOf(context).width >= DesktopFrame.minWidth)) {
      return _DesktopAccount(this);
    }
    final colors = PosColors.of(context);
    final connected = SyncService.isConnected;
    return Scaffold(
      backgroundColor: colors.panel,
      bottomNavigationBar: connected ? null : _bottomButton(colors),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 16, 12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr('Back'),
                    onPressed: _back,
                    icon: Icon(AppIcons.back,
                        size: 26, color: colors.textPrimary),
                  ),
                  Expanded(
                    child: Text(
                      tr('Online account'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppSize.pageTitle,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: Motion.of(context, Motion.medium),
                child: connected
                    ? _SignedIn(
                        key: const ValueKey('in'),
                        message: _syncMessage,
                        onSync: _syncNow,
                        onSignOut: _signOut,
                      )
                    : _form(colors),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bottomButton(PosColors colors) => Container(
        decoration: BoxDecoration(
          color: colors.panel,
          border: Border(top: BorderSide(color: colors.divider)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: _submitButton(),
          ),
        ),
      );

  Widget _submitButton() => AppButton(
              key: const ValueKey('account-submit'),
              label: _working
                  ? tr('Please wait…')
                  : _mode == _Mode.create
                      ? tr('Create account')
                      : tr('Sign in'),
              icon: _mode == _Mode.create
                  ? Icons.cloud_upload_outlined
                  : Icons.login_rounded,
              onPressed:
                  _valid && !_working && !_googleWorking ? _submit : null,
            );

  Widget _form(PosColors colors) {
    return ListView(
      key: const ValueKey('form'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        HeroCard(
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(Icons.cloud_done_outlined,
                    color: Colors.white, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Keep your shop safe online'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr('Back up sales, stock and customers, and use the same '
                      'shop on more phones.'),
                      style: const TextStyle(
                          color: Colors.white, fontSize: 14, height: 1.35),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        ..._fields(colors),
      ],
    );
  }

  /// New account or sign in, Google, the fields, the error and the server.
  List<Widget> _fields(PosColors colors) {
    final creating = _mode == _Mode.create;
    return [
        PillToggle<_Mode>(
          options: [
            PillOption(_Mode.create, tr('New account')),
            PillOption(_Mode.signIn, tr('Sign in')),
          ],
          value: _mode,
          onChanged: (m) => setState(() {
            _mode = m;
            _error = null;
          }),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (GoogleAuth.available) ...[
          GoogleButton(
            busy: _googleWorking,
            onPressed: _working ? null : _google,
          ),
          OrDivider(text: creating ? tr('or create with email') : tr('or sign in with email')),
        ],
        Reveal(
          visible: creating,
          child: Column(
            children: [
              TextField(
                key: const ValueKey('account-business'),
                controller: _business,
                textCapitalization: TextCapitalization.words,
                decoration: shopField(context, tr('Shop name'), tr('e.g. Duka la Asha'),
                    icon: Icons.storefront_outlined),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const ValueKey('account-name'),
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: shopField(context, tr('Your name'), tr('e.g. Asha'),
                    icon: Icons.person_outline_rounded),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
          ),
        ),
        TextField(
          key: const ValueKey('account-email'),
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          decoration: shopField(context, creating ? tr('Email') : tr('Email or phone'),
              creating ? 'you@example.com' : tr('Used when the account was made'),
              icon: Icons.alternate_email_rounded),
        ),
        const SizedBox(height: AppSpacing.md),
        Reveal(
          visible: creating,
          child: Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: TextField(
              key: const ValueKey('account-phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: shopField(
                  context, tr('Phone (optional)'), tr('Also works for signing in'),
                  icon: Icons.phone_outlined),
            ),
          ),
        ),
        TextField(
          key: const ValueKey('account-password'),
          controller: _password,
          obscureText: !_showPassword,
          autocorrect: false,
          enableSuggestions: false,
          onSubmitted: (_) => _valid && !_working ? _submit() : null,
          decoration: shopField(
            context,
            tr('Password'),
            creating ? tr('At least 6 characters') : '',
            icon: Icons.lock_outline_rounded,
          ).copyWith(
            suffixIcon: IconButton(
              tooltip: _showPassword ? tr('Hide password') : tr('Show password'),
              onPressed: () => setState(() => _showPassword = !_showPassword),
              icon: Icon(
                _showPassword
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                color: colors.textSecondary,
              ),
            ),
          ),
        ),
        Reveal(
          visible: _error != null,
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: _Note(
              text: _error ?? '',
              icon: Icons.error_outline_rounded,
              color: colors.danger,
              background: colors.dangerSoft,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        MenuGroup(children: [
          MenuTile(
            icon: Icons.dns_outlined,
            title: tr('Server'),
            subtitle: _server.text.trim().isEmpty ? tr('Not set') : _server.text,
            showChevron: false,
            trailing: Icon(
              _showServer
                  ? Icons.expand_less_rounded
                  : Icons.expand_more_rounded,
              color: colors.textSecondary,
            ),
            onTap: () => setState(() => _showServer = !_showServer),
          ),
          if (_showServer)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: TextField(
                key: const ValueKey('account-server'),
                controller: _server,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: shopField(
                    context, tr('Server address'), tr('e.g. http://192.168.1.20:8000')),
              ),
            ),
        ]),
    ];
  }
}

/// Status, sync now and sign out, once signed in.
class _SignedIn extends StatelessWidget {
  final String? message;
  final VoidCallback onSync;
  final VoidCallback onSignOut;

  const _SignedIn({
    super.key,
    required this.message,
    required this.onSync,
    required this.onSignOut,
  });

  static String _ago(DateTime? time) {
    if (time == null) return tr('Not yet');
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return tr('Just now');
    if (diff.inMinutes < 60) return tr('{inMinutes} min ago', {'inMinutes': diff.inMinutes});
    final now = DateTime.now();
    if (time.year == now.year &&
        time.month == now.month &&
        time.day == now.day) {
      return tr('Today {date}', {'date': DateFormat('HH:mm').format(time)});
    }
    return DateFormat('d MMM, HH:mm').format(time);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final queue = HiveDatabase.isOpen(HiveDatabase.syncQueueBoxName)
        ? HiveDatabase.syncQueueBox.listenable()
        : null;
    return AnimatedBuilder(
      animation: Listenable.merge([
        SyncService.busy,
        SyncService.dataVersion,
        if (queue != null) queue,
      ]),
      builder: (context, _) {
        final busy = SyncService.busy.value;
        final pending = SyncService.unsentChanges;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            HeroCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          SyncService.businessName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      HeroPill(
                        label: busy ? tr('Syncing') : tr('On'),
                        trailingIcon: busy
                            ? Icons.sync_rounded
                            : Icons.cloud_done_outlined,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (SyncService.userPhoto != null) ...[
                        AccountPhoto(
                          name: SyncService.userName,
                          size: 30,
                          circle: true,
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Text(
                          tr('Signed in as {userEmail}', {'userEmail': SyncService.userEmail}),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            MenuGroup(children: [
              MenuTile(
                icon: Icons.history_rounded,
                title: tr('Last synced'),
                value: _ago(SyncService.lastSynced),
                showChevron: false,
              ),
              MenuTile(
                icon: Icons.outbox_outlined,
                title: tr('Waiting to send'),
                value: pending == 0 ? tr('Nothing') : '$pending',
                showChevron: false,
                iconColor: pending == 0 ? null : colors.warning,
                iconBackground: pending == 0 ? null : colors.warningSoft,
              ),
              MenuTile(
                icon: Icons.dns_outlined,
                title: tr('Server'),
                subtitle: SyncService.serverUrl,
                showChevron: false,
              ),
            ]),
            Reveal(
              visible: message != null,
              child: Padding(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: _Note(
                  text: message ?? '',
                  icon: Icons.info_outline_rounded,
                  color: colors.accent,
                  background: colors.accentSoft,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: busy ? tr('Syncing…') : tr('Sync now'),
              icon: Icons.sync_rounded,
              onPressed: busy ? null : onSync,
            ),
            const SizedBox(height: AppSpacing.md),
            AppButton(
              label: tr('Sign out'),
              icon: Icons.logout_rounded,
              style: AppButtonStyle.dangerTonal,
              onPressed: busy ? null : onSignOut,
            ),
            const PhonesSection(),
            const SizedBox(height: AppSpacing.lg),
            Text(
              tr('Changes sync by themselves a few seconds after you make '
              'them, and when the app opens. Photos of expense receipts '
              'stay on the phone that took them.'),
              style: TextStyle(
                  fontSize: 13, height: 1.4, color: colors.textSecondary),
            ),
            const SizedBox(height: AppSpacing.lg),
            MenuGroup(children: [
              MenuTile(
                key: const ValueKey('delete-account'),
                icon: Icons.delete_forever_outlined,
                title: tr('Delete account'),
                subtitle: tr('Erase the shop from the server'),
                iconColor: colors.danger,
                iconBackground: colors.dangerSoft,
                onTap: busy ? null : () => showDeleteAccountSheet(context),
              ),
            ]),
          ],
        );
      },
    );
  }
}

class _Note extends StatelessWidget {
  final String text;
  final IconData icon;
  final Color color;
  final Color background;

  const _Note({
    required this.text,
    required this.icon,
    required this.color,
    required this.background,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.tile),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 14,
                height: 1.35,
                color: PosColors.of(context).textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
