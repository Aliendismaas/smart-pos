import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/l10n/l10n.dart';
import '../../core/services/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/utils/money.dart';
import '../../core/utils/on_web.dart';
import '../../core/utils/whatsapp.dart';
import '../../core/widgets/ui/app_ui.dart';
import 'subscription.dart';
import '../desktop/desktop_frame.dart';
import '../desktop/widgets/page_header.dart';

part 'subscription_desktop.dart';

/// The shop's plan: days left, price, how to pay and past payments.
/// Route: /subscription (`?blocked=1` when a sale was stopped because the
/// subscription has ended).
class SubscriptionPage extends StatefulWidget implements DesktopLayout {
  final bool blocked;

  const SubscriptionPage({super.key, this.blocked = false});

  /// Opens WhatsApp / the dialer. Tests replace it.
  @visibleForTesting
  static Future<bool> Function(Uri uri) openLink =
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

  @override
  State<SubscriptionPage> createState() => _SubscriptionPageState();
}

class _SubscriptionPageState extends State<SubscriptionPage> {
  bool _checking = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    // Fresh numbers when the page opens (quietly; offline is fine).
    if (SyncService.isConnected) _check(quiet: true);
  }

  Future<void> _check({bool quiet = false}) async {
    if (_checking) return;
    setState(() => _checking = true);
    final result = await SyncService.refreshSubscription();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _message = quiet && result.success ? null : result.message;
    });
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopSubscription(this);
    final colors = PosColors.of(context);
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 16, 8),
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
                      tr('Subscription'),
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
              child: ValueListenableBuilder<Subscription?>(
                valueListenable: SubscriptionStore.current,
                builder: (context, sub, _) => RefreshIndicator(
                  onRefresh: () => _check(),
                  child: sub == null ? _nothingYet(colors) : _body(colors, sub),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _nothingYet(PosColors colors) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
        children: [
          EmptyState(
            icon: Icons.workspace_premium_outlined,
            title:
                _checking ? tr('Checking…') : tr('No subscription details yet'),
            message: SyncService.isConnected
                ? (_message ?? tr('Connect to the internet and check again.'))
                : tr('Sign in to your online account to see your plan.'),
          ),
          const SizedBox(height: 16),
          if (SyncService.isConnected)
            AppButton(
              label: tr('Check now'),
              icon: Icons.refresh_rounded,
              style: AppButtonStyle.tonal,
              onPressed: _checking ? null : () => _check(),
            )
          else
            AppButton(
              label: tr('Sign in'),
              icon: Icons.login_rounded,
              onPressed: () => context.go('/connect'),
            ),
        ],
      );

  Widget _body(PosColors colors, Subscription sub) {
    final now = SubscriptionStore.now;
    final status = sub.statusAt(now);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        ..._notices(colors, status),
        _StatusCard(sub: sub, status: status, now: now),
        SectionTitle(tr('Price')),
        _prices(sub),
        SectionTitle(tr('How to pay')),
        _HowToPay(sub: sub),
        if (sub.whatsapp.isNotEmpty || sub.phone.isNotEmpty) ...[
          if (sub.whatsapp.isNotEmpty) ...[
            const SizedBox(height: 12),
            AppButton(
              key: const ValueKey('subscription-whatsapp'),
              label: tr('Tell us you paid'),
              icon: Icons.chat_outlined,
              onPressed: () => _whatsapp(sub),
            ),
          ],
          if (sub.phone.isNotEmpty) ...[
            const SizedBox(height: 10),
            AppButton(
              label: tr('Call us'),
              icon: Icons.call_outlined,
              style: AppButtonStyle.secondary,
              onPressed: () => _open(Uri(scheme: 'tel', path: sub.phone)),
            ),
          ],
        ],
        const SizedBox(height: 16),
        AppButton(
          key: const ValueKey('subscription-check'),
          label: _checking ? tr('Checking…') : tr('Check now'),
          icon: Icons.refresh_rounded,
          style: AppButtonStyle.tonal,
          onPressed:
              _checking || !SyncService.isConnected ? null : () => _check(),
        ),
        const SizedBox(height: 8),
        Text(
          _checkedText(),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: colors.textSecondary),
        ),
        if (sub.payments.isNotEmpty) ...[
          SectionTitle(tr('Payments')),
          MenuGroup(children: [
            for (final p in sub.payments)
              _PaymentRow(payment: p, currency: sub.currency),
          ]),
        ],
      ],
    );
  }

  /// Selling paused, or the clock set back.
  List<Widget> _notices(PosColors colors, SubStatus status) => [
        if (widget.blocked && !status.canSell) ...[
          _Notice(
            icon: Icons.lock_clock_outlined,
            color: colors.danger,
            background: colors.dangerSoft,
            text: tr('Selling is paused until the subscription is paid. '
                'Your sales, stock and reports are safe and still open.'),
          ),
          const SizedBox(height: 12),
        ],
        if (SubscriptionStore.clockWoundBack) ...[
          _Notice(
            icon: Icons.schedule_rounded,
            color: colors.warning,
            background: colors.warningSoft,
            text: onComputer
                ? tr("This computer's date looks wrong. Set the right date "
                    'and time in the computer settings.')
                : tr("This phone's date looks wrong. Set the right date and "
                    'time in the phone settings.'),
          ),
          const SizedBox(height: 12),
        ],
      ];

  /// One month and twelve, with what a year saves.
  Widget _prices(Subscription sub) => MenuGroup(children: [
        _PriceRow(
          label: tr('1 month'),
          amount: sub.priceMonth,
          currency: sub.currency,
        ),
        _PriceRow(
          label: tr('12 months'),
          amount: sub.priceForYear,
          currency: sub.currency,
          note: sub.priceForYear < sub.priceMonth * 12
              ? tr('Save {amount}', {
                  'amount': _money(
                      sub.priceMonth * 12 - sub.priceForYear, sub.currency)
                })
              : null,
        ),
      ]);

  /// When the plan was last checked, or a message from the check.
  String _checkedText() {
    final checked = SubscriptionStore.checkedAt;
    return _message ??
        (checked == null
            ? tr('After you pay, your new date shows here within minutes.')
            : tr(
                'Last checked {time}. After you pay, your new date '
                'shows here within minutes.',
                {'time': DateFormat('d MMM, HH:mm').format(checked)}));
  }

  Future<void> _whatsapp(Subscription sub) async {
    final text = tr(
        'Hello, I have paid for Trezora. Shop: {shop} ({code}). '
        'Payment reference: ',
        {'shop': SyncService.businessName, 'code': sub.shopCode});
    await _open(
        WhatsApp.link(phone: WhatsApp.number(sub.whatsapp), text: text));
  }

  Future<void> _open(Uri uri) async {
    var ok = false;
    try {
      ok = await SubscriptionPage.openLink(uri);
    } catch (_) {}
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr("Couldn't open {link}", {'link': uri.path}))));
    }
  }
}

