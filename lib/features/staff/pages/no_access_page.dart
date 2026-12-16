import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/pos_colors.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../staff.dart';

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
                  title: 'Ask the owner or a manager',
                  message: me == null
                      ? 'This screen needs another person to sign in.'
                      : '${me.name} is signed in as ${me.role.label}, which '
                          "can't open this screen.",
                ),
                const SizedBox(height: 16),
                AppButton(
                  label: 'Back',
                  icon: Icons.arrow_back_rounded,
                  onPressed: () =>
                      context.canPop() ? context.pop() : context.go('/home'),
                ),
                const SizedBox(height: 10),
                AppButton(
                  label: 'Switch person',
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
