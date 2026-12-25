import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/pos_colors.dart';
import 'controls.dart';
import 'motion.dart';
import 'surfaces.dart';
import '../../../core/l10n/l10n.dart';

/// Opens a floating rounded sheet with a drag handle, a title and a close
/// button. [builder] builds the content below the title; long content
/// should scroll itself (the sheet is limited to 90% of the screen).
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required String title,
  required WidgetBuilder builder,
  String? subtitle,
}) {
  if (AppSheets.asWindow(context)) {
    return showDialog<T>(
      context: context,
      useRootNavigator: true,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSheets.windowWidth),
          child: AppSheetFrame(
            title: title,
            subtitle: subtitle,
            window: true,
            child: Builder(builder: builder),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // Above the bottom bar when opened from a tab.
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    sheetAnimationStyle: Motion.sheet,
    builder: (sheetContext) => AppSheetFrame(
      title: title,
      subtitle: subtitle,
      child: Builder(builder: builder),
    ),
  );
}

/// Where sheets open.
abstract final class AppSheets {
  /// True where a sheet should be a window in the middle instead (a
  /// computer); the computer's frame sets this.
  static bool Function(BuildContext context) asWindow = _never;

  static const windowWidth = 520.0;

  static bool _never(BuildContext context) => false;
}

/// The floating card used by [showAppSheet]; usable directly for custom
/// sheets.
class AppSheetFrame extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget child;

  const AppSheetFrame({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.window = false,
  });

  /// A window in the middle of a computer screen: no drag handle and no
  /// room kept for a phone's keyboard.
  final bool window;

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final media = MediaQuery.of(context);
    return Padding(
      padding: window
          ? EdgeInsets.zero
          : EdgeInsets.fromLTRB(10, 0, 10,
              10 + media.viewInsets.bottom + media.viewPadding.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: media.size.height * 0.9),
        child: Material(
          color: colors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.sheet),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (window)
                const SizedBox(height: 14)
              else
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(top: 10, bottom: 6),
                  decoration: BoxDecoration(
                    color: colors.textMuted.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 6, 14, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                              color: colors.textPrimary,
                            ),
                          ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              subtitle!,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.4,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const SheetCloseButton(),
                  ],
                ),
              ),
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// Grey circle with an ×, closing the current sheet or dialog.
class SheetCloseButton extends StatelessWidget {
  const SheetCloseButton({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Tooltip(
      message: tr('Close'),
      child: Material(
        color: colors.stepperBg,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).maybePop(),
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(Icons.close_rounded,
                size: 20, color: colors.textSecondary),
          ),
        ),
      ),
    );
  }
}

class PickerOption<T> {
  final T value;
  final String label;
  final IconData? icon;

  /// Short grey tag on the right, e.g. a unit symbol ("kg").
  final String? tag;

  const PickerOption(this.value, this.label, {this.icon, this.tag});
}

/// Searchable list of options in a sheet; returns the chosen value, or null
/// when closed. When [actionLabel] is set a tonal button is shown at the
/// bottom and the sheet returns null after calling [onAction].
Future<T?> showAppPickerSheet<T>({
  required BuildContext context,
  required String title,
  required List<PickerOption<T>> options,
  T? selected,
  String? searchHint,
  String? actionLabel,
  IconData actionIcon = Icons.add_rounded,
  VoidCallback? onAction,
}) {
  return showAppSheet<T>(
    context: context,
    title: title,
    builder: (_) => _PickerBody<T>(
      options: options,
      selected: selected,
      searchHint: searchHint ?? tr('Search'),
      actionLabel: actionLabel,
      actionIcon: actionIcon,
      onAction: onAction,
    ),
  );
}

class _PickerBody<T> extends StatefulWidget {
  final List<PickerOption<T>> options;
  final T? selected;
  final String searchHint;
  final String? actionLabel;
  final IconData actionIcon;
  final VoidCallback? onAction;

  const _PickerBody({
    required this.options,
    required this.selected,
    required this.searchHint,
    required this.actionLabel,
    required this.actionIcon,
    required this.onAction,
  });

  @override
  State<_PickerBody<T>> createState() => _PickerBodyState<T>();
}

