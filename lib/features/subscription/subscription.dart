import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import '../../core/data/hive_database.dart';
import '../../core/l10n/l10n.dart';

/// Where the shop's subscription stands. Same rules as the server's
/// `App\Billing\Subscription`, so the phone can tell offline.
enum SubStatus {
  /// Never paid, free trial not over.
  trial,

  /// Paid, more than [Subscription.soonDays] left.
  active,

  /// Paid, [Subscription.soonDays] or fewer left.
  expiring,

  /// Time is up but still within the grace days: can still sell.
  grace,

  /// Past the grace days: no new sales until the shop pays.
  expired,

  /// Stopped from the dashboard: no new sales.
  suspended;

  String get label => switch (this) {
        trial => tr('Free trial'),
        active => tr('Active'),
        expiring => tr('Ending soon'),
        grace => tr('Time is up'),
        expired => tr('Ended'),
        suspended => tr('Suspended'),
      };

  bool get canSell => this != expired && this != suspended;
}

/// A number to send money to, from the dashboard's settings.
class PayTo {
  final String network;
  final String number;
  final String name;

  const PayTo(this.network, this.number, this.name);
}

/// A payment the shop made, as recorded in the dashboard.
class SubPayment {
  final DateTime paidOn;
  final int amount;
  final int months;
  final String method;
  final String? reference;
  final DateTime periodTo;

  const SubPayment({
    required this.paidOn,
    required this.amount,
    required this.months,
    required this.method,
    this.reference,
    required this.periodTo,
  });
}

/// The shop's plan as the server last sent it (see `/api/subscription`).
class Subscription {
  static const soonDays = 7;

  final String shopCode;
  final String plan;
  final bool onTrial;
  final DateTime? trialEndsAt;
  final DateTime? paidUntil;
  final DateTime? endsAt;
  final int graceDays;
  final bool suspended;
  final String? suspendedReason;
  final DateTime serverTime;
  final String currency;
  final int priceMonth;
  final int? priceYear;
  final List<PayTo> payTo;
  final String whatsapp;
  final String phone;
  final String payNote;
  final List<SubPayment> payments;

  const Subscription({
    required this.shopCode,
    required this.plan,
    required this.onTrial,
    this.trialEndsAt,
    this.paidUntil,
    this.endsAt,
    required this.graceDays,
    required this.suspended,
    this.suspendedReason,
    required this.serverTime,
    required this.currency,
    required this.priceMonth,
    this.priceYear,
    this.payTo = const [],
    this.whatsapp = '',
    this.phone = '',
    this.payNote = '',
    this.payments = const [],
  });

  static DateTime? _date(Object? v) =>
      v is String && v.isNotEmpty ? DateTime.tryParse(v)?.toLocal() : null;

  static int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  /// Null when [json] isn't a subscription.
  static Subscription? fromJson(Object? json) {
    if (json is! Map) return null;
    final serverTime = _date(json['server_time']);
    if (serverTime == null || json['shop_code'] is! String) return null;
    final price = json['price'] is Map ? json['price'] as Map : const {};
    final contact = json['contact'] is Map ? json['contact'] as Map : const {};
    return Subscription(
      shopCode: json['shop_code'] as String,
      plan: '${json['plan'] ?? 'Trezora'}',
      onTrial: json['on_trial'] != false,
      trialEndsAt: _date(json['trial_ends_at']),
      paidUntil: _date(json['paid_until']),
      endsAt: _date(json['ends_at']),
      graceDays: _int(json['grace_days']),
      suspended: json['suspended'] == true,
      suspendedReason: (json['suspended_reason'] as String?)?.trim(),
      serverTime: serverTime,
      currency: '${price['currency'] ?? 'TZS'}',
      priceMonth: _int(price['month']),
      priceYear: price['year'] == null ? null : _int(price['year']),
      payTo: [
        for (final p in (json['pay_to'] as List? ?? const []))
          if (p is Map && '${p['number'] ?? ''}'.trim().isNotEmpty)
            PayTo('${p['network'] ?? ''}', '${p['number']}'.trim(),
                '${p['name'] ?? ''}'.trim()),
      ],
      whatsapp: '${contact['whatsapp'] ?? ''}'.trim(),
      phone: '${contact['phone'] ?? ''}'.trim(),
      payNote: '${json['pay_note'] ?? ''}'.trim(),
      payments: [
        for (final p in (json['payments'] as List? ?? const []))
          if (p is Map && _date(p['paid_on']) != null)
            SubPayment(
              paidOn: _date(p['paid_on'])!,
              amount: _int(p['amount']),
              months: _int(p['months']),
              method: '${p['method'] ?? ''}',
              reference: p['reference'] as String?,
              periodTo: _date(p['period_to']) ?? _date(p['paid_on'])!,
            ),
      ],
    );
  }

