import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../product/domain/entities/product.dart';
import '../../../../core/l10n/l10n.dart';

/// Asks for a barcode typed by hand (for damaged or unreadable codes).
/// Returns the trimmed code, or null when closed.
Future<String?> showTypeCodeSheet(BuildContext context) {
  return showAppSheet<String>(
    context: context,
    title: tr('Type a barcode'),
    subtitle: tr('For codes the camera can\'t read.'),
    builder: (_) => const _TypeCodeBody(),
  );
}

class _TypeCodeBody extends StatefulWidget {
  const _TypeCodeBody();

  @override
  State<_TypeCodeBody> createState() => _TypeCodeBodyState();
}

class _TypeCodeBodyState extends State<_TypeCodeBody> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final code = _controller.text.trim();
    if (code.isNotEmpty) Navigator.of(context).pop(code);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            onChanged: (_) => setState(() {}),
            style: TextStyle(
              fontSize: 18,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
            decoration: InputDecoration(
              hintText: tr('Barcode number'),
              filled: true,
              fillColor: colors.stepperBg,
              prefixIcon: Icon(Icons.barcode_reader, color: colors.textMuted),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.field),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.field),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 16),
          AppButton(
            label: tr('Find product'),
            icon: Icons.search_rounded,
            onPressed: _controller.text.trim().isEmpty ? null : _submit,
          ),
        ],
      ),
    );
  }
}

/// What the quick-add sheet ended with.
class QuickAddResult {
  /// The new product, ready to save and sell.
  final Product? product;

  /// The cashier wants the full product form instead.
  final bool moreDetails;

  const QuickAddResult._({this.product, this.moreDetails = false});

  const QuickAddResult.saved(Product product) : this._(product: product);
  const QuickAddResult.moreDetails() : this._(moreDetails: true);
}

/// Name + price form for a barcode that isn't in the product list yet, so
/// the cashier can sell it straight away.
Future<QuickAddResult?> showQuickAddProductSheet(
  BuildContext context, {
  required String barcode,
}) {
  return showAppSheet<QuickAddResult>(
    context: context,
    title: tr('Add product'),
    builder: (_) => _QuickAddBody(barcode: barcode),
  );
}

class _QuickAddBody extends StatefulWidget {
  final String barcode;

  const _QuickAddBody({required this.barcode});

  @override
  State<_QuickAddBody> createState() => _QuickAddBodyState();
}

class _QuickAddBodyState extends State<_QuickAddBody> {
  final _name = TextEditingController();
  final _price = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  double? get _priceValue {
    final value = double.tryParse(_price.text.replaceAll(',', '').trim());
    return value == null || value <= 0 ? null : value;
  }

  bool get _valid => _name.text.trim().isNotEmpty && _priceValue != null;

  void _save() {
    if (!_valid) return;
    Navigator.of(context).pop(QuickAddResult.saved(Product(
      id: const Uuid().v4(),
      name: _name.text.trim(),
      barcode: widget.barcode,
      price: _priceValue!,
    )));
  }

  InputDecoration _decoration(PosColors colors, String hint,
          {String? suffix}) =>
      InputDecoration(
        hintText: hint,
        suffixText: suffix,
        suffixStyle:
            TextStyle(color: colors.textSecondary, fontWeight: FontWeight.w600),
        filled: true,
        fillColor: colors.card,
      );

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            style: TextStyle(fontSize: 16, color: colors.textPrimary),
            decoration: _decoration(colors, tr('Product name')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
            style: TextStyle(fontSize: 16, color: colors.textPrimary),
            decoration: _decoration(colors, tr('Selling price'), suffix: 'TZS'),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: colors.stepperBg,
              borderRadius: BorderRadius.circular(AppRadius.field),
            ),
            child: Row(
              children: [
                Icon(Icons.barcode_reader,
                    size: 22, color: colors.textSecondary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.barcode,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      letterSpacing: 1,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _DashedCard(
            onTap: () =>
                Navigator.of(context).pop(const QuickAddResult.moreDetails()),
            child: Row(
              children: [
                const IconChip(icon: Icons.tune_rounded, size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('More details'),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.accent,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tr('Stock tracking and labels'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: colors.accent),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AppButton(
            label: tr('Save and add to cart'),
            onPressed: _valid ? _save : null,
          ),
        ],
      ),
    );
  }
}

/// Card with a dashed indigo outline, for optional extras.
class _DashedCard extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;

  const _DashedCard({required this.child, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return CustomPaint(
      foregroundPainter: _DashedBorderPainter(
        color: colors.accent.withValues(alpha: 0.45),
        radius: AppRadius.field,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.field),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;

  _DashedBorderPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(0.65),
        Radius.circular(radius),
      ));
    const dash = 6.0;
    const gap = 4.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(
          metric.extractPath(distance, distance + dash),
          paint,
        );
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter old) =>
      old.color != color || old.radius != radius;
}
