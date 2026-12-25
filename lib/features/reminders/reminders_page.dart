import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils/go_back.dart';
import '../../core/utils/on_web.dart';
import '../../core/l10n/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../customers/debt_reminder.dart';
import '../inventory/presentation/widgets/expiry_widgets.dart';
import '../inventory/presentation/widgets/inventory_widgets.dart';
import '../inventory/presentation/widgets/stock_ui.dart';
import '../shop/domain/entities/shop.dart';
import '../shop/presentation/bloc/shop_bloc.dart';
import '../staff/staff.dart';
import 'reminder_service.dart';
import 'reminders.dart';
import '../desktop/desktop_frame.dart';
import '../desktop/widgets/page_header.dart';
import '../desktop/widgets/table_parts.dart';

part 'reminders_desktop.dart';
part 'reminder_settings_desktop.dart';

/// What the signed-in person should look at now, for lists and badges.
List<ReminderItem> remindersNow(BuildContext context,
    {DateTime? now, bool listen = true}) {
  final data = ReminderData.of(context, listen: listen);
  final settings = ReminderSettings.current;
  return [
    for (final kind in ReminderKind.values)
      if (kind.allowed && !settings.off.contains(kind))
        ...data.of(kind, now ?? ReminderService.now(), settings),
  ];
}

/// Turns the daily notification on, after asking the phone's permission.
Future<void> turnOnReminders(BuildContext context) async {
  final data = ReminderData.of(context, listen: false);
  var allowed = false;
  try {
    allowed = await ReminderService.notifier.ask();
  } catch (e) {
    debugPrint('Notifications are not available: $e');
  }
  if (!allowed) {
    if (!context.mounted) return;
    final open = await showConfirmSheet(
      context: context,
      title: tr('Notifications are blocked'),
      message: tr('Allow notifications for Trezora in the phone\'s '
          'settings, then turn reminders on again.'),
      actionLabel: tr('Open settings'),
      keepLabel: tr('Not now'),
    );
    if (open) {
      await AppSettings.openAppSettings(type: AppSettingsType.notification);
    }
    return;
  }
  final settings = ReminderSettings.current.copyWith(on: true);
  await settings.save();
  await ReminderService.refresh(data);
  if (context.mounted) {
    showStockMessage(
        context,
        tr('Reminders come every day at {time}',
            {'time': timeLabel(settings.hour, settings.minute)}));
  }
}

String timeLabel(int hour, int minute) =>
    '${'$hour'.padLeft(2, '0')}:${'$minute'.padLeft(2, '0')}';

/// Today's reminders. Route: /reminders.
class RemindersPage extends StatelessWidget implements DesktopLayout {
  static const _most = 6;

  /// Fixed clock for tests.
  final DateTime? now;

  const RemindersPage({super.key, this.now});

  bool get _canChange => StaffSession.instance.can(Permission.manageStock);

  Future<void> _remind(BuildContext context, ReminderItem item) async {
    final state = context.read<ShopBloc>().state;
    final ok = await DebtReminder.send(
        item.account!, state is ShopLoaded ? state.shop : const Shop());
    if (!ok && context.mounted) {
      showStockMessage(context, tr('Could not open WhatsApp'), error: true);
    }
  }

  void _open(BuildContext context, String route) =>
      // Products is a tab; the rest open on top.
      route.startsWith('/products')
          ? context.go(route)
          : context.push(route);

