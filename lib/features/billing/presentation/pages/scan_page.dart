import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../../core/utils/scan_feedback.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/beep_helper.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/on_web.dart';
import '../../../../core/utils/qty.dart';
import '../../../../core/widgets/barcode_keys.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../product/domain/entities/product.dart';
import '../../../staff/staff.dart';
import '../../../product/presentation/bloc/product_bloc.dart';
import '../../domain/entities/cart_item.dart';
import '../bloc/billing_bloc.dart';
import '../widgets/product_search_sheet.dart';
import '../../../product/presentation/widgets/product_thumb.dart';
import '../widgets/cart_sheets.dart';
import '../widgets/scan_sheets.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/sell/desktop_sell_page.dart';

/// Full-screen scanning: camera on top with Scanner / Type code / Torch /
/// Zoom, then the last item added, a card for unknown barcodes and the
/// "View cart" bar.
class ScanPage extends StatefulWidget
    implements DesktopLayout {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  final MobileScannerController _camera = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    returnImage: false,
  );

  late final AudioPlayer? _beepPlayer;
  late final Uint8List _beepWav;

  /// Windows has no camera scanner: a USB one types the codes.
  bool _cameraOn = !onWindows;
  bool _torchOn = false;
  bool _zoomed = false;

  /// Product shown in the "Added to cart" card.
  String? _lastProductId;

  /// Scanned code that matches no product.
  String? _unknownCode;

  /// Code being added through the full product form; sold once it exists.
  String? _pendingCode;

  /// Same code within 2 seconds is the same scan, not a second item.
  final Map<String, DateTime> _lastScanTimes = {};

  @override
  void initState() {
    super.initState();
    _beepWav = buildBeepWav(frequency: 1800, durationMs: 80, amplitude: 0.8);
    _beepPlayer = onWindows ? null : createBeepPlayer();
  }

  @override
  void dispose() {
    _beepPlayer?.dispose();
    if (!onWindows) _camera.dispose();
    super.dispose();
  }

  // ── Scanning ─────────────────────────────────────────────────────────────

  Future<void> _onDetect(BarcodeCapture capture) async {
    final now = DateTime.now();
    for (final barcode in capture.barcodes) {
      final code = barcode.rawValue;
      if (code == null) continue;
      final last = _lastScanTimes[code];
      if (last != null && now.difference(last).inSeconds < 2) continue;
      _lastScanTimes[code] = now;

      await scanFeedback(_beepPlayer, _beepWav);
      if (mounted) _handleCode(code);
      break; // One barcode per frame.
    }
  }

  Future<void> _onScannerCode(String code) async {
    _handleCode(code);
    await scanFeedback(_beepPlayer, _beepWav);
  }

  /// Adds the product with [raw] as its barcode, or shows the "New product"
  /// card when there is none.
  void _handleCode(String raw) {
    final code = raw.trim();
    if (code.isEmpty) return;
    final products = context.read<ProductBloc>().state.products;
    final match = products.where((p) => p.barcode == code).firstOrNull;
    if (match == null) {
      setState(() => _unknownCode = code);
      return;
    }
    _sell(match);
  }

  void _sell(Product product) {
    context.read<BillingBloc>().add(AddProductToCartEvent(product));
    setState(() {
      _lastProductId = product.id;
      if (_unknownCode == product.barcode) _unknownCode = null;
    });
  }

  /// Runs [action] with the camera paused, so nothing is scanned by accident
  /// behind a sheet or another screen.
  Future<T?> _paused<T>(Future<T?> Function() action) async {
    if (_cameraOn) await _camera.stop();
    try {
      return await action();
    } finally {
      if (_cameraOn && mounted) await _camera.start();
    }
  }

  Future<void> _typeCode() async {
    final code = await _paused(() => showTypeCodeSheet(context));
    if (code != null && mounted) _handleCode(code);
  }

  Future<void> _search() async {
    final result = await _paused(() => showProductSearchSheet(context));
    if (result == ProductSearchResult.addNewProduct && mounted) {
      await _paused(() => context.push('/products/add'));
    }
  }

  Future<void> _openHeldSales() async {
    final resumed = await _paused(() => showHeldSalesSheet(context));
    if (resumed != true || !mounted) return;
    setState(() {
      _lastProductId = null;
      _unknownCode = null;
    });
    await _paused(() => context.push('/checkout'));
  }

  Future<void> _addUnknown() async {
    final code = _unknownCode;
    if (code == null) return;
    if (!StaffSession.instance.can(Permission.manageProducts)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(tr("This item isn't in your products yet. Ask the "
              'owner or a manager to add it.')),
        ));
      return;
    }
    final result =
        await _paused(() => showQuickAddProductSheet(context, barcode: code));
    if (result == null || !mounted) return;
    final product = result.product;
    if (product != null) {
      context.read<ProductBloc>().add(AddProduct(product));
      _sell(product);
      return;
    }
    // Full form: the product is sold once it appears in the list.
    setState(() => _pendingCode = code);
    await _paused(() => context.push('/products/add', extra: code));
  }

  void _onProductsChanged(BuildContext context, ProductState state) {
    final code = _pendingCode;
    if (code == null) return;
    final created = state.products.where((p) => p.barcode == code).firstOrNull;
    if (created == null) return;
    _pendingCode = null;
    _sell(created);
  }

  void _toggleCamera() {
    setState(() {
      _cameraOn = !_cameraOn;
      if (!_cameraOn) _torchOn = false;
    });
    _cameraOn ? _camera.start() : _camera.stop();
  }

  void _toggleTorch() {
    setState(() => _torchOn = !_torchOn);
    _camera.toggleTorch();
  }

  void _toggleZoom() {
    setState(() => _zoomed = !_zoomed);
    _camera.setZoomScale(_zoomed ? 0.5 : 0);
  }

  void _changeQuantity(CartItem item, int delta) {
    final bloc = context.read<BillingBloc>();
    final next = roundQty(item.quantity + delta);
    if (next <= 0) {
      bloc.add(RemoveProductFromCartEvent(item.key));
      setState(() => _lastProductId = null);
    } else {
      bloc.add(UpdateQuantityEvent(item.key, next));
    }
  }

  // ── Layout ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // A computer sells from one screen with the bill beside the products.
    if (DesktopScope.of(context)) return const DesktopSellPage();
    final colors = PosColors.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: BlocListener<ProductBloc, ProductState>(
        listenWhen: (p, c) => p.products != c.products,
        listener: _onProductsChanged,
        child: Scaffold(
          backgroundColor: colors.panel,
          body: LayoutBuilder(
            builder: (context, constraints) {
              if (onWindows) {
                return BarcodeKeys(
                  onCode: _onScannerCode,
                  child: Column(children: [
                    _ScannerHeader(onType: _typeCode, onSearch: _search),
                    Expanded(child: _buildPanel(colors)),
                  ]),
                );
              }
              final height = constraints.maxHeight;
              final cameraHeight = (height * 0.58)
                  .clamp(260.0, math.max(260.0, height - 240))
                  .toDouble();
              return Column(
                children: [
                  SizedBox(height: cameraHeight, child: _buildCamera()),
                  Expanded(child: _buildPanel(colors)),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildCamera() {
    final topInset = MediaQuery.paddingOf(context).top;
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Colors.black),
          MobileScanner(controller: _camera, onDetect: _onDetect),
          if (!_cameraOn) _PausedOverlay(onResume: _toggleCamera),
          // Scrims keep the white header and controls readable.
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 140,
            child: _Scrim(fromTop: true),
          ),
          const Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: 150,
            child: _Scrim(fromTop: false),
          ),
          if (_cameraOn)
            const Positioned.fill(
              top: 70,
              bottom: 110,
              child: Center(child: _ScanFrame()),
            ),
          Positioned(
            top: topInset + 6,
            left: 4,
            right: 12,
            child: Row(
              children: [
                IconButton(
                  tooltip: tr('Back'),
                  icon: const Icon(AppIcons.back,
                      color: Colors.white, size: 26),
                  onPressed: () =>
                      context.canPop() ? context.pop() : context.go('/home'),
                ),
                Expanded(
                  child: Text(
                    tr('Scan'),
                    maxLines: 1,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: AppSize.pageTitle,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                _GlassButton(
                  icon: Icons.search_rounded,
                  tooltip: tr('Search products'),
                  onTap: _search,
                ),
              ],
            ),
          ),
          Positioned(
            left: 8,
            right: 8,
            bottom: 18,
            child: Row(
              children: [
                Expanded(
                  child: _CameraControl(
                    icon: _cameraOn
                        ? Icons.qr_code_scanner_rounded
                        : Icons.pause_rounded,
                    label: _cameraOn ? tr('Scanner') : tr('Paused'),
                    tooltip: _cameraOn ? tr('Pause scanner') : tr('Resume scanner'),
                    active: !_cameraOn,
                    onTap: _toggleCamera,
                  ),
                ),
                Expanded(
                  child: _CameraControl(
                    icon: Icons.keyboard_alt_outlined,
                    label: tr('Type code'),
                    tooltip: tr('Type a barcode'),
                    onTap: _typeCode,
                  ),
                ),
                Expanded(
                  child: _CameraControl(
                    icon: _torchOn
                        ? Icons.flashlight_on_rounded
                        : Icons.flashlight_off_rounded,
                    label: tr('Torch'),
                    tooltip: _torchOn ? tr('Turn torch off') : tr('Turn torch on'),
                    active: _torchOn,
                    onTap: _cameraOn ? _toggleTorch : null,
                  ),
                ),
                Expanded(
                  child: _CameraControl(
                    text: _zoomed ? null : '1×',
                    icon: Icons.zoom_in_rounded,
                    label: tr('Zoom'),
                    tooltip: _zoomed ? tr('Zoom out') : tr('Zoom in'),
                    active: _zoomed,
                    onTap: _cameraOn ? _toggleZoom : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPanel(PosColors colors) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return BlocBuilder<BillingBloc, BillingState>(
      buildWhen: (p, c) =>
          p.cartItems != c.cartItems || p.heldCarts != c.heldCarts,
      builder: (context, state) {
        final last = _lastProductId == null
            ? null
            : state.cartItems
                .where((i) => i.product.id == _lastProductId)
                .firstOrNull;
        final cards = <Widget>[
          if (last != null)
            _AddedCard(
              item: last,
              onMinus: () => _changeQuantity(last, -1),
              onPlus: () => _changeQuantity(last, 1),
            ),
          if (_unknownCode != null)
            _UnknownCodeCard(code: _unknownCode!, onAdd: _addUnknown),
          if (last == null && _unknownCode == null)
            _ReadyCard(onSearch: _search),
          if (state.heldCarts.isNotEmpty)
            _HeldSalesCard(
              count: state.heldCarts.length,
              onTap: _openHeldSales,
            ),
        ];

        return Column(
          children: [
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                itemCount: cards.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (_, i) => cards[i],
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              child: state.cartItems.isEmpty
                  ? SizedBox(width: double.infinity, height: bottomInset)
                  : Padding(
                      padding: EdgeInsets.fromLTRB(16, 0, 16, 12 + bottomInset),
                      child: _ViewCartBar(
                        items: state.cartItems,
                        total: state.totalAmount,
                        lastName: last?.product.name ??
                            state.cartItems.last.product.name,
                        onTap: () => _paused(() => context.push('/checkout')),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// Windows: in place of the camera, for a USB barcode scanner.
class _ScannerHeader extends StatelessWidget {
  final VoidCallback onType;
  final VoidCallback onSearch;

  const _ScannerHeader({required this.onType, required this.onSearch});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 6, 12, 22),
      decoration: const BoxDecoration(
        color: Color(0xFF14151B),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: tr('Back'),
                icon: const Icon(AppIcons.back, color: Colors.white, size: 26),
                onPressed: () =>
                    context.canPop() ? context.pop() : context.go('/home'),
              ),
              Expanded(
                child: Text(
                  tr('Scan'),
                  maxLines: 1,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: AppSize.pageTitle,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              _GlassButton(
                icon: Icons.keyboard_alt_outlined,
                tooltip: tr('Type a barcode'),
                onTap: onType,
              ),
              const SizedBox(width: 10),
              _GlassButton(
                icon: Icons.search_rounded,
                tooltip: tr('Search products'),
                onTap: onSearch,
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Icon(AppIcons.scan, color: Colors.white, size: 40),
          const SizedBox(height: 10),
          Text(
            tr('Scan with your barcode scanner'),
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            tr('Plug it into this computer and scan. No set-up needed.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
        ],
      ),
    );
  }
}

// ── Camera pieces ───────────────────────────────────────────────────────────

class _Scrim extends StatelessWidget {
  final bool fromTop;

  const _Scrim({required this.fromTop});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: fromTop ? Alignment.topCenter : Alignment.bottomCenter,
            end: fromTop ? Alignment.bottomCenter : Alignment.topCenter,
            colors: const [Color(0x99000000), Color(0x00000000)],
          ),
        ),
      ),
    );
  }
}

class _PausedOverlay extends StatelessWidget {
  final VoidCallback onResume;

  const _PausedOverlay({required this.onResume});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF14151B),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 90, horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.pause_circle_outline_rounded,
                    color: Colors.white70, size: 44),
                const SizedBox(height: 10),
                Text(
                  tr('Scanner paused'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 14),
                AppButton(
                  label: tr('Resume'),
                  icon: Icons.play_arrow_rounded,
                  expand: false,
                  height: 44,
                  onPressed: onResume,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Four white corners showing where to hold the barcode.
class _ScanFrame extends StatelessWidget {
  const _ScanFrame();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(constraints.maxWidth * 0.72, 300.0);
        final height = math.min(constraints.maxHeight * 0.8, 150.0);
        if (height < 60) return const SizedBox.shrink();
        return IgnorePointer(
          child: SizedBox(
            width: width,
            height: height,
            child: CustomPaint(painter: _CornersPainter()),
          ),
        );
      },
    );
  }
}

class _CornersPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const radius = 18.0;
    const arm = 30.0;
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final w = size.width;
    final h = size.height;

    Path corner(Offset a, Offset b, Offset c, Offset d) => Path()
      ..moveTo(a.dx, a.dy)
      ..lineTo(b.dx, b.dy)
      ..arcToPoint(c, radius: const Radius.circular(radius))
      ..lineTo(d.dx, d.dy);

    canvas
      ..drawPath(
          corner(const Offset(0, arm), const Offset(0, radius),
              const Offset(radius, 0), const Offset(arm, 0)),
          paint)
      ..drawPath(
          corner(Offset(w - arm, 0), Offset(w - radius, 0), Offset(w, radius),
              Offset(w, arm)),
          paint)
      ..drawPath(
          corner(Offset(w, h - arm), Offset(w, h - radius),
              Offset(w - radius, h), Offset(w - arm, h)),
          paint)
      ..drawPath(
          corner(Offset(arm, h), Offset(radius, h), Offset(0, h - radius),
              Offset(0, h - arm)),
          paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Translucent round button on the camera.
class _GlassButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _GlassButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.18),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, color: Colors.white, size: 24),
          ),
        ),
      ),
    );
  }
}

/// Round control with a label under it. [active] turns it white.
class _CameraControl extends StatelessWidget {
  final IconData icon;

  /// Shown instead of the icon, e.g. "1×".
  final String? text;
  final String label;
  final String tooltip;
  final bool active;
  final VoidCallback? onTap;

  const _CameraControl({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.text,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = active ? AppTheme.textDark : Colors.white;
    return Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: Tooltip(
        message: tooltip,
        child: Semantics(
          button: true,
          label: tooltip,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: active
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.2),
                  ),
                  alignment: Alignment.center,
                  child: text != null
                      ? Text(
                          text!,
                          style: TextStyle(
                            color: fg,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        )
                      : Icon(icon, color: fg, size: 24),
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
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

// ── Panel cards ─────────────────────────────────────────────────────────────

class _HeldSalesCard extends StatelessWidget {
  final int count;
  final VoidCallback onTap;

  const _HeldSalesCard({required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SectionCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      child: Row(
        children: [
          IconChip(
            icon: Icons.pause_rounded,
            color: colors.warning,
            background: colors.warningSoft,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  count == 1 ? tr('1 held sale') : tr('{count} held sales', {'count': count}),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                Text(
                  tr('Tap to resume'),
                  style: TextStyle(fontSize: 13, color: colors.textSecondary),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: colors.textMuted),
        ],
      ),
    );
  }
}

class _ReadyCard extends StatelessWidget {
  final VoidCallback onSearch;

  const _ReadyCard({required this.onSearch});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const IconChip(icon: Icons.qr_code_scanner_rounded, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Ready to scan'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tr('Point the camera at a barcode. No barcode? Search by name.'),
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          AppButton(
            label: tr('Search products'),
            icon: Icons.search_rounded,
            style: AppButtonStyle.tonal,
            height: 46,
            onPressed: onSearch,
          ),
        ],
      ),
    );
  }
}

class _AddedCard extends StatelessWidget {
  final CartItem item;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  const _AddedCard({
    required this.item,
    required this.onMinus,
    required this.onPlus,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.check_circle_outline_rounded,
                  size: 20, color: colors.success),
              const SizedBox(width: 6),
              Text(
                tr('Added to cart'),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: colors.success,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              ProductThumb(product: item.product, size: 48),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        item.unitName == Product.defaultUnit
                            ? formatTzs(item.unitPrice)
                            : '${formatTzs(item.unitPrice)} / ${unitLabel(item.unitName)}',
                        maxLines: 1,
                        style: TextStyle(
                            fontSize: 14, color: colors.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              _PillStepper(
                quantity: item.quantity,
                onMinus: onMinus,
                onPlus: onPlus,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Coral − qty + pill. At 1 the minus becomes a bin.
class _PillStepper extends StatelessWidget {
  final double quantity;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  const _PillStepper({
    required this.quantity,
    required this.onMinus,
    required this.onPlus,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    Widget button(IconData icon, String tip, VoidCallback onTap) => Tooltip(
          message: tip,
          child: InkResponse(
            onTap: onTap,
            radius: 22,
            child: SizedBox(
              width: 40,
              height: 40,
              child: Icon(icon, size: 20, color: colors.coral),
            ),
          ),
        );
    return Container(
      decoration: BoxDecoration(
        color: colors.coralSoft,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          quantity <= 1
              ? button(Icons.delete_outline_rounded, tr('Remove item'), onMinus)
              : button(Icons.remove_rounded, tr('One less'), onMinus),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 22),
            child: Text(
              formatQty(quantity),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: colors.coral,
              ),
            ),
          ),
          button(Icons.add_rounded, tr('One more'), onPlus),
        ],
      ),
    );
  }
}

/// Indigo ticket for a barcode that isn't in the product list.
class _UnknownCodeCard extends StatelessWidget {
  final String code;
  final VoidCallback onAdd;

  const _UnknownCodeCard({required this.code, required this.onAdd});

  static const double _addWidth = 84;

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Semantics(
      button: true,
      label: tr('New product {code}. Add it', {'code': code}),
      child: Material(
        color: AppTheme.primaryColor,
        borderRadius: BorderRadius.circular(AppRadius.card),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onAdd,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, _addWidth, 12),
                child: Row(
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(Icons.add_box_outlined,
                          size: 30, color: AppTheme.primaryColor),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('New product'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              borderRadius:
                                  BorderRadius.circular(AppRadius.pill),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.barcode_reader,
                                    size: 14, color: Colors.white),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    code,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.8,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // Dashed tear line with notches, then the Add button.
              Positioned(
                top: 0,
                bottom: 0,
                right: _addWidth,
                child: CustomPaint(
                  size: const Size(1, double.infinity),
                  painter: _TearLinePainter(),
                ),
              ),
              Positioned(
                top: -9,
                right: _addWidth - 9,
                child: _Notch(color: colors.panel),
              ),
              Positioned(
                bottom: -9,
                right: _addWidth - 9,
                child: _Notch(color: colors.panel),
              ),
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: _addWidth,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.add_rounded,
                          color: AppTheme.primaryColor, size: 26),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr('Add'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Notch extends StatelessWidget {
  final Color color;

  const _Notch({required this.color});

  @override
  Widget build(BuildContext context) => Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
}

class _TearLinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.6)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    const dash = 4.0;
    const gap = 5.0;
    var y = 12.0;
    while (y < size.height - 12) {
      canvas.drawLine(
          Offset(0, y), Offset(0, math.min(y + dash, size.height - 12)), paint);
      y += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Indigo bar: last item, item count and total; opens checkout.
class _ViewCartBar extends StatelessWidget {
  final List<CartItem> items;
  final double total;
  final String lastName;
  final VoidCallback onTap;

  const _ViewCartBar({
    required this.items,
    required this.total,
    required this.lastName,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // 1.5 kg of sugar is one item; 3 sodas are three.
    final count = items.fold<int>(
        0, (n, i) => n + (i.allowsDecimals ? 1 : i.quantity.round()));
    final initial =
        lastName.trim().isEmpty ? '?' : lastName.trim()[0].toUpperCase();
    return Semantics(
      button: true,
      label: tr('View cart, {count} items, {amount}', {'count': count, 'amount': formatTzs(total)}),
      excludeSemantics: true,
      child: Container(
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.all(Radius.circular(AppRadius.pill)),
          boxShadow: [
            BoxShadow(
              color: Color(0x404953CF),
              blurRadius: 18,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: AppTheme.primaryColor,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: LayoutBuilder(
                builder: (context, constraints) => Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        initial,
                        style: const TextStyle(
                          color: AppTheme.primaryColor,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              tr('View cart'),
                              maxLines: 1,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            count == 1 ? tr('1 item') : tr('{count} items', {'count': count}),
                            maxLines: 1,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.8),
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Half the bar at most, so "View cart" always fits.
                    ConstrainedBox(
                      constraints:
                          BoxConstraints(maxWidth: constraints.maxWidth * 0.5),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          borderRadius:
                              BorderRadius.all(Radius.circular(AppRadius.pill)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  formatTzs(total),
                                  maxLines: 1,
                                  style: const TextStyle(
                                    color: AppTheme.primaryColor,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(Icons.arrow_forward_rounded,
                                size: 20, color: AppTheme.primaryColor),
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
