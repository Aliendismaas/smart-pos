import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';

import '../../core/data/hive_database.dart';
import '../../core/l10n/l10n.dart';
import '../../core/utils/money.dart';
import '../../core/utils/qty.dart';
import '../customers/domain/customer.dart';
import '../customers/presentation/customers_cubit.dart';
import '../expenses/domain/entities/expense.dart';
import '../expenses/presentation/bloc/expense_bloc.dart';
import '../expenses/presentation/pages/expense_list_page.dart';
import '../inventory/domain/expiry.dart';
import '../inventory/domain/purchase_order.dart';
import '../inventory/presentation/inventory_cubit.dart';
import '../inventory/presentation/widgets/expiry_widgets.dart';
import '../product/domain/entities/product.dart';
import '../product/presentation/bloc/product_bloc.dart';
import '../sales/presentation/bloc/sales_bloc.dart';
import '../staff/staff.dart';

/// Things the app can remind about.
enum ReminderKind {
  debts('Customers who owe you', Icons.people_alt_outlined, null),
  stock('Stock running out', Icons.inventory_2_outlined, null),
  expiry('Expiry dates', Icons.event_busy_outlined, Permission.manageStock),
  orders('Orders arriving', Icons.local_shipping_outlined,
      Permission.manageStock),
  expenses('Monthly expenses', Icons.account_balance_wallet_outlined,
      Permission.manageExpenses);

  final String _label;
  final IconData icon;

  /// Who may see these; null for everyone.
  final Permission? permission;

  const ReminderKind(this._label, this.icon, this.permission);

  String get label => tr(_label);

  bool get allowed =>
      permission == null || StaffSession.instance.can(permission!);
}

/// When this phone reminds, and about what. Kept on the phone: the owner
/// may want reminders on theirs and not on the till.
class ReminderSettings extends Equatable {
  static const key = 'reminders';
  static const debtChoices = [3, 7, 14, 30];

  final bool on;
  final int hour;
  final int minute;
  final Set<ReminderKind> off;

  /// Debts are mentioned once they are this many days old, unless the
  /// customer promised a day.
  final int debtDays;

  const ReminderSettings({
    this.on = false,
    this.hour = 8,
    this.minute = 0,
    this.off = const {},
    this.debtDays = 7,
  });

  static ReminderSettings _memory = const ReminderSettings();

  static Box? get _box => HiveDatabase.isOpen(HiveDatabase.settingsBoxName)
      ? HiveDatabase.settingsBox
      : null;

  static final ValueNotifier<int> _version = ValueNotifier(0);

  static Listenable get changes => _version;

  @visibleForTesting
  static void clearMemory() => _memory = const ReminderSettings();

  static ReminderSettings get current {
    final box = _box;
    if (box == null) return _memory;
    final map = box.get(key);
    if (map is! Map) return const ReminderSettings();
    final off = map['off'];
    return ReminderSettings(
      on: map['on'] == true,
      hour: (map['hour'] as num?)?.toInt() ?? 8,
      minute: (map['minute'] as num?)?.toInt() ?? 0,
      off: {
        if (off is List)
          for (final k in ReminderKind.values)
            if (off.contains(k.name)) k,
      },
      debtDays: (map['debt_days'] as num?)?.toInt() ?? 7,
    );
  }

  Future<void> save() async {
    _memory = this;
    await _box?.put(key, {
      'on': on,
      'hour': hour,
      'minute': minute,
      'off': [for (final k in off) k.name],
      'debt_days': debtDays,
    });
    _version.value++;
  }

  ReminderSettings copyWith({
    bool? on,
    int? hour,
    int? minute,
    Set<ReminderKind>? off,
    int? debtDays,
  }) =>
      ReminderSettings(
        on: on ?? this.on,
        hour: hour ?? this.hour,
        minute: minute ?? this.minute,
        off: off ?? this.off,
        debtDays: debtDays ?? this.debtDays,
      );

