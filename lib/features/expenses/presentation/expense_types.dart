import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/data/hive_database.dart';
import '../../../core/services/sync_service.dart';
import '../../../core/sync/sync_collections.dart';
import '../domain/entities/expense.dart';
import '../../../core/l10n/l10n.dart';

/// What money was spent on ("Spent on"), with an icon.
class ExpenseType {
  final String name;
  final IconData icon;

  const ExpenseType(this.name, this.icon);
}

class ExpenseTypes {
  ExpenseTypes._();

  static const defaults = [
    ExpenseType('Rent', Icons.home_outlined),
    ExpenseType('Salary', Icons.people_alt_outlined),
    ExpenseType('Electricity', Icons.bolt_rounded),
    ExpenseType('Water', Icons.water_drop_outlined),
    ExpenseType('Transport', Icons.local_shipping_outlined),
    ExpenseType('Tea & snacks', Icons.coffee_outlined),
    ExpenseType('Repairs', Icons.build_outlined),
    ExpenseType('Phone & internet', Icons.wifi_rounded),
    ExpenseType('Packaging', Icons.inventory_2_outlined),
    ExpenseType('Taxes & licences', Icons.account_balance_outlined),
    ExpenseType('Bank & mobile fees', Icons.receipt_long_outlined),
    ExpenseType('Cleaning', Icons.cleaning_services_outlined),
    ExpenseType('Other', Icons.more_horiz_rounded),
  ];

  /// Categories used by older versions of the app.
  static const _legacyIcons = {
    'salaries': Icons.people_alt_outlined,
    'utilities': Icons.bolt_rounded,
    'inventory': Icons.inventory_2_outlined,
    'marketing': Icons.campaign_outlined,
  };

  static const _key = 'expense_types';
  static final List<String> _memory = [];

  static Box? get _box => HiveDatabase.isOpen(HiveDatabase.settingsBoxName)
      ? HiveDatabase.box(HiveDatabase.settingsBoxName)
      : null;

  static IconData iconFor(String name) {
    final lower = name.trim().toLowerCase();
    for (final t in defaults) {
      if (t.name.toLowerCase() == lower) return t.icon;
    }
    return _legacyIcons[lower] ?? Icons.receipt_long_outlined;
  }

  static List<String> _custom() {
    final stored = _box?.get(_key);
    if (stored is List) return stored.whereType<String>().toList();
    return List.of(_memory);
  }

  /// Built-in types, the shop's own, then any other type used on
  /// [expenses] (e.g. from an older version).
  static List<ExpenseType> all([List<Expense> expenses = const []]) {
    final seen = <String>{};
    final result = <ExpenseType>[];
    void add(String name) {
      final clean = name.trim();
      if (clean.isEmpty || !seen.add(clean.toLowerCase())) return;
      result.add(ExpenseType(clean, iconFor(clean)));
    }

    for (final t in defaults) {
      add(t.name);
    }
    _custom().forEach(add);
    for (final e in expenses) {
      add(e.category);
    }
    return result;
  }

  static Future<void> add(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    final list = _custom();
    if (list.any((n) => n.toLowerCase() == clean.toLowerCase())) return;
    list.add(clean);
    final box = _box;
    if (box == null) {
      _memory
        ..clear()
        ..addAll(list);
    } else {
      await box.put(_key, list);
      await SyncService.record(
          'settings', _key, SettingsListSync.toSync(_key, list));
    }
  }
}

/// Payment methods for expenses: stored value and label.
const expensePaidBy = [
  ('Cash', 'Cash'),
  ('Mobile Money', 'Mobile money'),
  ('Card', 'Card'),
  ('Bank transfer', 'Bank'),
];

String paidByLabel(String value) => switch (value) {
      'Mobile Money' => tr('Mobile money'),
      'Bank transfer' => tr('Bank'),
      _ => trData(value),
    };
