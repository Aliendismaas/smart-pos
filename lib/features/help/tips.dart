import 'package:flutter/material.dart';
import 'package:hive/hive.dart';

import '../../core/data/hive_database.dart';
import '../../core/l10n/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_ui.dart';

/// A short hint shown once at the top of a screen.
enum Tip {
  cart,
  sales,
  customers,
  inventory,
  endOfDay;

  String get title => switch (this) {
        cart => tr('Check the cart, then collect'),
        sales => tr('Every sale is kept here'),
        customers => tr('Know who owes you'),
        inventory => tr('Keep stock right'),
        endOfDay => tr('Close each day'),
      };

  String get text => switch (this) {
        cart => tr('Tap a quantity to type it. Choose how the customer pays '
            'at the bottom. Hold puts the sale aside for later.'),
        sales => tr('Tap a sale to send the receipt, print it again or take '
            'items back.'),
        customers => tr('Choose a customer in the cart and sell on Pay '
            'later. When they pay, open them here and record it.'),
        inventory => tr('Use Receive stock when a delivery comes. Sales take '
            'stock off by themselves.'),
        endOfDay => tr('Count the money in the drawer. The app shows if it '
            'is short or over.'),
      };
}

/// Which tips this phone still has to show. New shops start with all of
/// them; shops that were here before tips existed see none until they ask
/// for them in Help.
abstract final class Tips {
  static const settingsKey = 'tips_left';

  /// Goes up whenever a tip is closed or brought back.
  static final ValueNotifier<int> changes = ValueNotifier(0);

  static Box? get _box => HiveDatabase.isOpen(HiveDatabase.settingsBoxName)
      ? HiveDatabase.settingsBox
      : null;

  static Set<String> get _left {
    final raw = _box?.get(settingsKey);
    return {if (raw is List) ...raw.whereType<String>()};
  }

  static bool shows(Tip tip) => _left.contains(tip.name);

  static Future<void> _save(Set<String> left) async {
    await _box?.put(settingsKey, left.toList());
    changes.value++;
  }

  /// Shows every tip (again).
  static Future<void> start() =>
      _save({for (final tip in Tip.values) tip.name});

  static Future<void> close(Tip tip) => _save(_left..remove(tip.name));
}

/// Shows [tip] until it is closed; takes no room after that.
class TipCard extends StatelessWidget {
  final Tip tip;
  final EdgeInsetsGeometry padding;

  const TipCard(this.tip,
      {super.key, this.padding = const EdgeInsets.only(bottom: AppSpacing.md)});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return ListenableBuilder(
      listenable: Tips.changes,
      builder: (context, _) => Reveal(
        visible: Tips.shows(tip),
        child: Padding(
          padding: padding,
          child: SectionCard(
            key: ValueKey('tip-${tip.name}'),
            color: colors.accentSoft,
            side: BorderSide(color: colors.accent.withValues(alpha: 0.25)),
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lightbulb_outline_rounded,
                    size: 22, color: colors.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tip.title,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        tip.text,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.35,
                          color: colors.textPrimary,
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          key: ValueKey('tip-close-${tip.name}'),
                          onPressed: () => Tips.close(tip),
                          child: Text(tr('Got it')),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
