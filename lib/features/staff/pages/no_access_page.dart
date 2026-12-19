import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/pos_colors.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../staff.dart';
import '../../../core/l10n/l10n.dart';

/// Shown instead of a screen the signed-in person may not open.
/// Route: /no-access.
class NoAccessPage extends StatelessWidget {
  const NoAccessPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final me = StaffSession.instance.current;
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                EmptyState(
                  icon: Icons.lock_person_outlined,
                  title: tr('Ask the owner or a manager'),
                  message: me == null
                      ? tr('This screen needs another person to sign in.')
                      : tr('{name} is signed in as {label}, which '
                          "can't open this screen.", {'name': me.name, 'label': me.role.label}),
                ),
                const SizedBox(height: 16),
                AppButton(
                  label: tr('Back'),
                  icon: Icons.arrow_back_rounded,
                  onPressed: () =>
                      context.canPop() ? context.pop() : context.go('/home'),
                ),
                const SizedBox(height: 10),
                AppButton(
                  label: tr('Switch person'),
                  icon: Icons.switch_account_outlined,
                  style: AppButtonStyle.secondary,
                  onPressed: StaffSession.instance.lock,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