  @override
  List<Object?> get props => [on, hour, minute, off, debtDays];
}

/// One thing to look at.
class ReminderItem {
  final ReminderKind kind;
  final String title;
  final String detail;

  /// The screen that deals with it.
  final String route;

  /// Already late: shown in red.
  final bool urgent;

  /// Who owes, for the WhatsApp button.
  final CustomerAccount? account;

  const ReminderItem({
    required this.kind,
    required this.title,
    required this.detail,
    required this.route,
    this.urgent = false,
    this.account,
  });
}

/// Everything reminders are worked out from.
class ReminderData {
  final Map<String, CustomerAccount> accounts;
  final List<Product> products;
  final ExpiryBook expiry;
  final List<OrderProgress> orders;
  final List<Expense> expenses;
  final int expiryDays;

  const ReminderData({
    this.accounts = const {},
    this.products = const [],
    this.expiry = ExpiryBook.empty,
    this.orders = const [],
    this.expenses = const [],
    this.expiryDays = 30,
  });

  /// What the app has loaded now. With [listen] the widget rebuilds when
  /// any of it changes.
  factory ReminderData.of(BuildContext context, {bool listen = true}) {
    T? find<T extends BlocBase<Object?>>() =>
        listen ? context.watch<T?>() : context.read<T?>();
    final customers = find<CustomersCubit>()?.state;
    final sales =
        find<SalesBloc>()?.state.queries.withCustomer() ?? const [];
    final inventory = find<InventoryCubit>()?.state;
    return ReminderData(
      accounts: customers == null
          ? const {}
          : CustomerAccount.build(
              customers.customers, customers.payments, sales),
      products: find<ProductBloc>()?.state.products ?? const [],
      expiry: expiryBook(context, listen: listen),
      orders: [
        if (inventory != null)
          for (final o in inventory.orders) inventory.progress(o),
      ],
      expenses: find<ExpenseBloc>()?.state.allExpenses ?? const [],
      expiryDays: ExpiryWarning.days,
    );
  }

  /// What needs attention on [day], for the kinds that are on. Stock and
  /// debts are taken as they are now; dates are compared with [day].
  List<ReminderItem> on(DateTime day, ReminderSettings settings) => [
        for (final kind in ReminderKind.values)
          if (!settings.off.contains(kind)) ...of(kind, day, settings),
      ];

  List<ReminderItem> of(
      ReminderKind kind, DateTime time, ReminderSettings settings) {
    final day = DateTime(time.year, time.month, time.day);
    return switch (kind) {
      ReminderKind.debts => _debts(day, settings.debtDays),
      ReminderKind.stock => _stock(),
      ReminderKind.expiry => _expiry(day),
      ReminderKind.orders => _orders(day),
      ReminderKind.expenses => [
          for (final e in dueThisMonth(expenses, day))
            ReminderItem(
              kind: kind,
              title: e.title.trim().isEmpty ? trData(e.category) : e.title,
              detail: tr('{amount} last month, not added yet',
                  {'amount': formatTzs(e.amount)}),
              route: '/expenses',
            ),
        ],
    };
  }

