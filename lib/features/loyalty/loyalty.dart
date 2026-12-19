import 'dart:math';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/data/day_box.dart';
import '../customers/domain/customer.dart';
import '../product/domain/entities/product.dart';
import '../safety/activity_log.dart';
import '../sales/domain/entities/sale_points.dart';
import '../sales/domain/entities/sale_transaction.dart';
import '../staff/staff.dart';

/// How customers get points and what a point is worth.
class LoyaltyRules extends Equatable {
  final bool on;

  /// Money spent for one point.
  final double spend;

  /// Money off for one point.
  final double value;

  /// Points a customer needs before they can use any.
  final int minimum;

  /// Whether Pay later sales give points too.
  final bool onCredit;

  const LoyaltyRules({
    this.on = false,
    this.spend = 1000,
    this.value = 10,
    this.minimum = 0,
    this.onCredit = false,
  });

  /// What a customer gets back of what they spend, e.g. 0.01 for 1%.
  double get rate => spend > 0 ? value / spend : 0;

  /// Points for [paid] spent on items (after discounts, without delivery).
  int pointsFor(double paid, String method) {
    if (!on || spend <= 0 || paid <= 0) return 0;
    if (method == SaleTransaction.payLater && !onCredit) return 0;
    // A hair over, so 3 × 0.1 style sums don't lose a point.
    return (paid / spend + 1e-9).floor();
  }

  double worth(int points) => roundMoney(points * value);

  /// The most points that can go towards [payable].
  int usable(int balance, double payable) {
    if (!on || value <= 0 || balance <= 0 || balance < minimum) return 0;
    if (payable <= 0) return 0;
    return min(balance, (payable / value - 1e-9).ceil());
  }

  LoyaltyRules copyWith({
    bool? on,
    double? spend,
    double? value,
    int? minimum,
    bool? onCredit,
  }) =>
      LoyaltyRules(
        on: on ?? this.on,
        spend: spend ?? this.spend,
        value: value ?? this.value,
        minimum: minimum ?? this.minimum,
        onCredit: onCredit ?? this.onCredit,
      );

  Map<String, dynamic> toMap() => {
        'on': on,
        'spend': spend,
        'value': value,
        'minimum': minimum,
        'on_credit': onCredit,
      };

  factory LoyaltyRules.fromMap(Map map) => LoyaltyRules(
        on: map['on'] == true,
        spend: (map['spend'] as num?)?.toDouble() ?? 1000,
        value: (map['value'] as num?)?.toDouble() ?? 10,
        minimum: (map['minimum'] as num?)?.round() ?? 0,
        onCredit: map['on_credit'] == true,
      );

  @override
  List<Object?> get props => [on, spend, value, minimum, onCredit];
}

/// Points given or taken by hand: a welcome gift, a correction.
class PointEntry extends Equatable {
  final String id;
  final String customerId;

  /// Below zero when taken off.
  final int points;
  final String note;
  final DateTime time;
  final String byName;

  const PointEntry({
    required this.id,
    required this.customerId,
    required this.points,
    this.note = '',
    required this.time,
    this.byName = '',
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'customer_id': customerId,
        'points': points,
        'note': note,
        'at': time.millisecondsSinceEpoch,
        'by': byName,
      };

  factory PointEntry.fromMap(Map map) => PointEntry(
        id: '${map['id']}',
        customerId: '${map['customer_id'] ?? ''}',
        points: (map['points'] as num?)?.round() ?? 0,
        note: '${map['note'] ?? ''}',
        time: DateTime.fromMillisecondsSinceEpoch(
            (map['at'] as num?)?.toInt() ?? 0),
        byName: '${map['by'] ?? ''}',
      );

  @override
  List<Object?> get props => [id, customerId, points, note, time, byName];
}

/// The loyalty rules and points given by hand, in the day book box under
/// `l:` (synced as `loyalty`). Points from sales are on the sales.
abstract final class LoyaltyStore {
  static const prefix = 'l:';
  static const _rulesKey = '${prefix}rules';

  static Listenable get changes => DayBox.changes;

  static LoyaltyRules get rules {
    final map = DayBox.get(_rulesKey);
    return map == null ? const LoyaltyRules() : LoyaltyRules.fromMap(map);
  }

  static Future<void> saveRules(LoyaltyRules rules) async {
    final old = LoyaltyStore.rules;
    if (old == rules) return;
    await DayBox.put(_rulesKey, {'id': 'rules', ...rules.toMap()});
    await ActivityLog.add(ActivityKind.loyaltyChanged, changes: [
      if (old.on != rules.on)
        (
          field: 'Loyalty points',
          from: old.on ? 'On' : 'Off',
          to: rules.on ? 'On' : 'Off'
        ),
      if (old.spend != rules.spend)
        (field: 'Spend for 1 point', from: old.spend, to: rules.spend),
      if (old.value != rules.value)
        (field: '1 point is worth', from: old.value, to: rules.value),
      if (old.minimum != rules.minimum)
        (
          field: 'Points needed before using them',
          from: old.minimum,
          to: rules.minimum
        ),
      if (old.onCredit != rules.onCredit)
        (
          field: 'Points on Pay later sales',
          from: old.onCredit ? 'On' : 'Off',
          to: rules.onCredit ? 'On' : 'Off'
        ),
    ]);
  }

  static List<PointEntry> entries() => [
        for (final map in DayBox.all(prefix))
          if (map['id'] != 'rules') PointEntry.fromMap(map),
      ]..sort((a, b) => b.time.compareTo(a.time));

  static Future<PointEntry> give(Customer customer, int points,
      {String note = '', DateTime? time}) async {
    final entry = PointEntry(
      id: const Uuid().v4(),
      customerId: customer.id,
      points: points,
      note: note.trim(),
      time: time ?? DateTime.now(),
      byName: StaffSession.instance.current?.name ?? '',
    );
    await DayBox.put('$prefix${entry.id}', entry.toMap());
    await ActivityLog.add(
      points >= 0 ? ActivityKind.pointsGiven : ActivityKind.pointsTaken,
      subject: customer.name,
      changes: [(field: 'Points', from: null, to: points)],
      note: entry.note,
    );
    return entry;
  }

  /// Each customer's points, by customer id.
  static Map<String, int> balances(
      Iterable<SaleTransaction> sales, Iterable<PointEntry> entries) {
    final result = <String, int>{};
    void add(String id, int points) => result[id] = (result[id] ?? 0) + points;
    for (final s in sales) {
      final id = s.customerId, p = s.points;
      if (id != null && p != null) add(id, p.change);
    }
    for (final e in entries) {
      add(e.customerId, e.points);
    }
    return result;
  }

  static int balanceOf(String customerId, Iterable<SaleTransaction> sales) =>
      balances(
        sales.where((s) => s.customerId == customerId),
        entries().where((e) => e.customerId == customerId),
      )[customerId] ??
      0;
}

/// The points part of a return: the same share of what the sale gave and
/// used as the share of the goods that came back.
///
/// [before] and [after] are the shares returned so far, 0 to 1, so
/// several small returns add up to exactly the whole.
SalePoints? returnedPoints(SalePoints? points, double before, double after) {
  if (points == null) return null;
  int part(int n) => (n * after).round() - (n * before).round();
  final back = SalePoints(
    earned: -part(points.earned),
    used: -part(points.used),
    value: -roundMoney(
        roundMoney(points.value * after) - roundMoney(points.value * before)),
  );
  return back.isEmpty ? null : back;
}
