part of 'about_page.dart';

/// About on a computer: the app across the top, its details on the left
/// and where the records are kept on the right.
class _DesktopAbout extends StatelessWidget {
  final _AboutPageState page;

  const _DesktopAbout(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final code = SubscriptionStore.current.value?.shopCode ?? '';

    final banner = Container(
      key: const ValueKey('about-banner'),
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppTheme.primaryColor,
            Color.lerp(AppTheme.primaryColor, Colors.black, 0.3)!,
          ],
        ),
      ),
      child: Row(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                  color: Colors.white.withValues(alpha: 0.35), width: 3),
            ),
            child: p._logo(92),
          ),
          const SizedBox(width: 24),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(AppInfo.name,
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 30,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(tr('Sell, count your stock and know your profit'),
                    style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.88),
                        fontSize: 16)),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _BannerPill(
                        icon: Icons.desktop_windows_outlined,
                        label: onWeb
                            ? tr('Trezora on the web')
                            : tr('Trezora for computer')),
                    if (p._version.isNotEmpty)
                      _BannerPill(
                          icon: AppIcons.info,
                          label: tr('Version {version}',
                              {'version': p._version})),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final details = SectionCard(
      key: const ValueKey('about-details'),
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AboutTitle(tr('Details')),
          const SizedBox(height: 8),
          if (p._version.isNotEmpty)
            _FactRow(
              key: const ValueKey('about-version'),
              icon: AppIcons.info,
              label: tr('Version'),
              value: p._version,
            ),
          if (code.isNotEmpty)
            _FactRow(
              key: const ValueKey('about-code'),
              icon: Icons.tag_rounded,
              label: tr('Shop code'),
              value: code,
              trailing: IconButton(
                key: const ValueKey('about-copy'),
                tooltip: tr('Copy'),
                onPressed: () => p._copyCode(code),
                icon: Icon(AppIcons.copy,
                    size: 18, color: colors.textSecondary),
              ),
            ),
          _FactRow(
            key: const ValueKey('about-help'),
            icon: Icons.help_outline_rounded,
            label: tr('Help & support'),
            onTap: () => context.go('/help'),
          ),
          _FactRow(
            key: const ValueKey('about-licences'),
            icon: Icons.description_outlined,
            label: tr('Open-source licences'),
            note: tr('Free software this app is built with'),
            onTap: p._licences,
            last: true,
          ),
        ],
      ),
    );

    final connected = SyncService.isConnected;
    final records = SectionCard(
      key: const ValueKey('about-records'),
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AboutTitle(tr('Where your records are')),
          const SizedBox(height: 10),
          Text(
            tr('Your sales, products and customers are kept on this '
                'computer. With an online account they are also kept on the '
                'Trezora server, so your phones and other computers can show '
                'them and nothing is lost with this one.'),
            style: TextStyle(
                fontSize: 14.5, height: 1.45, color: colors.textSecondary),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: connected ? colors.successSoft : colors.stepperBg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Icon(
                    connected
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_off_outlined,
                    color:
                        connected ? colors.success : colors.textSecondary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    connected
                        ? tr('Signed in as {userEmail}',
                            {'userEmail': SyncService.userEmail})
                        : tr('Not signed in to an online account'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  key: const ValueKey('about-account'),
                  onPressed: () => context.push('/account'),
                  child: Text(connected ? tr('Manage') : tr('Sign in')),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: colors.panel,
      body: SingleChildScrollView(
        key: const ValueKey('about-page'),
        primary: false,
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DesktopPageHeader(
              icon: AppIcons.info,
              title: tr('About'),
            ),
            const SizedBox(height: 20),
            banner,
            const SizedBox(height: 20),
            LayoutBuilder(builder: (context, box) {
              if (box.maxWidth < 860) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [details, const SizedBox(height: 20), records],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: details),
                  const SizedBox(width: 20),
                  Expanded(child: records),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _AboutTitle extends StatelessWidget {
  final String text;

  const _AboutTitle(this.text);

  @override
  Widget build(BuildContext context) => Text(text,
      style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: PosColors.of(context).textPrimary));
}

class _BannerPill extends StatelessWidget {
  final IconData icon;
  final String label;

  const _BannerPill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: Colors.white),
            const SizedBox(width: 6),
            Text(label,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ],
        ),
      );
}

/// One line of the details: icon, label, value or a way on.
class _FactRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? value;
  final String? note;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool last;

  const _FactRow({
    super.key,
    required this.icon,
    required this.label,
    this.value,
    this.note,
    this.trailing,
    this.onTap,
    this.last = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
        decoration: BoxDecoration(
          border: last
              ? null
              : Border(bottom: BorderSide(color: colors.divider)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            IconChip(icon: icon),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label,
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary)),
                  if (note != null)
                    Text(note!,
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary)),
                ],
              ),
            ),
            if (value != null)
              Text(value!,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary)),
            if (trailing != null) ...[const SizedBox(width: 4), trailing!],
            if (onTap != null)
              Icon(Icons.chevron_right_rounded, color: colors.textMuted),
          ],
        ),
      ),
    );
  }
}
