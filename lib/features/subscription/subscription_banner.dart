import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/ui/app_ui.dart';
import 'subscription.dart';
import 'subscription_page.dart';

/// A reminder on Home in the last days of the trial or the paid time, and
/// after it ends. Taps open Manage › Subscription. Hidden otherwise.
class SubscriptionBanner extends StatelessWidget {
  const SubscriptionBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Subscription?>(
      valueListenable: SubscriptionStore.current,
      builder: (context, sub, _) {
        if (sub == null) return const SizedBox.shrink();
        final now = SubscriptionStore.now;
        if (!sub.needsAttentionAt(now)) return const SizedBox.shrink();
        final status = sub.statusAt(now);
        final days = sub.daysLeftAt(now);
        final (title, text) = switch (status) {
          SubStatus.trial => (
              trn(days, 'Free trial: {n} day left',
                  'Free trial: {n} days left'),
              tr('Pay to keep selling after the trial.'),
            ),
          SubStatus.expiring => (
              trn(days, 'Subscription: {n} day left',
                  'Subscription: {n} days left'),
              tr('Pay early so selling never stops.'),
            ),
          SubStatus.grace => (
              tr('Subscription time is up'),
              trn(
                  sub.graceDaysLeftAt(now),
                  'You can still sell for {n} more day. Pay now.',
                  'You can still sell for {n} more days. Pay now.'),
            ),
          SubStatus.expired => (
              tr('Selling is paused'),
              tr('Pay the subscription to start selling again.'),
            ),
          SubStatus.suspended => (
              tr('Account suspended'),
              tr('Contact us to turn selling back on.'),
            ),
          SubStatus.active => ('', ''),
        };
        final (from, to) = subStatusColors(status);
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FadeSlideIn(
            child: Material(
              key: const ValueKey('subscription-banner'),
              borderRadius: BorderRadius.circular(AppRadius.tile),
              clipBehavior: Clip.antiAlias,
              child: Ink(
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [from, to]),
                ),
                child: InkWell(
                  onTap: () => context.push('/subscription'),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                    child: Row(
                      children: [
                        Icon(
                          status.canSell
                              ? Icons.workspace_premium_rounded
                              : Icons.lock_clock_outlined,
                          color: Colors.white,
                          size: 26,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                text,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.3,
                                  color: Colors.white.withValues(alpha: 0.9),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded,
                            color: Colors.white),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// "Free trial · 23 days left", "Paid until 17 Mar 2027", "Ended"... for
/// the Manage row.
String subscriptionSummary(Subscription? sub) {
  if (sub == null) return tr('See your plan and how to pay');
  final now = SubscriptionStore.now;
  final status = sub.statusAt(now);
  final days = sub.daysLeftAt(now);
  return switch (status) {
    SubStatus.trial =>
      trn(days, 'Free trial · {n} day left', 'Free trial · {n} days left'),
    SubStatus.active ||
    SubStatus.expiring =>
      trn(days, 'Active · {n} day left', 'Active · {n} days left'),
    SubStatus.grace => tr('Time is up · pay to keep selling'),
    SubStatus.expired => tr('Ended · selling is paused'),
    SubStatus.suspended => tr('Suspended'),
  };
}
