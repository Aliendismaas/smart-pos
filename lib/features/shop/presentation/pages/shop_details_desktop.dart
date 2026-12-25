part of 'shop_details_page.dart';

/// Shop details on a computer: the same fields as on a phone, set out as
/// cards in two columns, with Save in the header.
class _DesktopShopDetails extends StatelessWidget {
  final _ShopDetailsPageState page;

  const _DesktopShopDetails(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final type = BusinessTypes.byName(p._business);
    Widget card(String title, List<Widget> children, {Key? key}) =>
        SectionCard(
          key: key,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary)),
              const SizedBox(height: 16),
              ...children,
            ],
          ),
        );
    final shop = card(tr('Shop'), p._mainFields(colors, type),
        key: const ValueKey('shop-main'));
    final message = card(tr('Receipt message'), [p._footerField()]);
    final pay = card(tr('Ways to pay'), p._paymentPart(colors),
        key: const ValueKey('shop-pay'));
    final vat = card(tr('VAT'), [p._vatPart()]);

    return BlocListener<ShopBloc, ShopState>(
      listenWhen: (_, s) => s is ShopLoaded && p._shop == null,
      listener: (_, s) => p._set(() => p._fill((s as ShopLoaded).shop)),
      child: Scaffold(
        backgroundColor: colors.panel,
        body: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= 1000;
          return SingleChildScrollView(
            key: const ValueKey('shop-page'),
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DesktopPageHeader(
                  icon: AppIcons.shop,
                  title: tr('Shop details'),
                  primary: BarAction(
                    key: const ValueKey('shop-save'),
                    icon: Icons.check_rounded,
                    label: tr('Save changes'),
                    onTap: p._valid && !p._saving ? p._save : null,
                  ),
                ),
                const SizedBox(height: 20),
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            shop,
                            const SizedBox(height: 20),
                            message,
                          ],
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            pay,
                            const SizedBox(height: 20),
                            vat,
                          ],
                        ),
                      ),
                    ],
                  )
                else
                  for (final (i, c) in [shop, pay, vat, message].indexed) ...[
                    if (i > 0) const SizedBox(height: 20),
                    c,
                  ],
              ],
            ),
          );
        }),
      ),
    );
  }
}
