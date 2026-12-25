part of 'businesses_page.dart';

/// My businesses on a computer: each business as a wide card, the open one
/// ticked, and a dashed box to add one.
class _DesktopBusinesses extends StatelessWidget {
  final _BusinessesPageState page;

  const _DesktopBusinesses(this.page);

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = page;
    final rows = p._rows;
    return Scaffold(
      backgroundColor: colors.panel,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 3,
            child:
                p._loading ? const LinearProgressIndicator(minHeight: 3) : null,
          ),
          Expanded(
            child: SingleChildScrollView(
              key: const ValueKey('businesses-page'),
              padding: const EdgeInsets.fromLTRB(28, 21, 28, 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1080),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DesktopPageHeader(
                        icon: AppIcons.switchBusiness,
                        title: tr('My businesses'),
                      ),
                      const SizedBox(height: 20),
                      if (p._problem case final String problem
                          when problem.isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: colors.warningSoft,
                            borderRadius:
                                BorderRadius.circular(AppRadius.tile),
                          ),
                          child: Text(problem,
                              style: TextStyle(
                                  fontSize: 14,
                                  height: 1.4,
                                  color: colors.textPrimary)),
                        ),
                        const SizedBox(height: 16),
                      ],
                      for (final row in rows) ...[
                        _WideBusinessCard(
                          row: row,
                          busy: p._opening == row.name,
                          onTap: () => p._tap(row),
                        ),
                        const SizedBox(height: 14),
                      ],
                      _AddBusinessBox(
                        onTap: p._opening != null
                            ? null
                            : () => context.push('/businesses/new'),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        tr('Every business has its own free trial and is '
                            'paid for on its own.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 13.5, color: colors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WideBusinessCard extends StatelessWidget {
  final _Row row;
  final bool busy;
  final VoidCallback onTap;

  const _WideBusinessCard({
    required this.row,
    required this.busy,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final details = _details(row).replaceAll('\n', ' · ');
    // "Open now" is shown beside the details here, not as a tag.
    final tags = _tags(colors, row).skip(row.open ? 1 : 0).toList();
    final grey = TextStyle(
        fontSize: 14,
        color: _stopped(row) ? colors.danger : colors.textSecondary);
    return Semantics(
      selected: row.open,
      button: !row.open,
      child: Material(
        color: row.open ? colors.accentSoft : colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: row.open ? colors.accent : colors.border,
            width: row.open ? 1.4 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('business-${row.name}'),
          onTap: row.open ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: row.open ? colors.accent : colors.stepperBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(AppIcons.shop,
                      size: 26,
                      color: row.open ? Colors.white : colors.textSecondary),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: row.open ? colors.accent : colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text.rich(
                        TextSpan(children: [
                          if (row.open) ...[
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Container(
                                width: 8,
                                height: 8,
                                margin: const EdgeInsets.only(right: 6),
                                decoration: BoxDecoration(
                                  color: colors.success,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                            TextSpan(
                              text: tr('Open now'),
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: colors.success),
                            ),
                            if (details.isNotEmpty) const TextSpan(text: '  ·  '),
                          ],
                          TextSpan(text: details),
                        ]),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: grey,
                      ),
                      if (tags.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(spacing: 8, runSpacing: 8, children: tags),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (busy)
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                else if (row.open)
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: colors.accent,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(AppIcons.check,
                        size: 17, color: Colors.white),
                  )
                else
                  Icon(AppIcons.forward, color: colors.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Add a business" inside a dashed outline.
class _AddBusinessBox extends StatelessWidget {
  final VoidCallback? onTap;

  const _AddBusinessBox({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return CustomPaint(
      foregroundPainter: _DashedBorder(color: colors.accent, radius: 16),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('add-business'),
          onTap: onTap,
          child: SizedBox(
            height: 76,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(AppIcons.add, size: 20, color: colors.accent),
                const SizedBox(width: 8),
                Text(tr('Add a business'),
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.accent)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  final Color color;
  final double radius;

  const _DashedBorder({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.8), Radius.circular(radius)));
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 10) {
        canvas.drawPath(metric.extractPath(d, d + 6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) =>
      old.color != color || old.radius != radius;
}
