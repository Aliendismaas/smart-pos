part of 'printer_page.dart';

/// The printer page on a computer. There is nothing to pair: receipts go
/// through the Windows print window, so this explains that and links to
/// how receipts look.
class _DesktopPrinter extends StatelessWidget {
  const _DesktopPrinter();

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final paper = ReceiptPaper.parse(
        HiveDatabase.settingsBox.get(ReceiptPaper.settingKey));
    final steps = [
      tr('Make a sale, or open one from Sales.'),
      tr('Tap Print. The Windows print window opens.'),
      tr('Pick the printer, then Print. Windows remembers it next time.'),
    ];
    final how = SectionCard(
      key: const ValueKey('printer-how'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IconChip(icon: AppIcons.printer),
              const SizedBox(width: 12),
              Expanded(
                child: Text(tr('Printing from this computer'),
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
              tr('Receipts open in the Windows print window. '
                  'Choose any printer this computer has.'),
              style: TextStyle(
                  fontSize: 14.5, height: 1.4, color: colors.textSecondary)),
          const SizedBox(height: 16),
          for (final (i, step) in steps.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.accentSoft,
                      shape: BoxShape.circle,
                    ),
                    child: Text('${i + 1}',
                        style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: colors.accent)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(step,
                          style: TextStyle(
                              fontSize: 14.5,
                              height: 1.4,
                              color: colors.textPrimary)),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MenuGroup(children: [
          MenuTile(
            key: const ValueKey('printer-look'),
            icon: AppIcons.receipt,
            title: tr('Receipt look'),
            subtitle: tr('{mm} mm paper', {'mm': paper.mm}),
            onTap: () => context.push('/shop/receipt'),
          ),
        ]),
        const SizedBox(height: 16),
        SectionCard(
          child: Text(
              tr('Thermal till printers work too: install the printer on '
                  'Windows first, using the driver that came with it.'),
              style: TextStyle(
                  fontSize: 14, height: 1.4, color: colors.textSecondary)),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: colors.panel,
      body: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 1000;
        return SingleChildScrollView(
          key: const ValueKey('printer-page'),
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DesktopPageHeader(
                icon: AppIcons.printer,
                title: tr('Receipt printer'),
              ),
              const SizedBox(height: 20),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: how),
                    const SizedBox(width: 20),
                    SizedBox(width: 400, child: side),
                  ],
                )
              else ...[
                how,
                const SizedBox(height: 20),
                side,
              ],
            ],
          ),
        );
      }),
    );
  }
}
