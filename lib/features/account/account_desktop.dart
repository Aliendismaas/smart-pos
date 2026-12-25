part of 'account_page.dart';

/// The online account on a computer. Signed out: one card with what the
/// account gives on the left and the form on the right. Signed in: the
/// status across the top, the phones and computers on the right.
class _DesktopAccount extends StatelessWidget {
  final _AccountPageState page;

  const _DesktopAccount(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final body = AnimatedSwitcher(
      duration: Motion.of(context, Motion.medium),
      child: SyncService.isConnected
          ? _DesktopSignedIn(key: const ValueKey('in'), page: page)
          : _DesktopSignIn(key: const ValueKey('form'), page: page),
    );
    return Scaffold(
      backgroundColor: colors.panel,
      // Without the frame (during set-up) it needs its own way back.
      body: DesktopScope.of(context)
          ? body
          : SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                    child: OutlinedButton.icon(
                      key: const ValueKey('account-back'),
                      onPressed: page._back,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.textPrimary,
                        side: BorderSide(color: colors.border),
                        minimumSize: const Size(0, 42),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(AppIcons.back, size: 20),
                      label: Text(tr('Back')),
                    ),
                  ),
                  Expanded(child: body),
                ],
              ),
            ),
    );
  }
}

class _DesktopSignIn extends StatelessWidget {
  final _AccountPageState page;

  const _DesktopSignIn({super.key, required this.page});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final creating = p._mode == _Mode.create;
    final gradient = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppTheme.primaryColor,
            Color.lerp(AppTheme.primaryColor, Colors.black, 0.28)!,
          ],
        ),
      ),
    );
    final intro = Padding(
      padding: const EdgeInsets.fromLTRB(32, 36, 32, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.cloud_done_outlined,
                color: Colors.white, size: 30),
          ),
          const SizedBox(height: 24),
          Text(
            tr('Keep your shop safe online'),
            style: const TextStyle(
                color: Colors.white,
                fontSize: 26,
                height: 1.2,
                fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Text(
            tr('Back up sales, stock and customers, and use the same '
                'shop on more phones.'),
            style: TextStyle(
                color: Colors.white.withValues(alpha: 0.88),
                fontSize: 15,
                height: 1.45),
          ),
          const SizedBox(height: 28),
          for (final (icon, text) in [
            (Icons.backup_outlined, tr('Sales, stock and customers kept online')),
            (Icons.devices_rounded, tr('The same shop on phones and computers')),
            (Icons.restore_rounded,
                tr('Sign in on a new device and everything comes back')),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: Colors.white, size: 18),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(text,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );

    final form = Padding(
      padding: const EdgeInsets.fromLTRB(32, 32, 32, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            creating ? tr('Create your online account') : tr('Sign in to your account'),
            key: const ValueKey('account-title'),
            style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary),
          ),
          const SizedBox(height: 6),
          Text(
            creating
                ? tr('It takes a minute. Your shop stays on this computer too.')
                : tr('Use the email or phone and password of your account.'),
            style: TextStyle(fontSize: 14, color: colors.textSecondary),
          ),
          const SizedBox(height: 20),
          ...p._fields(colors),
          const SizedBox(height: 20),
          p._submitButton(),
        ],
      ),
    );

    return SingleChildScrollView(
      key: const ValueKey('account-page'),
      primary: false,
      padding: const EdgeInsets.fromLTRB(28, 32, 28, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: Material(
            color: colors.card,
            borderRadius: BorderRadius.circular(22),
            clipBehavior: Clip.antiAlias,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: colors.border),
              ),
              child: LayoutBuilder(builder: (context, box) {
                if (box.maxWidth < 820) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Stack(children: [Positioned.fill(child: gradient), intro]),
                      form,
                    ],
                  );
                }
                // The colour runs the full height of the card, however
                // tall the form is.
                final width = box.maxWidth >= 1000 ? 420.0 : 360.0;
                return Stack(
                  children: [
                    Positioned(
                        left: 0, top: 0, bottom: 0, width: width,
                        child: gradient),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: width, child: intro),
                        Expanded(child: form),
                      ],
                    ),
                  ],
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

