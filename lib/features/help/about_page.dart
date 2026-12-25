import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../inventory/presentation/widgets/inventory_widgets.dart';
import '../inventory/presentation/widgets/stock_ui.dart';
import '../subscription/subscription.dart';
import 'support.dart';
import '../../core/services/sync_service.dart';
import '../../core/utils/on_web.dart';
import '../desktop/desktop_frame.dart';
import '../desktop/widgets/page_header.dart';

part 'about_desktop.dart';

/// The app's name, version and where the shop's records are kept.
/// Route: /about.
class AboutPage extends StatefulWidget implements DesktopLayout {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  static const _icon = 'assets/images/icon/about_icon.png';
  String _version = '';

  @override
  void initState() {
    super.initState();
    AppInfo.version().then((v) {
      if (mounted) setState(() => _version = v);
    });
  }

  void _licences() {
    AppIcons.listLicence();
    showLicensePage(
      context: context,
      applicationName: AppInfo.name,
      applicationVersion: _version,
      applicationIcon: Padding(
        padding: const EdgeInsets.all(12),
        child: _logo(56),
      ),
    );
  }

  Widget _logo(double size) => ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.24),
        child: Image.asset(_icon,
            width: size, height: size, cacheWidth: (size * 3).round()),
      );

  Future<void> _rate() async {
    if (!await AppInfo.openStorePage() && mounted) {
      showStockMessage(context, tr('Could not open Google Play'), error: true);
    }
  }

  Future<void> _copyCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) showStockMessage(context, tr('Shop code copied'));
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopAbout(this);
    final colors = PosColors.of(context);
    final code = SubscriptionStore.current.value?.shopCode ?? '';
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: tr('About')),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(AppSpacing.lg, 4, AppSpacing.lg,
                    MediaQuery.paddingOf(context).bottom + 24),
                children: [
                  SectionCard(
                    padding: const EdgeInsets.all(AppSpacing.xl),
                    child: Column(
                      children: [
                        _logo(84),
                        const SizedBox(height: 14),
                        Text(
                          AppInfo.name,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tr('Sell, count your stock and know your profit'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 15, color: colors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  MenuGroup(children: [
                    if (_version.isNotEmpty)
                      MenuTile(
                        key: const ValueKey('about-version'),
                        icon: Icons.info_outline_rounded,
                        title: tr('Version'),
                        value: _version,
                        showChevron: false,
                      ),
                    if (code.isNotEmpty)
                      MenuTile(
                        key: const ValueKey('about-code'),
                        icon: Icons.tag_rounded,
                        title: tr('Shop code'),
                        subtitle: tr('Tap to copy'),
                        value: code,
                        showChevron: false,
                        onTap: () => _copyCode(code),
                      ),
                    if (AppInfo.onPlayStore)
                      MenuTile(
                        key: const ValueKey('about-rate'),
                        icon: Icons.star_outline_rounded,
                        title: tr('Rate the app'),
                        subtitle: tr('Tell other shops what you think'),
                        iconColor: colors.warning,
                        iconBackground: colors.warningSoft,
                        onTap: _rate,
                      ),
                    MenuTile(
                      icon: Icons.help_outline_rounded,
                      title: tr('Help & support'),
                      onTap: () => context.push('/help'),
                    ),
                    MenuTile(
                      key: const ValueKey('about-licences'),
                      icon: Icons.description_outlined,
                      title: tr('Open-source licences'),
                      subtitle: tr('Free software this app is built with'),
                      onTap: _licences,
                    ),
                  ]),
                  SectionTitle(tr('Where your records are')),
                  SectionCard(
                    child: Text(
                      tr('Your sales, products and customers are kept on this '
                          'phone. With an online account they are also kept '
                          'on the Trezora server, so your other phones can '
                          'show them and nothing is lost with this one.'),
                      style: TextStyle(
                          fontSize: 14.5,
                          height: 1.45,
                          color: colors.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