  /// 12 months at once: the yearly price, or 12 × the monthly one.
  int get priceForYear => priceYear ?? priceMonth * 12;

  DateTime? get graceEndsAt => endsAt?.add(Duration(days: graceDays));

  SubStatus statusAt(DateTime now) {
    if (suspended) return SubStatus.suspended;
    final ends = endsAt;
    if (ends == null) return SubStatus.expired;
    if (ends.isBefore(now)) {
      return graceEndsAt!.isBefore(now) ? SubStatus.expired : SubStatus.grace;
    }
    if (paidUntil == null) return SubStatus.trial;
    return ends.isAfter(now.add(const Duration(days: soonDays)))
        ? SubStatus.active
        : SubStatus.expiring;
  }

  /// Whole days left, rounded up; 0 or less once the time is up.
  int daysLeftAt(DateTime now) {
    final ends = endsAt;
    if (ends == null) return 0;
    final seconds = ends.difference(now).inSeconds;
    return (seconds / 86400).ceil();
  }

  /// Days of grace left (rounded up), for the "time is up" banner.
  int graceDaysLeftAt(DateTime now) {
    final g = graceEndsAt;
    if (g == null) return 0;
    return (g.difference(now).inSeconds / 86400).ceil().clamp(0, graceDays);
  }

  /// Worth a reminder on Home: the last [soonDays] days, or later.
  bool needsAttentionAt(DateTime now) {
    final status = statusAt(now);
    if (status == SubStatus.active) return false;
    if (status == SubStatus.trial || status == SubStatus.expiring) {
      return daysLeftAt(now) <= soonDays;
    }
    return true;
  }
}

/// The last subscription the server sent, kept on the phone so the app
/// knows offline. The phone's clock can't be wound back to stretch the
/// time: "now" is never earlier than the latest time the server reported.
class SubscriptionStore {
  static const _kData = 'subscription';
  static const _kServerSeen = 'subscription_server_seen';
  static const _kCheckedAt = 'subscription_checked_at';

  /// Changes when a new subscription arrives (or is cleared).
  static final ValueNotifier<Subscription?> current = ValueNotifier(null);

  /// Tests can set "now".
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  static Box? get _settings => HiveDatabase.isOpen(HiveDatabase.settingsBoxName)
      ? HiveDatabase.settingsBox
      : null;

  /// Reads what was saved last time (at start-up).
  static void load() {
    final raw = _settings?.get(_kData);
    current.value = Subscription.fromJson(raw is Map ? _plain(raw) : null);
  }

  static Future<void> save(Object? json) async {
    final sub = Subscription.fromJson(json is Map ? _plain(json) : null);
    if (sub == null) return;
    final settings = _settings;
    if (settings != null) {
      final seen = settings.get(_kServerSeen) as int? ?? 0;
      await settings.putAll({
        _kData: _plain(json as Map),
        _kServerSeen: sub.serverTime.millisecondsSinceEpoch > seen
            ? sub.serverTime.millisecondsSinceEpoch
            : seen,
        _kCheckedAt: clock().millisecondsSinceEpoch,
      });
    }
    current.value = sub;
  }

  static Future<void> clear() async {
    await _settings?.deleteAll(const [_kData, _kServerSeen, _kCheckedAt]);
    current.value = null;
  }

  /// When the phone last heard from the server about the subscription.
  static DateTime? get checkedAt {
    final ms = _settings?.get(_kCheckedAt) as int?;
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// The phone's time, but never before the server's last known time.
  static DateTime get now {
    final phone = clock();
    final seen = _settings?.get(_kServerSeen) as int?;
    if (seen == null) return phone;
    final server = DateTime.fromMillisecondsSinceEpoch(seen);
    return phone.isBefore(server) ? server : phone;
  }

  /// True when the phone's clock is more than a day behind the server's
  /// last known time (someone set the date back).
  static bool get clockWoundBack {
    final seen = _settings?.get(_kServerSeen) as int?;
    if (seen == null) return false;
    return clock().isBefore(DateTime.fromMillisecondsSinceEpoch(seen)
        .subtract(const Duration(days: 1)));
  }

  static SubStatus? get status => current.value?.statusAt(now);

  /// New sales are allowed unless the server said otherwise. Before the
  /// first answer (no subscription saved yet) selling is allowed.
  static bool get canSell => status?.canSell ?? true;

  static Object? _plain(Object? v) {
    if (v is Map) {
      return {for (final e in v.entries) '${e.key}': _plain(e.value)};
    }
    if (v is List) return [for (final x in v) _plain(x)];
    return v;
  }
}
