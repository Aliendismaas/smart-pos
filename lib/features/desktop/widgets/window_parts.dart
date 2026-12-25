import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/widgets/ui/app_icons.dart';

// Pieces of a desktop window (a form over the page): title bar, sections,
// labelled fields, drop-downs and switches. Used by the product form and
// the receive stock window.

/// Text typed in a window field.
TextStyle windowFieldText(PosColors colors) => TextStyle(
    fontSize: 15.5, fontWeight: FontWeight.w500, color: colors.textPrimary);

/// The outlined box around a window field.
InputDecoration windowBox(PosColors colors, {String? hint, Widget? prefix}) {
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c, width: w),
      );
  return InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(color: colors.textMuted, fontWeight: FontWeight.w400),
    isDense: true,
    filled: true,
    fillColor: colors.card,
    prefixIcon: prefix == null
        ? null
        : prefix is Icon
            ? Padding(
                padding: const EdgeInsets.only(left: 14, right: 10),
                child: prefix)
            : prefix,
    prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    border: border(colors.border),
    enabledBorder: border(colors.border),
    focusedBorder: border(colors.accent, 1.6),
    errorBorder: border(colors.danger),
    focusedErrorBorder: border(colors.danger, 1.6),
  );
}

class WindowHeader extends StatelessWidget {
  final String title;
  final VoidCallback onClose;

  const WindowHeader({super.key, required this.title, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(30, 20, 20, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(title,
                style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary)),
          ),
          IconButton(
            key: const ValueKey('form-close'),
            tooltip: tr('Close'),
            style: IconButton.styleFrom(backgroundColor: colors.stepperBg),
            onPressed: onClose,
            icon: Icon(AppIcons.close, size: 19, color: colors.textPrimary),
          ),
        ],
      ),
    );
  }
}

class WindowSection extends StatelessWidget {
  final String title;

  const WindowSection(this.title, {super.key});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 26, bottom: 12),
      child: Row(
        children: [
          Flexible(
            child: Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary)),
          ),
          const SizedBox(width: 14),
          Expanded(child: Divider(height: 1, color: colors.divider)),
        ],
      ),
    );
  }
}

class Labelled extends StatelessWidget {
  final String label;
  final String? note;
  final Widget child;

  const Labelled({super.key, required this.label, required this.child, this.note});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary)),
        const SizedBox(height: 7),
        child,
        if (note != null) ...[
          const SizedBox(height: 6),
          Text(note!,
              style: TextStyle(fontSize: 12.5, color: colors.textMuted)),
        ],
      ],
    );
  }
}

class FieldPair extends StatelessWidget {
  final Widget first;
  final Widget second;

  const FieldPair({super.key, required this.first, required this.second});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => box.maxWidth < 440
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [first, const SizedBox(height: 16), second],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: first),
                  const SizedBox(width: 16),
                  Expanded(child: second),
                ],
              ),
      );
}

class ChoiceBox extends StatelessWidget {
  final String value;
  final List<(String, String)> options;
  final String selected;
  final ValueChanged<String> onPicked;

  /// The last item, to add a choice; none without [onNew].
  final String newLabel;
  final VoidCallback? onNew;

  const ChoiceBox({
    super.key,
    required this.value,
    required this.options,
    required this.selected,
    this.newLabel = '',
    required this.onPicked,
    this.onNew,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return LayoutBuilder(builder: (context, box) {
      // As wide as the box: padding 2 × 12, an 18 icon and its 12 gap.
      final textWidth = (box.maxWidth - 54).clamp(80.0, 600.0);
      return MenuAnchor(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(colors.card),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          minimumSize: WidgetStatePropertyAll(Size(box.maxWidth, 0)),
          maximumSize: WidgetStatePropertyAll(Size(box.maxWidth, 340)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: colors.border))),
        ),
        menuChildren: [
          for (final (key, label) in options)
            MenuItemButton(
              key: ValueKey('choice-$key'),
              onPressed: () => onPicked(key),
              trailingIcon: key == selected
                  ? Icon(AppIcons.check, size: 18, color: colors.accent)
                  : const SizedBox(width: 18),
              child: SizedBox(
                width: textWidth,
                child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight:
                          key == selected ? FontWeight.w600 : FontWeight.w400,
                      color: colors.textPrimary)),
              ),
            ),
          if (onNew != null) ...[
          const Divider(height: 1),
          MenuItemButton(
            key: const ValueKey('choice-new'),
            onPressed: onNew,
            leadingIcon: Icon(AppIcons.add, size: 18, color: colors.accent),
            child: SizedBox(
              width: textWidth,
              child: Text(newLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.accent)),
            ),
          ),
          ],
        ],
        builder: (context, menu, _) => InkWell(
          onTap: () => menu.isOpen ? menu.close() : menu.open(),
          borderRadius: BorderRadius.circular(12),
          child: InputDecorator(
            isFocused: menu.isOpen,
            decoration: windowBox(colors),
            child: Row(
              children: [
                Expanded(
                  child: Text(value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: windowFieldText(colors)),
                ),
                Icon(AppIcons.down, size: 18, color: colors.textSecondary),
              ],
            ),
          ),
        ),
      );
    });
  }
}

class ToggleRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const ToggleRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!,
                        style: TextStyle(
                            fontSize: 13.5, color: colors.textSecondary)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// A form as a window over the page it was opened from: the title bar, a
/// body that scrolls, and Cancel and Save at the bottom. Esc closes it and
/// Ctrl+S saves. Keys: '{name}-window', '{name}-cancel', '{name}-save'.
class FormWindow extends StatelessWidget {
  final String name;
  final String title;
  final Widget child;
  final VoidCallback onClose;

  /// Null while it can't be saved.
  final VoidCallback? onSave;
  final String saveLabel;
  final IconData saveIcon;

  /// Beside the buttons, on the left (e.g. a total).
  final Widget? summary;
  final double maxWidth;

  const FormWindow({
    super.key,
    required this.name,
    required this.title,
    required this.child,
    required this.onClose,
    required this.onSave,
    required this.saveLabel,
    this.saveIcon = AppIcons.check,
    this.summary,
    this.maxWidth = 760,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final size = MediaQuery.sizeOf(context);
    const label = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
    final save = onSave;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): onClose,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () =>
            save?.call(),
      },
      child: FocusScope(
        autofocus: true,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: maxWidth,
                maxHeight: (size.height - 48).clamp(320, 1000),
              ),
              child: Material(
                key: ValueKey('$name-window'),
                color: colors.card,
                elevation: 18,
                shadowColor: Colors.black.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    WindowHeader(title: title, onClose: onClose),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(30, 4, 30, 24),
                        child: child,
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: colors.divider)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(30, 14, 24, 16),
                        child: Row(
                          children: [
                            Expanded(child: summary ?? const SizedBox()),
                            const SizedBox(width: 12),
                            OutlinedButton(
                              key: ValueKey('$name-cancel'),
                              onPressed: onClose,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: colors.textPrimary,
                                side: BorderSide(color: colors.border),
                                minimumSize: const Size(0, 46),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 18),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                              ),
                              child: Text(tr('Cancel'), style: label),
                            ),
                            const SizedBox(width: 10),
                            Tooltip(
                              message: 'Ctrl+S',
                              child: FilledButton.icon(
                                key: ValueKey('$name-save'),
                                onPressed: save,
                                style: FilledButton.styleFrom(
                                  backgroundColor: colors.accent,
                                  minimumSize: const Size(0, 46),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 22),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12)),
                                ),
                                icon: Icon(saveIcon,
                                    size: 18,
                                    color: save == null ? null : Colors.white),
                                label: Text(saveLabel,
                                    style: label.copyWith(
                                        color: save == null
                                            ? null
                                            : Colors.white)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A box in a window that opens a picker (a date, a photo…).
class PickField extends StatelessWidget {
  final IconData icon;
  final String value;
  final VoidCallback? onTap;
  final bool placeholder;

  const PickField({
    super.key,
    required this.icon,
    required this.value,
    required this.onTap,
    this.placeholder = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: windowBox(colors),
        child: Row(
          children: [
            Icon(icon, size: 18, color: colors.textSecondary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: placeholder
                      ? windowFieldText(colors)
                          .copyWith(color: colors.textMuted)
                      : windowFieldText(colors)),
            ),
            Icon(onTap == null ? Icons.lock_outline_rounded : AppIcons.down,
                size: 18, color: colors.textSecondary),
          ],
        ),
      ),
    );
  }
}
