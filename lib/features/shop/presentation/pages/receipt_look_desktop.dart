part of 'receipt_look_page.dart';

/// Receipt look on a computer: the choices on the left and the receipt as
/// it will print on the right, changing as they are made.
class _DesktopReceiptLook extends StatelessWidget {
  final _ReceiptLookPageState page;

  const _DesktopReceiptLook(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final hint = TextStyle(fontSize: 14, color: colors.textSecondary);
    final header = DesktopPageHeader(
      icon: AppIcons.receipt,
      title: tr('Receipt look'),
      actions: [
        BarAction(
          key: const ValueKey('receipt-test'),
          icon: Icons.print_outlined,
          label: tr('Print a test receipt'),
          onTap: p._testPrint,
        ),
      ],
      primary: BarAction(
        key: const ValueKey('receipt-save'),
        icon: Icons.check_rounded,
        label: tr('Save changes'),
        onTap: p._saved == null ? null : p._save,
      ),
    );
    final choices = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Layout'),
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary)),
              const SizedBox(height: 12),
              ...p._layoutPart(hint),
            ],
          ),
        ),
        ...p._showPart(),
        // The test print is in the header here.
        ...p._paperPart(hint).take(4),
      ],
    );
    final preview = Container(
      decoration: BoxDecoration(
        color: colors.stepperBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Preview'),
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary)),
          const SizedBox(height: 4),
          Text(tr('{mm} mm paper', {'mm': p._paper.mm}), style: hint),
          const SizedBox(height: 16),
          ReceiptPreview(doc: ReceiptDoc.sample(p._shop), width: p._paper.chars),
        ],
      ),
    );

    return MultiBlocListener(
      listeners: [
        BlocListener<ShopBloc, ShopState>(
          listenWhen: (_, s) => s is ShopLoaded && p._saved == null,
          listener: (_, s) => p._set(() => p._fill((s as ShopLoaded).shop)),
        ),
        BlocListener<BillingBloc, BillingState>(
          listenWhen: (a, b) =>
              (b.printSuccess && !a.printSuccess) ||
              (b.error != null && b.error != a.error),
          listener: (_, s) => s.error != null
              ? p._snack(s.error!, error: true)
              : p._snack(tr('Receipt sent to the printer')),
        ),
      ],
      child: Scaffold(
        backgroundColor: colors.panel,
        body: LayoutBuilder(builder: (context, box) {
          const padding = EdgeInsets.fromLTRB(28, 24, 28, 24);
          if (box.maxWidth >= 900 && box.maxHeight >= 560) {
            return Padding(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: 20),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            key: const ValueKey('receipt-choices'),
                            child: choices,
                          ),
                        ),
                        const SizedBox(width: 20),
                        SizedBox(
                          width: box.maxWidth >= 1200 ? 440 : 380,
                          child: SingleChildScrollView(child: preview),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }
          return SingleChildScrollView(
            key: const ValueKey('receipt-page'),
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                const SizedBox(height: 20),
                preview,
                const SizedBox(height: 8),
                choices,
              ],
            ),
          );
        }),
      ),
    );
  }
}