class _PickerBodyState<T> extends State<_PickerBody<T>> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final visible = q.isEmpty
        ? widget.options
        : widget.options
            .where((o) => o.label.toLowerCase().contains(q))
            .toList();
    final colors = PosColors.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.options.length > 6)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: AppSearchField(
              hint: widget.searchHint,
              onCard: true,
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
        Flexible(
          child: visible.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    tr('Nothing matches "{query}"', {'query': _query}),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.textSecondary),
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                  itemCount: visible.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, i) => _PickerRow<T>(
                    option: visible[i],
                    selected: visible[i].value == widget.selected,
                  ),
                ),
        ),
        if (widget.actionLabel != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: AppButton(
              label: widget.actionLabel!,
              icon: widget.actionIcon,
              style: AppButtonStyle.tonal,
              onPressed: () {
                Navigator.of(context).pop();
                widget.onAction?.call();
              },
            ),
          ),
      ],
    );
  }
}

class _PickerRow<T> extends StatelessWidget {
  final PickerOption<T> option;
  final bool selected;

  const _PickerRow({required this.option, required this.selected});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Material(
      color: selected ? colors.accentSoft : colors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.tile),
        side: BorderSide(
            color: selected ? colors.accent : colors.border,
            width: selected ? 1.4 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).pop(option.value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              if (option.icon != null) ...[
                IconChip(
                  icon: option.icon!,
                  size: 34,
                  background: selected ? colors.card : null,
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  option.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              if (option.tag != null) ...[
                const SizedBox(width: 8),
                // The name keeps at least half of a narrow row.
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 130),
                  child: StatusTag(
                    label: option.tag!,
                    color: colors.textSecondary,
                    background: colors.stepperBg,
                  ),
                ),
              ],
              const SizedBox(width: 10),
              _RadioDot(selected: selected),
            ],
          ),
        ),
      ),
    );
  }
}

class _RadioDot extends StatelessWidget {
  final bool selected;

  const _RadioDot({required this.selected});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? AppTheme.primaryColor : Colors.transparent,
        border: selected
            ? null
            : Border.all(
                color: colors.textMuted.withValues(alpha: 0.6), width: 1.5),
      ),
      child: selected
          ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
          : null,
    );
  }
}

/// Asks for one line of text (e.g. a new category name). Returns the
/// trimmed text, or null when closed.
Future<String?> showTextPromptSheet({
  required BuildContext context,
  required String title,
  required String hint,
  required String actionLabel,
  String? subtitle,
  String initial = '',
  TextInputType? keyboardType,
}) {
  return showAppSheet<String>(
    context: context,
    title: title,
    subtitle: subtitle,
    builder: (_) => _TextPromptBody(
      hint: hint,
      actionLabel: actionLabel,
      initial: initial,
      keyboardType: keyboardType,
    ),
  );
}

class _TextPromptBody extends StatefulWidget {
  final String hint;
  final String actionLabel;
  final String initial;
  final TextInputType? keyboardType;

  const _TextPromptBody({
    required this.hint,
    required this.actionLabel,
    this.initial = '',
    this.keyboardType,
  });

  @override
  State<_TextPromptBody> createState() => _TextPromptBodyState();
}

class _TextPromptBodyState extends State<_TextPromptBody> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isNotEmpty) Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.field),
      borderSide: BorderSide.none,
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: widget.keyboardType,
            autocorrect: widget.keyboardType != TextInputType.url,
            textCapitalization: widget.keyboardType == TextInputType.url
                ? TextCapitalization.none
                : TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
            decoration: InputDecoration(
              hintText: widget.hint,
              filled: true,
              fillColor: colors.stepperBg,
              border: border,
              enabledBorder: border,
              focusedBorder: border.copyWith(
                borderSide: BorderSide(color: colors.accent, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 16),
          AppButton(
            label: widget.actionLabel,
            icon: Icons.check_rounded,
            onPressed: _controller.text.trim().isEmpty ? null : _submit,
          ),
        ],
      ),
    );
  }
}

/// Asks before something destructive: [keepLabel] / [actionLabel] (red).
/// Returns true only when the action was confirmed.
Future<bool> showConfirmSheet({
  required BuildContext context,
  required String title,
  required String message,
  required String actionLabel,
  String? keepLabel,
  AppButtonStyle actionStyle = AppButtonStyle.danger,
}) async {
  final yes = await showAppSheet<bool>(
    context: context,
    title: title,
    subtitle: message,
    builder: (sheetContext) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Row(
        children: [
          Expanded(
            child: AppButton(
              label: keepLabel ?? tr('Keep'),
              style: AppButtonStyle.secondary,
              onPressed: () => Navigator.of(sheetContext).pop(false),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: AppButton(
              label: actionLabel,
              style: actionStyle,
              onPressed: () => Navigator.of(sheetContext).pop(true),
            ),
          ),
        ],
      ),
    ),
  );
  return yes ?? false;
}
