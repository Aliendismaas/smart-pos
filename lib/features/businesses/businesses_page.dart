import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/data/businesses.dart';
import '../../core/l10n/l10n.dart';
import '../../core/services/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../inventory/presentation/widgets/inventory_widgets.dart';
import '../subscription/subscription.dart';
import '../subscription/subscription_banner.dart';
import 'business_choice.dart';
import '../desktop/desktop_frame.dart';
import '../desktop/widgets/page_header.dart';

part 'businesses_desktop.dart';

/// The owner's businesses: switch between them or add one.
/// Route: /businesses.
class BusinessesPage extends StatefulWidget implements DesktopLayout {
  const BusinessesPage({super.key});

  @override
  State<BusinessesPage> createState() => _BusinessesPageState();
}

/// A business on this phone, on the account, or both.
class _Row {
  final PhoneBusiness? phone;
  final OwnedBusiness? online;

  const _Row(this.phone, this.online);

  String get name => phone?.name ?? online!.name;
  String? get code => online?.code ?? phone?.code;
  bool get open => phone != null && phone!.key == Businesses.currentKey;
}

class _BusinessesPageState extends State<BusinessesPage> {
  List<OwnedBusiness> _online = const [];
  bool _loading = false;
  String? _problem;

  /// The business being opened.
  String? _opening;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!SyncService.isConnected) return;
    setState(() => _loading = true);
    final (:result, :list) = await SyncService.businesses();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _problem = result.success ? null : result.message;
      if (result.success) _online = list;
    });
  }

  List<_Row> get _rows {
    final phone = Businesses.all;
    final here = {for (final b in phone) b.shopId};
    return [
      for (final b in phone)
        _Row(b, _online.where((o) => o.id == b.shopId).firstOrNull),
      for (final o in _online)
        if (!here.contains(o.id)) _Row(null, o),
    ];
  }

  Future<void> _tap(_Row row) async {
    if (row.open || _opening != null) return;
    final deleting = row.online?.deleteAfter;
    if (deleting != null) {
      final yes = await showConfirmSheet(
        context: context,
        title: tr('Keep {name}?', {'name': row.name}),
        message: tr(
            'You asked to delete this business and it will be erased on '
            '{date}. Opening it keeps it.',
            {'date': DateFormat('d MMM y').format(deleting)}),
        actionLabel: tr('Keep and open'),
        actionStyle: AppButtonStyle.primary,
        keepLabel: tr('Not now'),
      );
      if (!yes || !mounted) return;
    }
    if (!await leaveCart(context) || !mounted) return;

    final phone = row.phone;
    final online = row.online;
    setState(() {
      _opening = row.name;
      _problem = null;
    });
    if (online != null &&
        (phone == null || !phone.signedIn || deleting != null)) {
      final result = await SyncService.openBusiness(online.id);
      if (!mounted) return;
      setState(() {
        _opening = null;
        if (!result.success) _problem = result.message;
      });
    } else {
      await Businesses.open(phone!.key, name: phone.name);
      if (mounted) setState(() => _opening = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopBusinesses(this);
    final colors = PosColors.of(context);
    final rows = _rows;
    return Scaffold(
      backgroundColor: colors.panel,
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: AppButton(
            key: const ValueKey('add-business'),
            label: tr('Add a business'),
            icon: Icons.add_business_outlined,
            onPressed:
                _opening != null ? null : () => context.push('/businesses/new'),
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: tr('My businesses')),
            SizedBox(
              height: 3,
              child:
                  _loading ? const LinearProgressIndicator(minHeight: 3) : null,
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    Text(
                      tr('Each business keeps its own products, sales, staff '
                          'and reports. Tap one to open it.'),
                      style: TextStyle(
                          fontSize: 15,
                          height: 1.4,
                          color: colors.textSecondary),
                    ),
                    const SizedBox(height: 16),
                    if (_problem case final String problem
                        when problem.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: colors.warningSoft,
                          borderRadius: BorderRadius.circular(AppRadius.tile),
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
                      _BusinessCard(
                        row: row,
                        busy: _opening == row.name,
                        onTap: () => _tap(row),
                      ),
                      const SizedBox(height: 12),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      tr('Every business has its own free trial and is paid '
                          'for on its own.'),
                      style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BusinessCard extends StatelessWidget {
  final _Row row;
  final bool busy;
  final VoidCallback onTap;

  const _BusinessCard({
    required this.row,
    required this.busy,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final details = _details(row);
    final stopped = _stopped(row);
    final tags = _tags(colors, row);

    return Semantics(
      selected: row.open,
      button: !row.open,
      child: Material(
        color: colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(
            color: row.open ? AppTheme.primaryColor : colors.border,
            width: row.open ? 1.6 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('business-${row.name}'),
          onTap: row.open ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                LetterAvatar(text: row.name, size: 48),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      if (details.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          details,
                          style: TextStyle(
                              fontSize: 13.5,
                              height: 1.3,
                              color: stopped
                                  ? colors.danger
                                  : colors.textSecondary),
                        ),
                      ],
                      if (tags.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(spacing: 8, runSpacing: 8, children: tags),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (busy)
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                else if (!row.open)
                  Icon(Icons.chevron_right_rounded, color: colors.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The business's code and subscription, one per line.
String _details(_Row row) {
  final online = row.online;
  // The open one knows its own subscription, also offline.
  final status = row.open
      ? subscriptionSummary(SubscriptionStore.current.value)
      : online == null || online.deleteAfter != null
          ? ''
          : businessStatus(online);
  return [
    if (row.code case final String code when code.isNotEmpty) code,
    if (status.isNotEmpty) status,
  ].join('\n');
}

/// Its subscription has run out: shown in red.
bool _stopped(_Row row) {
  final online = row.online;
  return online != null &&
      const {'grace', 'expired', 'suspended'}.contains(online.status);
}

/// Open now, signed out, being deleted, changes not sent.
List<Widget> _tags(PosColors colors, _Row row) {
  final online = row.online;
  final waiting = row.phone?.waiting ?? 0;
    return [
      if (row.open)
        StatusTag(
          label: tr('Open now'),
          icon: Icons.check_circle_rounded,
          color: colors.success,
          background: colors.successSoft,
        ),
      if (online?.deleteAfter case final DateTime date)
        StatusTag(
          label: tr(
              'Deletion: {date}', {'date': DateFormat('d MMM').format(date)}),
          icon: Icons.delete_outline_rounded,
          color: colors.danger,
          background: colors.dangerSoft,
        ),
      if (row.phone == null)
        StatusTag(
          label: tr('Not on this phone'),
          icon: Icons.cloud_download_outlined,
          color: colors.accent,
          background: colors.accentSoft,
        )
      else if (!row.phone!.signedIn)
        StatusTag(
          label: tr('Signed out'),
          icon: Icons.logout_rounded,
          color: colors.warning,
          background: colors.warningSoft,
        ),
      if (!row.open && waiting > 0)
        StatusTag(
          label: trn(waiting, '{n} change not sent', '{n} changes not sent'),
          icon: Icons.outbox_outlined,
          color: colors.warning,
          background: colors.warningSoft,
        ),
    ];
}
