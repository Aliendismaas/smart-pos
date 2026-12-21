import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../subscription/subscription.dart';
import '../../../subscription/subscription_banner.dart';

/// The shop's subscription, with a button while there is something to pay.
class PlanCard extends StatelessWidget {
  const PlanCard({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return ValueListenableBuilder<Subscription?>(
      valueListenable: SubscriptionStore.current,
      builder: (context, sub, _) {
        final status = sub?.statusAt(SubscriptionStore.now);
        final bad =
            status != null && !status.canSell || status == SubStatus.grace;
        final pays = bad ||
            status == SubStatus.trial ||
            (sub?.needsAttentionAt(SubscriptionStore.now) ?? false);

        // "Free trial · 23 days left": what it is, then what is left.
        final summary = subscriptionSummary(sub);
        final cut = summary.indexOf(' · ');
        final title = cut < 0 ? tr('Subscription') : summary.substring(0, cut);
        final detail = cut < 0 ? summary : summary.substring(cut + 3);

        return Padding(
          padding: const EdgeInsets.only(top: AppSpacing.md),
          child: SectionCard(
            key: const ValueKey('subscription-tile'),
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
            onTap: () => context.push('/subscription'),
            child: Row(
              children: [
                IconChip(
                  icon: AppIcons.plan,
                  color: bad ? colors.danger : colors.warning,
                  background: bad ? colors.dangerSoft : colors.warningSoft,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        detail,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: bad ? colors.danger : colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (pays)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: AppTheme.coralColor,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: Text(
                      tr('Pay now'),
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  )
                else
                  Icon(AppIcons.forward, size: 18, color: colors.textMuted),
              ],
            ),
          ),
        );
      },
    );
  }
}
