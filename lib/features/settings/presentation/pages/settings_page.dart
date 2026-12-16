import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:app_settings/app_settings.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../../../../core/data/hive_database.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/glassmorphic_container.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../bloc/printer_bloc.dart';
import '../bloc/printer_event.dart';
import '../bloc/printer_state.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/widgets/theme_reveal.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    // Re-initialize printer state whenever settings page opens
    context.read<PrinterBloc>().add(InitPrinterEvent());

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Settings',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.chevron_left_rounded,
            size: 28,
            color: Theme.of(context).primaryColor,
          ),
          onPressed: () => context.pop(),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 40),
        child: Column(
          children: [
            // Profile / Shop Details Header Section
            BlocBuilder<ShopBloc, ShopState>(
              builder: (context, state) {
                String shopName = 'Elite POS';
                String initials = 'EP';
                if (state is ShopLoaded && state.shop.name.isNotEmpty) {
                  shopName = state.shop.name;
                  final parts = shopName.split(' ');
                  initials = parts
                      .take(2)
                      .map((p) => p.isNotEmpty ? p[0].toUpperCase() : '')
                      .join('');
                  if (initials.isEmpty) initials = 'S';
                }

                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: GlassmorphicContainer(
                    blur: 10,
                    opacity: 0.8,
                    color: Colors.white,
                    borderColor: const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(24),
                    padding: const EdgeInsets.all(24),
                    width: double.infinity,
                    child: Column(
                      children: [
                        // Avatar
                        Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF6366F1), Color(0xFF4F46E5)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF4F46E5).withValues(alpha: 0.25),
                                blurRadius: 16,
                                offset: const Offset(0, 8),
                              )
                            ],
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            initials,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                              letterSpacing: -1,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          shopName.toUpperCase(),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A),
                            letterSpacing: 0.8,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Business Account Profile',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),

            const SizedBox(height: 16),

            // Management Section
            _buildSectionHeader('Management'),
            _buildListGroup(
              children: [
                _buildListItem(
                  icon: Icons.bar_chart_rounded,
                  title: 'Sales Dashboard',
                  subtitle: 'View sales analytics & top products',
                  onTap: () => context.push('/dashboard'),
                ),
                _buildDivider(),
                _buildListItem(
                  icon: Icons.receipt_long_rounded,
                  title: 'Receipt History',
                  subtitle: 'View and reprint past sales',
                  onTap: () => context.push('/receipt-history'),
                ),
                _buildDivider(),
                _buildListItem(
                  icon: Icons.account_balance_wallet_rounded,
                  title: 'Expense Manager',
                  subtitle: 'Track recurring & unplanned expenses',
                  onTap: () => context.push('/expenses'),
                ),
                _buildDivider(),
                BlocBuilder<ProductBloc, ProductState>(
                  builder: (context, productState) {
                    final lowCount = productState.products
                        .where((p) => p.isLowStock || p.isOutOfStock)
                        .length;
                    return _buildListItem(
                      icon: Icons.qr_code_scanner_rounded,
                      title: 'Products',
                      subtitle: 'Manage stock and barcodes',
                      trailingWidget: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (lowCount > 0) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF2F2), // red-50
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                    color: const Color(0xFFFCA5A5), width: 1), // red-300
                              ),
                              child: Text(
                                '$lowCount low',
                                style: const TextStyle(
                                    color: Color(0xFFDC2626), // red-600
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          const Icon(Icons.chevron_right_rounded,
                              color: Color(0xFF94A3B8)),
                        ],
                      ),
                      onTap: () => context.go('/products'),
                    );
                  },
                ),
                _buildDivider(),
                _buildListItem(
                  icon: Icons.storefront_rounded,
                  title: 'Shop Details',
                  subtitle: 'Edit business info & address',
                  onTap: () => context.push('/shop'),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Preferences Section
            _buildSectionHeader('Preferences'),
            ValueListenableBuilder(
              valueListenable: Hive.box(HiveDatabase.settingsBoxName).listenable(keys: ['dark_mode']),
              builder: (context, box, child) {
                final isDarkMode = box.get('dark_mode', defaultValue: false) as bool;
                return _buildListGroup(
                  children: [
                    _buildListItem(
                      icon: isDarkMode ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                      title: 'Dark Theme',
                      subtitle: isDarkMode ? 'Sleek dark interface active' : 'Bright light interface active',
                      trailingWidget: Builder(
                        builder: (switchContext) => ThemeToggle(
                          dark: isDarkMode,
                          onTap: () => setDarkMode(context, !isDarkMode,
                              origin: centreOf(switchContext)),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),

            const SizedBox(height: 24),

            _buildCloudSyncSection(),

            const SizedBox(height: 24),

            // Hardware Section
            _buildSectionHeader('Hardware'),
            BlocConsumer<PrinterBloc, PrinterState>(
              listener: (context, state) {
                if (state.errorMessage != null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(state.errorMessage!),
                      backgroundColor: Colors.red,
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                } else if (state.status == PrinterStatus.connected) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Connected to printer'),
                      backgroundColor: Colors.green,
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
              builder: (context, state) {
                return _buildListGroup(
                  children: [
                    _buildListItem(
                      icon: Icons.print_rounded,
                      title: 'Print Device',
                      subtitleWidget: Row(
                        children: [
                          Text(
                            state.connectedMac != null
                                ? (state.connectedName ?? 'Printer connected')
                                : 'No printer connected',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          if (state.connectedMac != null) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                  color: const Color(0xFFECFDF5), // emerald-50
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                      color: const Color(0xFFA7F3D0))), // emerald-200
                              child: const Text(
                                'CONNECTED',
                                style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF059669)), // emerald-600
                              ),
                            ),
                          ]
                        ],
                      ),
                      trailingWidget: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (state.status == PrinterStatus.scanning ||
                              state.status == PrinterStatus.connecting)
                            AnimatedBuilder(
                              animation: _pulseController,
                              builder: (context, child) {
                                return Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: AppTheme.primaryColor.withOpacity(
                                          1.0 - _pulseController.value),
                                      width: 2.0,
                                    ),
                                  ),
                                  child: const Center(
                                    child: SizedBox(
                                      width: 12,
                                      height: 12,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppTheme.primaryColor,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            )
                          else
                            IconButton(
                              icon: const Icon(Icons.refresh_rounded),
                              onPressed: () => context
                                  .read<PrinterBloc>()
                                  .add(RefreshPrinterEvent()),
                              color: AppTheme.primaryColor,
                              tooltip: 'Refresh Bluetooth devices',
                            ),
                          IconButton(
                            icon: const Icon(Icons.settings_bluetooth_rounded),
                            onPressed: () {
                              AppSettings.openAppSettings(
                                  type: AppSettingsType.bluetooth);
                            },
                            color: const Color(0xFF64748B),
                            tooltip: 'System Bluetooth settings',
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline_rounded,
                      size: 14, color: Color(0xFF94A3B8)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "To pair a new thermal printer, open system Bluetooth settings, search and pair the device, then return here and tap Refresh.",
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF94A3B8),
                        height: 1.4,
                      ),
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

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          title.toUpperCase(),
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: Color(0xFF94A3B8),
            letterSpacing: 1.5,
          ),
        ),
      ),
    );
  }

  Widget _buildListGroup({required List<Widget> children}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GlassmorphicContainer(
        blur: 10,
        opacity: 0.8,
        color: Colors.white,
        borderColor: const Color(0xFFE2E8F0),
        borderRadius: BorderRadius.circular(16),
        padding: EdgeInsets.zero,
        child: Column(children: children),
      ),
    );
  }

  Widget _buildDivider() {
    return const Divider(
      height: 1,
      thickness: 1,
      color: Color(0xFFF1F5F9),
      indent: 64,
    );
  }

  Widget _buildListItem({
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? subtitleWidget,
    Widget? trailingWidget,
    IconData? trailingIcon = Icons.chevron_right_rounded,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppTheme.primaryColor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: AppTheme.primaryColor, size: 20),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A),
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  if (subtitleWidget != null) ...[
                    const SizedBox(height: 4),
                    subtitleWidget,
                  ]
                ],
              ),
            ),
            if (trailingWidget != null)
              trailingWidget
            else if (trailingIcon != null)
              Icon(trailingIcon, color: const Color(0xFF94A3B8), size: 22),
          ],
        ),
      ),
    );
  }

  Widget _buildCloudSyncSection() {
    return Column(
      children: [
        _buildSectionHeader('Online account'),
        _buildListGroup(
          children: [
            _buildListItem(
              icon: Icons.cloud_sync_outlined,
              title: 'Online account and sync',
              subtitle: SyncService.isConnected
                  ? 'On · ${SyncService.businessName}'
                  : 'Back up and use more phones',
              onTap: () => context.push('/account'),
            ),
          ],
        ),
      ],
    );
  }
}