class _DesktopSignedIn extends StatelessWidget {
  final _AccountPageState page;

  const _DesktopSignedIn({super.key, required this.page});

  static String _server(String url) {
    final uri = Uri.tryParse(url);
    return uri == null || uri.authority.isEmpty ? url : uri.authority;
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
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
        final header = DesktopPageHeader(
          icon: Icons.cloud_done_outlined,
          title: tr('Online account'),
          actions: [
            BarAction(
              key: const ValueKey('account-sign-out'),
              icon: Icons.logout_rounded,
              label: tr('Sign out'),
              onTap: busy ? null : p._signOut,
            ),
          ],
          primary: BarAction(
            key: const ValueKey('account-sync'),
            icon: AppIcons.sync,
            label: busy ? tr('Syncing…') : tr('Sync now'),
            onTap: busy ? null : p._syncNow,
          ),
        );
        final business = SectionCard(
          key: const ValueKey('account-business'),
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Row(
            children: [
              SyncService.userPhoto != null
                  ? AccountPhoto(
                      name: SyncService.userName, size: 52, circle: true)
                  : IconChip(
                      icon: Icons.storefront_outlined,
                      size: 52,
                      color: colors.accent,
                      background: colors.accentSoft,
                    ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(SyncService.businessName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary)),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (SyncService.userName.isNotEmpty)
                          SyncService.userName,
                        SyncService.userEmail,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: busy ? colors.accentSoft : colors.successSoft,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(busy ? Icons.sync_rounded : Icons.cloud_done_outlined,
                        size: 16,
                        color: busy ? colors.accent : colors.success),
                    const SizedBox(width: 6),
                    Text(busy ? tr('Syncing') : tr('Sync is on'),
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: busy ? colors.accent : colors.success)),
                  ],
                ),
              ),
            ],
          ),
        );
        final totals = TotalGrid(children: [
          TotalCard(
            key: const ValueKey('account-last-synced'),
            icon: Icons.history_rounded,
            title: tr('Last synced'),
            value: _SignedIn._ago(SyncService.lastSynced),
            color: colors.accent,
          ),
          TotalCard(
            key: const ValueKey('account-pending'),
            icon: Icons.outbox_outlined,
            title: tr('Waiting to send'),
            value: pending == 0 ? tr('Nothing') : '$pending',
            color: pending == 0 ? colors.success : colors.warning,
          ),
          TotalCard(
            key: const ValueKey('account-server'),
            icon: Icons.dns_outlined,
            title: tr('Server'),
            value: _server(SyncService.serverUrl),
            color: colors.textSecondary,
          ),
        ]);
        final left = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            business,
            const SizedBox(height: 16),
            totals,
            Reveal(
              visible: p._syncMessage != null,
              child: Padding(
                padding: const EdgeInsets.only(top: 16),
                child: _Note(
                  text: p._syncMessage ?? '',
                  icon: Icons.info_outline_rounded,
                  color: colors.accent,
                  background: colors.accentSoft,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              tr('Changes sync by themselves a few seconds after you make '
                  'them, and when the app opens. Photos of expense receipts '
                  'stay on the phone that took them.'),
              style: TextStyle(
                  fontSize: 13, height: 1.4, color: colors.textSecondary),
            ),
          ],
        );
        final right = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PhonesSection(),
            SectionTitle(tr('Danger zone')),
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
        return SingleChildScrollView(
          key: const ValueKey('account-page'),
          primary: false,
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              const SizedBox(height: 20),
              LayoutBuilder(builder: (context, box) {
                if (box.maxWidth < 940) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [left, right],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: left),
                    const SizedBox(width: 24),
                    SizedBox(
                        width: box.maxWidth >= 1200 ? 400 : 360,
                        // Its first title adds its own space on top.
                        child: Transform.translate(
                            offset: const Offset(0, -20), child: right)),
                  ],
                );
              }),
            ],
          ),
        );
      },
    );
  }
}
