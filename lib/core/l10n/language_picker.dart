import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/pos_colors.dart';
import '../widgets/ui/app_ui.dart';
import 'l10n.dart';

/// Always written in both languages, so it can be found whichever one is
/// on.
const _title = 'Language · Lugha';

/// "Language · Lugha" row for a settings list; opens a picker.
class LanguageTile extends StatelessWidget {
  const LanguageTile({super.key});

  Future<void> _pick(BuildContext context) async {
    final picked = await showAppPickerSheet<AppLanguage>(
      context: context,
      title: _title,
      selected: L10n.current,
      options: [
        for (final l in AppLanguage.values)
          PickerOption(l, l.name_, icon: Icons.translate_rounded),
      ],
    );
    if (picked != null) await L10n.set(picked);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppLanguage>(
      valueListenable: L10n.language,
      builder: (context, language, _) => MenuTile(
        key: const ValueKey('language-tile'),
        icon: Icons.translate_rounded,
        title: _title,
        value: language.name_,
        onTap: () => _pick(context),
      ),
    );
  }
}

/// English | Kiswahili toggle for the welcome screen.
class LanguageSwitch extends StatelessWidget {
  const LanguageSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return ValueListenableBuilder<AppLanguage>(
      valueListenable: L10n.language,
      // Shrinks rather than overflows on small screens with large text.
      builder: (context, current, _) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(AppRadius.pill),
            border: Border.all(color: colors.divider),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final l in AppLanguage.values)
                Semantics(
                  button: true,
                  selected: l == current,
                  child: GestureDetector(
                    key: ValueKey('language-${l.code}'),
                    onTap: () => L10n.set(l),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: l == current
                            ? AppTheme.primaryColor
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      child: Text(
                        l.name_,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: l == current
                              ? Colors.white
                              : colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