  static String _allRoute(ReminderKind kind) => switch (kind) {
        ReminderKind.debts => '/customers',
        ReminderKind.stock => '/products?filter=restock',
        ReminderKind.expiry => '/inventory/expiry',
        ReminderKind.orders => '/inventory/orders',
        ReminderKind.expenses => '/expenses',
      };

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopReminders(this);
    final colors = PosColors.of(context);
    // Loads the shop if nothing has yet: messages are sent in its name.
    context.watch<ShopBloc>();
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: ReminderSettings.changes,
          builder: (context, _) {
            final items = remindersNow(context, now: now);
            return Column(
              children: [
                InventoryHeader(title: tr('Reminders'), actions: [
                  if (_canChange)
                    HeaderAction(
                      icon: Icons.tune_rounded,
                      tooltip: tr('Reminder settings'),
                      onPressed: () => context.push('/reminders/settings'),
                    ),
                ]),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(AppSpacing.lg, 4,
                        AppSpacing.lg, MediaQuery.paddingOf(context).bottom + 24),
                    children: [
                      if (_canChange && !ReminderSettings.current.on && !onComputer)
                        _TurnOnCard(onTap: () => turnOnReminders(context)),
                      if (items.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.md),
                          child: SectionCard(
                            child: EmptyState(
                              icon: Icons.check_circle_outline_rounded,
                              title: tr('Nothing to do now'),
                              message: tr('Debts, low stock and expiry dates '
                                  'show here when they need you.'),
                            ),
                          ),
                        ),
                      for (final kind in ReminderKind.values)
                        ..._section(context, colors, kind, [
                          for (final i in items)
                            if (i.kind == kind) i,
                        ]),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  List<Widget> _section(BuildContext context, PosColors colors,
      ReminderKind kind, List<ReminderItem> items) {
    if (items.isEmpty) return const [];
    final more = items.length - _most;
    return [
      SectionTitle(kind.label),
      MenuGroup(children: [
        for (final item in items.take(_most))
          MenuTile(
            icon: kind.icon,
            title: item.title,
            subtitle: item.detail,
            iconColor: item.urgent ? colors.danger : colors.warning,
            iconBackground: item.urgent ? colors.dangerSoft : colors.warningSoft,
            trailing: item.account == null
                ? null
                : IconButton(
                    tooltip: tr('Remind on WhatsApp'),
                    onPressed: () => _remind(context, item),
                    icon: Icon(Icons.chat_outlined, color: colors.success),
                  ),
            onTap: () => _open(context, item.route),
          ),
        if (more > 0)
          MenuTile(
            icon: Icons.more_horiz_rounded,
            title: tr('{n} more', {'n': more}),
            onTap: () => _open(context, _allRoute(kind)),
          ),
      ]),
    ];
  }
}

class _TurnOnCard extends StatelessWidget {
  final VoidCallback onTap;

  const _TurnOnCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const IconChip(icon: Icons.notifications_active_outlined),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  tr('Get this list on your phone every morning'),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          AppButton(
            key: const ValueKey('reminders-turn-on'),
            label: tr('Turn on reminders'),
            icon: Icons.check_rounded,
            onPressed: onTap,
          ),
        ],
      ),
    );
  }
}

/// When to remind and about what. Route: /reminders/settings.
class ReminderSettingsPage extends StatefulWidget implements DesktopLayout {
  const ReminderSettingsPage({super.key});

  @override
  State<ReminderSettingsPage> createState() => _ReminderSettingsPageState();
}

class _ReminderSettingsPageState extends State<ReminderSettingsPage> {
  ReminderSettings get _settings => ReminderSettings.current;

  Future<void> _save(ReminderSettings settings) async {
    final data = ReminderData.of(context, listen: false);
    await settings.save();
    if (mounted) setState(() {});
    await ReminderService.refresh(data);
  }

