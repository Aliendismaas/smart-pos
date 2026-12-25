part of 'subscription_page.dart';

/// The subscription on a computer: days left and the price on the left,
/// how to pay and past payments on the right.
class _DesktopSubscription extends StatelessWidget {
  final _SubscriptionPageState page;

  const _DesktopSubscription(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    return Scaffold(
      backgroundColor: colors.panel,
      body: ValueListenableBuilder<Subscription?>(
        valueListenable: SubscriptionStore.current,
        builder: (context, sub, _) {
          final header = DesktopPageHeader(
            icon: Icons.workspace_premium_outlined,
            title: tr('Subscription'),
            actions: [
              if (sub != null && sub.phone.isNotEmpty)
                BarAction(
                  key: const ValueKey('subscription-call'),
                  icon: Icons.call_outlined,
                  label: tr('Call us'),
                  onTap: () =>
                      p._open(Uri(scheme: 'tel', path: sub.phone)),
                ),
              if (SyncService.isConnected)
                BarAction(
                  key: const ValueKey('subscription-check'),
                  icon: Icons.refresh_rounded,
                  label: p._checking ? tr('Checking…') : tr('Check now'),
                  onTap: p._checking ? null : () => p._check(),
                ),
            ],
            primary: sub != null && sub.whatsapp.isNotEmpty
                ? BarAction(
                    key: const ValueKey('subscription-whatsapp'),
                    icon: Icons.chat_outlined,
                    label: tr('Tell us you paid'),
                    onTap: () => p._whatsapp(sub),
                  )
                : null,
          );
          return SingleChildScrollView(
            key: const ValueKey('subscription-page'),
            primary: false,
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                const SizedBox(height: 20),
                if (sub == null)
                  _nothing(context, colors)
                else
                  _plan(context, colors, sub),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _nothing(BuildContext context, PosColors colors) {
    final p = page;
    return SectionCard(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
      child: Column(
        children: [
          EmptyState(
            icon: Icons.workspace_premium_outlined,
            title: p._checking
                ? tr('Checking…')
                : tr('No subscription details yet'),
            message: SyncService.isConnected
                ? (p._message ?? tr('Connect to the internet and check again.'))
                : tr('Sign in to your online account to see your plan.'),
          ),
          if (!SyncService.isConnected) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => context.push('/account'),
              style: FilledButton.styleFrom(
                backgroundColor: colors.accent,
                minimumSize: const Size(0, 46),
                padding: const EdgeInsets.symmetric(horizontal: 22),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.login_rounded, size: 20),
              label: Text(tr('Sign in')),
            ),
          ],
        ],
      ),
    );
  }

  Widget _plan(BuildContext context, PosColors colors, Subscription sub) {
    final p = page;
    final now = SubscriptionStore.now;
    final status = sub.statusAt(now);
    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StatusCard(sub: sub, status: status, now: now),
        const SizedBox(height: 20),
        _SubCard(
          key: const ValueKey('subscription-price'),
          title: tr('Price'),
          child: p._prices(sub),
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded,
                size: 18, color: colors.textSecondary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(p._checkedText(),
                  key: const ValueKey('subscription-checked'),
                  style: TextStyle(
                      fontSize: 13, height: 1.4, color: colors.textSecondary)),
            ),
          ],
        ),
      ],
    );
    final right = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SubCard(
          key: const ValueKey('subscription-how'),
          title: tr('How to pay'),
          child: _HowToPay(sub: sub),
        ),
        if (sub.payments.isNotEmpty) ...[
          const SizedBox(height: 20),
          _SubCard(
            key: const ValueKey('subscription-payments'),
            title: tr('Payments'),
            child: MenuGroup(children: [
              for (final pay in sub.payments)
                _PaymentRow(payment: pay, currency: sub.currency),
            ]),
          ),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...p._notices(colors, status),
        LayoutBuilder(builder: (context, box) {
          if (box.maxWidth < 900) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [left, const SizedBox(height: 20), right],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                  width: box.maxWidth >= 1200 ? 440 : 380, child: left),
              const SizedBox(width: 20),
              Expanded(child: right),
            ],
          );
        }),
      ],
    );
  }
}

/// A title over a part that brings its own card.
class _SubCard extends StatelessWidget {
  final String title;
  final Widget child;

  const _SubCard({super.key, required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Text(title,
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary)),
        ),
        child,
      ],
    );
  }
}