String _money(int amount, String currency) => currency == 'TZS'
    ? formatTzs(amount.toDouble())
    : '$currency ${formatAmount(amount.toDouble())}';

String _date(DateTime d) => DateFormat('d MMM yyyy').format(d);

// ------------------------------------------------------------------ parts

class _Notice extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color background;
  final String text;

  const _Notice({
    required this.icon,
    required this.color,
    required this.background,
    required this.text,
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
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: color,
                  fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Colours for each status: the card gradient, and the banner on Home.
(Color, Color) subStatusColors(SubStatus status) => switch (status) {
      SubStatus.trial => (const Color(0xFF4F59D6), AppTheme.primaryDeep),
      SubStatus.active => (const Color(0xFF2FA777), const Color(0xFF1F7A56)),
      SubStatus.expiring => (const Color(0xFFE29A2D), const Color(0xFFC26F12)),
      SubStatus.grace => (const Color(0xFFF2765E), const Color(0xFFD9483B)),
      SubStatus.expired => (const Color(0xFFF0564E), const Color(0xFFB8322C)),
      SubStatus.suspended => (const Color(0xFF6B6E78), const Color(0xFF45474F)),
    };

class _StatusCard extends StatelessWidget {
  final Subscription sub;
  final SubStatus status;
  final DateTime now;

  const _StatusCard(
      {required this.sub, required this.status, required this.now});

  @override
  Widget build(BuildContext context) {
    final days = sub.daysLeftAt(now);
    final (from, to) = subStatusColors(status);
    final headline = switch (status) {
      SubStatus.suspended => tr('Suspended'),
      SubStatus.expired => tr('Ended'),
      SubStatus.grace => tr('Time is up'),
      _ => trn(days, '{n} day left', '{n} days left'),
    };
    final ends = sub.endsAt;
    final line = switch (status) {
      SubStatus.trial when ends != null =>
        tr('Free trial until {date}', {'date': _date(ends)}),
      SubStatus.active ||
      SubStatus.expiring when ends != null =>
        tr('Paid until {date}', {'date': _date(ends)}),
      SubStatus.grace => trn(
          sub.graceDaysLeftAt(now),
          'You can still sell for {n} more day. Pay now to keep selling.',
          'You can still sell for {n} more days. Pay now to keep selling.'),
      SubStatus.expired when ends != null => tr(
          'Ended on {date}. Pay to start selling again.',
          {'date': _date(ends)}),
      SubStatus.suspended => sub.suspendedReason?.isNotEmpty == true
          ? sub.suspendedReason!
          : tr('Contact us to turn selling back on.'),
      _ => '',
    };
    return FadeSlideIn(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.xl),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.card + 2),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [from, to],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    switch (status) {
                      SubStatus.trial ||
                      SubStatus.active ||
                      SubStatus.expiring =>
                        '${sub.plan} · ${status.label}',
                      _ => sub.plan,
                    },
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
                ),
                const Icon(Icons.workspace_premium_rounded,
                    color: Colors.white, size: 22),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              headline,
              key: const ValueKey('subscription-headline'),
              style: const TextStyle(
                fontSize: 34,
                height: 1.15,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            if (line.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                line,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.35,
                  color: Colors.white.withValues(alpha: 0.92),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PriceRow extends StatelessWidget {
  final String label;
  final int amount;
  final String currency;
  final String? note;

  const _PriceRow({
    required this.label,
    required this.amount,
    required this.currency,
    this.note,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary)),
                if (note != null)
                  Text(note!,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: colors.success)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            _money(amount, currency),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _HowToPay extends StatelessWidget {
  final Subscription sub;

  const _HowToPay({required this.sub});

  void _copy(BuildContext context, String text, String what) {
    Clipboard.setData(ClipboardData(text: text));
    Haptics.tap();
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('{what} copied', {'what': what}))));
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget step(int n, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.accentSoft,
                  shape: BoxShape.circle,
                ),
                child: Text('$n',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: colors.accent)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(text,
                    style: TextStyle(
                        fontSize: 14.5,
                        height: 1.4,
                        color: colors.textPrimary)),
              ),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          step(1, tr('Send the money to one of these numbers:')),
          if (sub.payTo.isEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 34, bottom: 10),
              child: Text(
                tr('Payment numbers are coming soon. Contact us for now.'),
                style: TextStyle(fontSize: 14, color: colors.textSecondary),
              ),
            ),
          for (final p in sub.payTo)
            Padding(
              padding: const EdgeInsets.only(left: 34, bottom: 10),
              child: Material(
                color: colors.stepperBg,
                borderRadius: BorderRadius.circular(AppRadius.tile),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.tile),
                  onTap: () => _copy(context, p.number, p.network),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p.network,
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      color: colors.textSecondary)),
                              Text(p.number,
                                  style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.5,
                                      color: colors.textPrimary)),
                              if (p.name.isNotEmpty)
                                Text(p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        color: colors.textSecondary)),
                            ],
                          ),
                        ),
                        Icon(Icons.copy_rounded,
                            size: 20, color: colors.textSecondary),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          step(2, tr('Use your shop code as the reference:')),
          Padding(
            padding: const EdgeInsets.only(left: 34, bottom: 10),
            child: Material(
              color: colors.accentSoft,
              borderRadius: BorderRadius.circular(AppRadius.tile),
              child: InkWell(
                key: const ValueKey('subscription-code'),
                borderRadius: BorderRadius.circular(AppRadius.tile),
                onTap: () => _copy(context, sub.shopCode, tr('Shop code')),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          sub.shopCode,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1,
                            color: colors.accent,
                          ),
                        ),
                      ),
                      Icon(Icons.copy_rounded, size: 20, color: colors.accent),
                    ],
                  ),
                ),
              ),
            ),
          ),
          step(
              3,
              tr('Tell us you paid. We add your months and the app '
                  'updates by itself.')),
          if (sub.payNote.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 34),
              child: Text(sub.payNote,
                  style: TextStyle(
                      fontSize: 13.5,
                      height: 1.4,
                      color: colors.textSecondary)),
            ),
        ],
      ),
    );
  }
}

class _PaymentRow extends StatelessWidget {
  final SubPayment payment;
  final String currency;

  const _PaymentRow({required this.payment, required this.currency});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = payment;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          IconChip(
            icon: Icons.check_rounded,
            color: colors.success,
            background: colors.successSoft,
            size: 38,
            iconSize: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trn(p.months, '{n} month', '{n} months'),
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary),
                ),
                Text(
                  [
                    _date(p.paidOn),
                    paymentLabel(p.method),
                    if (p.reference?.isNotEmpty == true) p.reference!,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: colors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _money(p.amount, currency),
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary),
          ),
        ],
      ),
    );
  }
}