  Future<void> _turn(bool on) async {
    if (on) {
      await turnOnReminders(context);
      if (mounted) setState(() {});
    } else {
      await _save(_settings.copyWith(on: false));
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _settings.hour, minute: _settings.minute),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked != null) {
      await _save(
          _settings.copyWith(hour: picked.hour, minute: picked.minute));
    }
  }

  Future<void> _pickDebtDays() async {
    final days = await _pickDays(tr('Remind about a debt after'),
        ReminderSettings.debtChoices, _settings.debtDays);
    if (days != null) await _save(_settings.copyWith(debtDays: days));
  }

  Future<void> _pickExpiryDays() async {
    final days = await _pickDays(
        tr('Warn before the date'), ExpiryWarning.choices, ExpiryWarning.days);
    if (days != null) await _setExpiryDays(days);
  }

  Future<void> _setExpiryDays(int days) async {
    await ExpiryWarning.save(days);
    if (mounted) await _save(_settings);
  }

  Future<int?> _pickDays(String title, List<int> choices, int selected) =>
      showAppPickerSheet<int>(
        context: context,
        title: title,
        selected: selected,
        options: [
          for (final d in choices) PickerOption(d, trn(d, '{n} day', '{n} days')),
        ],
      );

  Future<void> _test() async {
    final data = ReminderData.of(context, listen: false);
    final now = ReminderService.now();
    final note = ReminderNote.of(now, data.on(now, _settings)) ??
        ReminderNote(
            at: now,
            title: tr('For your shop today'),
            lines: [tr('Nothing to do now')]);
    var ok = false;
    try {
      ok = await ReminderService.notifier.allowed();
      if (ok) await ReminderService.notifier.showNow(note);
    } catch (e) {
      ok = false;
    }
    if (!mounted) return;
    showStockMessage(
        context,
        ok
            ? tr('Sent. Look at the top of your phone.')
            : tr('Notifications are blocked'),
        error: !ok);
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopReminderSettings(this);
    final colors = PosColors.of(context);
    final s = _settings;
    final hint = TextStyle(
        fontSize: 13.5, height: 1.4, color: colors.textSecondary);
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: tr('Reminder settings')),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(AppSpacing.lg, 4, AppSpacing.lg,
                    MediaQuery.paddingOf(context).bottom + 24),
                children: [
                  if (!onComputer)
                    MenuGroup(children: [
                    MenuTile(
                      key: const ValueKey('reminders-on'),
                      icon: Icons.notifications_active_outlined,
                      title: tr('Remind me every day'),
                      subtitle: tr('A notification on this phone'),
                      trailing: Switch(value: s.on, onChanged: _turn),
                      onTap: () => _turn(!s.on),
                    ),
                    MenuTile(
                      key: const ValueKey('reminders-time'),
                      icon: Icons.schedule_rounded,
                      title: tr('Time'),
                      value: timeLabel(s.hour, s.minute),
                      onTap: _pickTime,
                    ),
                  ]),
                  SectionTitle(tr('Remind me about')),
                  MenuGroup(children: [
                    for (final kind in ReminderKind.values)
                      if (kind.allowed)
                        MenuTile(
                          key: ValueKey('reminders-${kind.name}'),
                          icon: kind.icon,
                          title: kind.label,
                          trailing: Switch(
                            value: !s.off.contains(kind),
                            onChanged: (_) => _flip(kind),
                          ),
                          onTap: () => _flip(kind),
                        ),
                  ]),
                  SectionTitle(tr('When')),
                  MenuGroup(children: [
                    MenuTile(
                      key: const ValueKey('reminders-debt-days'),
                      icon: Icons.people_alt_outlined,
                      title: tr('Remind about a debt after'),
                      subtitle: tr('Or on the day they promised to pay'),
                      value: trn(s.debtDays, '{n} day', '{n} days'),
                      onTap: _pickDebtDays,
                    ),
                    MenuTile(
                      icon: Icons.event_busy_outlined,
                      title: tr('Warn before the date'),
                      subtitle: tr('For products with an expiry date'),
                      value: trn(ExpiryWarning.days, '{n} day', '{n} days'),
                      onTap: _pickExpiryDays,
                    ),
                  ]),
                  if (!onComputer) ...[
                    const SizedBox(height: AppSpacing.lg),
                    AppButton(
                      key: const ValueKey('reminders-test'),
                      label: tr('Try it now'),
                      icon: Icons.notifications_none_rounded,
                      style: AppButtonStyle.tonal,
                      onPressed: s.on ? _test : null,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 16, 6, 0),
                      child: Text(
                        tr('Some phones stop apps to save battery. If no '
                            'reminder comes, turn off battery saving for '
                            'Trezora in the phone\'s settings.'),
                        style: hint,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
                      child: Text(
                        tr('Open the app at least once every two weeks to keep '
                            'reminders coming.'),
                        style: hint,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _flip(ReminderKind kind) => _save(_settings.copyWith(off: {
        for (final k in ReminderKind.values)
          if (_settings.off.contains(k) != (k == kind)) k,
      }));
}
