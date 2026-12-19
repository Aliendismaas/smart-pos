import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../core/l10n/l10n.dart';
import '../expenses/domain/entities/expense.dart';
import '../sales/domain/entities/sale_transaction.dart';
import '../sales/presentation/dashboard_summary.dart';

enum AccountKind {
  cash('Cash', Icons.payments_outlined, 'Cash'),
  mobile('Mobile money', Icons.phone_android_rounded, 'Mobile Money'),
  bank('Bank', Icons.account_balance_outlined, 'Bank transfer');

  final String _label;
  final IconData icon;

  /// How an expense paid from such an account is stored.
  final String paidBy;

  const AccountKind(this._label, this.icon, this.paidBy);

  String get label => tr(_label);

  static AccountKind byName(Object? name) =>
      values.where((k) => k.name == name).firstOrNull ?? bank;
}

/// Somewhere the shop's money is. The three main ones always exist and get
/// sales and expenses by how they were paid; the shop can add others (a
/// safe, a second bank) that money is moved to and from.
class MoneyAccount extends Equatable {
  static const cashId = 'cash';
  static const mobileId = 'mobile';
  static const bankId = 'bank';

  final String id;

  /// Empty for a main account that was never renamed.
  final String customName;
  final AccountKind kind;

  /// Bank account or phone number, if they want it here.
  final String number;

  const MoneyAccount({
    required this.id,
    this.customName = '',
    required this.kind,
    this.number = '',
  });

  factory MoneyAccount.create({
    required String name,
    required AccountKind kind,
    String number = '',
  }) =>
      MoneyAccount(
        id: const Uuid().v4(),
        customName: name.trim(),
        kind: kind,
        number: number.trim(),
      );

  static const main = [
    MoneyAccount(id: cashId, kind: AccountKind.cash),
    MoneyAccount(id: mobileId, kind: AccountKind.mobile),
    MoneyAccount(id: bankId, kind: AccountKind.bank),
  ];

  bool get isMain => main.any((a) => a.id == id);

  String get name => customName.isNotEmpty ? customName : defaultName;

  /// What it is called without a name of its own.
  String get defaultName => id == cashId ? tr('Cash drawer') : kind.label;

  MoneyAccount copyWith({String? name, String? number, AccountKind? kind}) =>
      MoneyAccount(
        id: id,
        customName: name?.trim() ?? customName,
        kind: isMain ? this.kind : kind ?? this.kind,
        number: number?.trim() ?? this.number,
      );

  Map<String, dynamic> toMap() =>
      {'id': id, 'name': customName, 'kind': kind.name, 'number': number};

  factory MoneyAccount.fromMap(Map map) => MoneyAccount(
        id: '${map['id']}',
        customName: '${map['name'] ?? ''}',
        kind: AccountKind.byName(map['kind']),
        number: '${map['number'] ?? ''}',
      );

  /// The main account money paid by [method] goes to; null for Pay later,
  /// where no money has moved. Card payments are settled to the bank.
  static String? idForMethod(String method) {
    final m = PaymentSplit.normalize(method);
    if (m == PaymentSplit.cash) return cashId;
    if (m == PaymentSplit.mobileMoney) return mobileId;
    return m == SaleTransaction.payLater ? null : bankId;
  }

  /// The account [e] was paid from. Cash that didn't come from the drawer
  /// was someone's own, so it belongs to no account.
  static String? idForExpense(Expense e) {
    if (e.accountId != null) return e.accountId;
    final id = idForMethod(e.paidBy);
    return id == cashId && !e.fromDrawer ? null : id;
  }

  @override
  List<Object?> get props => [id, customName, kind, number];
}

enum EntryKind { moneyIn, moneyOut, transfer, balance }

/// Money put in, taken out or moved by hand, or a balance someone checked
/// and typed in ([EntryKind.balance]).
class AccountEntry extends Equatable {
  final String id;
  final EntryKind kind;
  final String accountId;

  /// Where a transfer went.
  final String? toId;
  final double amount;
  final DateTime time;
  final String note;
  final String byName;

  const AccountEntry({
    required this.id,
    required this.kind,
    required this.accountId,
    this.toId,
    required this.amount,
    required this.time,
    this.note = '',
    this.byName = '',
  });

  /// The expense a transfer's fee is kept as, so it is in Expenses and
  /// Profit & loss like any other cost.
  String get feeId => 'fee-$id';

  /// What it adds to [account] (below zero: takes). A checked balance adds
  /// nothing by itself.
  double changeOf(String account) => switch (kind) {
        EntryKind.moneyIn => accountId == account ? amount : 0,
        EntryKind.moneyOut => accountId == account ? -amount : 0,
        EntryKind.transfer => (toId == account ? amount : 0.0) -
            (accountId == account ? amount : 0.0),
        EntryKind.balance => 0,
      };

  Map<String, dynamic> toMap() => {
        'id': id,
        'kind': kind.name,
        'account': accountId,
        if (toId != null) 'to': toId,
        'amount': amount,
        'at': time.millisecondsSinceEpoch,
        'note': note,
        'by': byName,
      };

  static AccountEntry? fromMap(Map map) {
    final kind =
        EntryKind.values.where((k) => k.name == map['kind']).firstOrNull;
    if (kind == null) return null;
    return AccountEntry(
      id: '${map['id']}',
      kind: kind,
      accountId: '${map['account']}',
      toId: map['to'] as String?,
      amount: (map['amount'] as num?)?.toDouble() ?? 0,
      time: DateTime.fromMillisecondsSinceEpoch(
          (map['at'] as num?)?.toInt() ?? 0),
      note: '${map['note'] ?? ''}',
      byName: '${map['by'] ?? ''}',
    );
  }

  @override
  List<Object?> get props =>
      [id, kind, accountId, toId, amount, time, note, byName];
}
