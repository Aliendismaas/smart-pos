part of 'new_business_page.dart';

/// Adding a business on a computer: a window over My businesses, with the
/// fields side by side and the buttons at the bottom. Same saving as on a
/// phone.
class _DesktopNewBusiness extends StatelessWidget {
  final _NewBusinessPageState page;

  const _DesktopNewBusiness(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final size = MediaQuery.sizeOf(context);
    final canAdd = !p._working && p._name.text.trim().isNotEmpty;
    void close() {
      if (!p._working) context.goBack('/businesses');
    }

    void add() {
      if (canAdd) p._add();
    }

    final type = BusinessTypes.byName(p._type);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): close,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): add,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): add,
      },
      child: FocusScope(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 760,
                maxHeight: (size.height - 48).clamp(320, 900),
              ),
              child: Material(
                key: const ValueKey('new-business-window'),
                color: colors.card,
                elevation: 18,
                shadowColor: Colors.black.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    WindowHeader(title: tr('Add a business'), onClose: close),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(30, 4, 30, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _TrialCard(),
                            WindowSection(tr('Business')),
                            FieldPair(
                              first: Labelled(
                                label: tr('Business name'),
                                child: TextField(
                                  key: const ValueKey('business-name'),
                                  controller: p._name,
                                  autofocus: true,
                                  maxLength: 60,
                                  textCapitalization: TextCapitalization.words,
                                  style: windowFieldText(colors),
                                  onSubmitted: (_) => add(),
                                  decoration: windowBox(colors,
                                          hint: tr('e.g. Asha Salon'),
                                          prefix: Icon(
                                              Icons.storefront_outlined,
                                              size: 20,
                                              color: colors.textSecondary))
                                      .copyWith(counterText: ''),
                                ),
                              ),
                              second: Labelled(
                                label: tr('Phone (optional)'),
                                child: TextField(
                                  key: const ValueKey('business-phone'),
                                  controller: p._phone,
                                  keyboardType: TextInputType.phone,
                                  style: windowFieldText(colors),
                                  decoration: windowBox(colors,
                                      prefix: Icon(Icons.phone_outlined,
                                          size: 20,
                                          color: colors.textSecondary)),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            FieldPair(
                              first: Labelled(
                                label: tr('Area (optional)'),
                                child: TextField(
                                  key: const ValueKey('business-area'),
                                  controller: p._area,
                                  textCapitalization: TextCapitalization.words,
                                  style: windowFieldText(colors),
                                  decoration: windowBox(colors,
                                      hint: tr('e.g. Kariakoo, Dar es Salaam'),
                                      prefix: Icon(Icons.place_outlined,
                                          size: 20,
                                          color: colors.textSecondary)),
                                ),
                              ),
                              second: Labelled(
                                label: tr('What do you sell?'),
                                child: ChoiceBox(
                                  key: const ValueKey('business-type'),
                                  value: type?.label ?? tr('Choose'),
                                  options: [
                                    for (final t in BusinessTypes.all)
                                      (t.name, t.label),
                                  ],
                                  selected: p._type,
                                  onPicked: (v) =>
                                      p._set(() => p._type = v),
                                ),
                              ),
                            ),
                            const SizedBox(height: 18),
                            Text(
                              tr('Set up its payment numbers, staff and PINs '
                                  'after it opens. Staff of your other '
                                  'businesses are not added.'),
                              style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.4,
                                  color: colors.textSecondary),
                            ),
                            Reveal(
                              visible: p._error != null,
                              child: Container(
                                key: const ValueKey('new-business-error'),
                                width: double.infinity,
                                margin: const EdgeInsets.only(top: 16),
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: colors.dangerSoft,
                                  borderRadius:
                                      BorderRadius.circular(AppRadius.tile),
                                ),
                                child: Text(
                                  p._error ?? '',
                                  style: TextStyle(
                                      fontSize: 14,
                                      height: 1.4,
                                      color: colors.textPrimary),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: colors.divider)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(30, 14, 24, 16),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            OutlinedButton(
                              key: const ValueKey('new-business-cancel'),
                              onPressed: p._working ? null : close,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: colors.textPrimary,
                                side: BorderSide(color: colors.border),
                                minimumSize: const Size(0, 46),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 18),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                              ),
                              child: Text(tr('Cancel'),
                                  style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600)),
                            ),
                            const SizedBox(width: 10),
                            Tooltip(
                              message: 'Ctrl+S',
                              child: FilledButton.icon(
                                key: const ValueKey('create-business'),
                                onPressed: canAdd ? add : null,
                                style: FilledButton.styleFrom(
                                  backgroundColor: colors.accent,
                                  minimumSize: const Size(0, 46),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 20),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12)),
                                ),
                                icon: p._working
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                            color: Colors.white))
                                    : const Icon(Icons.add_business_outlined,
                                        size: 20),
                                label: Text(
                                    p._working
                                        ? tr('Please wait…')
                                        : tr('Add and open'),
                                    style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600)),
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