  List<ReminderItem> _debts(DateTime day, int after) {
    final due = <(DateTime, ReminderItem)>[];
    for (final a in accounts.values) {
      final since = a.owingSince;
      if (since == null) continue;
      final promise = a.promise;
      final days = daysLeft(day, since);
      if (promise == null ? days < after : promise.isAfter(day)) continue;
      final owes = tr('Owes {amount}', {'amount': formatTzs(a.balance)});
      final when = promise == null
          ? trn(days, 'for {n} day', 'for {n} days')
          : daysLeft(promise, day) == 0
              ? tr('promised to pay today')
              : tr('promised to pay on {date}',
                  {'date': DateFormat('d MMM').format(promise)});
      due.add((
        promise ?? since,
        ReminderItem(
          kind: ReminderKind.debts,
          title: a.customer.name,
          detail: '$owes · $when',
          route: '/customers/${a.customer.id}',
          urgent: promise != null && promise.isBefore(day),
          account: a,
        ),
      ));
    }
    due.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final (_, item) in due) item];
  }

  List<ReminderItem> _stock() {
    final low = products.where((p) => p.isOutOfStock || p.isLowStock).toList()
      ..sort((a, b) {
        final out = (b.isOutOfStock ? 1 : 0) - (a.isOutOfStock ? 1 : 0);
        return out != 0
            ? out
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return [
      for (final p in low)
        ReminderItem(
          kind: ReminderKind.stock,
          title: p.name,
          detail: p.isOutOfStock
              ? tr('Out of stock')
              : tr('{stock} left', {'stock': qtyWithUnit(p.stock, p.unit)}),
          route: '/products?filter=restock',
          urgent: p.isOutOfStock,
        ),
    ];
  }

  List<ReminderItem> _expiry(DateTime day) => [
        for (final l in [...expiry.expired(day), ...expiry.soon(day, expiryDays)])
          ReminderItem(
            kind: ReminderKind.expiry,
            title: l.product.name,
            detail: '${expiryIn(l.batch.expiry, day)} · '
                '${qtyWithUnit(l.batch.quantity, l.product.unit)}',
            route: '/inventory/expiry',
            urgent: l.batch.isExpired(day),
          ),
      ];

  List<ReminderItem> _orders(DateTime day) {
    final due = [
      for (final o in orders)
        if (o.status(now: day).isOpen)
          if (o.order.expected case final DateTime at when !at.isAfter(day))
            (o.order, at),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    return [
      for (final (order, at) in due)
        ReminderItem(
          kind: ReminderKind.orders,
          title: order.supplierName.trim().isEmpty
              ? order.number
              : order.supplierName,
          detail: daysLeft(at, day) == 0
              ? tr('{number} should arrive today', {'number': order.number})
              : tr('{number} should have come on {date}', {
                  'number': order.number,
                  'date': DateFormat('d MMM').format(at),
                }),
          route: '/inventory/orders/${order.id}',
          urgent: at.isBefore(day),
        ),
    ];
  }
}

/// What the phone's notification says.
class ReminderNote extends Equatable {
  final DateTime at;
  final String title;

  /// One line for each kind.
  final List<String> lines;

  const ReminderNote({
    required this.at,
    required this.title,
    required this.lines,
  });

  /// The note for [items] at [at]; null when there is nothing to say. It
  /// can show on a locked phone, so nobody who owes money is named.
  static ReminderNote? of(DateTime at, List<ReminderItem> items) {
    final lines = [
      for (final kind in ReminderKind.values)
        if (items.where((i) => i.kind == kind).toList() case final List<ReminderItem> of
            when of.isNotEmpty)
          _line(kind, of),
    ];
    return lines.isEmpty
        ? null
        : ReminderNote(
            at: at, title: tr('For your shop today'), lines: lines);
  }

  static String _line(ReminderKind kind, List<ReminderItem> items) {
    final n = items.length;
    return switch (kind) {
      ReminderKind.debts => trn(
            n,
            '{n} customer to ask for payment: {amount}',
            '{n} customers to ask for payment: {amount}', {
          'amount': formatTzs(items.fold<double>(
              0, (sum, i) => sum + (i.account?.balance ?? 0))),
        }),
      ReminderKind.stock => trn(n, '{n} product needs restocking',
          '{n} products need restocking'),
      ReminderKind.expiry => trn(n, '{n} batch expired or expires soon',
          '{n} batches expired or expire soon'),
      ReminderKind.orders =>
        trn(n, '{n} order should arrive', '{n} orders should arrive'),
      ReminderKind.expenses => trn(n, '{n} monthly expense to add',
          '{n} monthly expenses to add'),
    };
  }

  @override
  List<Object?> get props => [at, title, lines];
}
