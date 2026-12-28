import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/data/hive_database.dart';
import '../../core/services/sync_service.dart';
import '../safety/activity_log.dart';
import '../../core/l10n/l10n.dart';

/// Things only some people may do. Selling, customers, credit, sales and
/// receipts are open to everyone.
enum Permission {
  manageProducts,
  manageStock,
  manageExpenses,
  viewReports,

  /// Taking items back and giving money back.
  giveRefunds,

  /// Marking who came to work.
  manageAttendance,

  /// Salaries, advances and who works here.
  managePay,

  /// What is in the bank, mobile money and the cash drawer.
  manageAccounts,
  manageShop,
  manageStaff,
  manageAccount,
}

/// What a screen needs, by path. Screens not listed are open to everyone.
Permission? permissionFor(String path) {
  bool under(String p) => path == p || path.startsWith('$p/');
  if (under('/products/add') ||
      under('/products/edit') ||
      // Shows the cost, the profit and what was sold.
      under('/products/view') ||
      under('/products/labels') ||
      // Sets names and prices.
      under('/inventory/import')) {
    return Permission.manageProducts;
  }
  if (under('/recycle-bin')) return Permission.manageProducts;
  // Who did what is for the owner; so is a file with everything in it.
  if (under('/activity')) return Permission.manageStaff;
  if (under('/export')) return Permission.manageAccount;
  if (under('/inventory')) return Permission.manageStock;
  if (under('/sales/return')) return Permission.giveRefunds;
  if (under('/expenses')) return Permission.manageExpenses;
  if (under('/workers/edit')) return Permission.managePay;
  if (under('/workers')) return Permission.manageAttendance;
  if (under('/accounts')) return Permission.manageAccounts;
  if (under('/profit-loss') ||
      under('/end-of-day') ||
      under('/dashboard') ||
      under('/receipt-history') ||
      // Answers about profit and debts.
      under('/ai')) {
    return Permission.viewReports;
  }
  // Settings (printer, theme) stays open so cashiers can connect a printer.
  if (under('/shop') || under('/loyalty')) return Permission.manageShop;
  // Everyone sees the list; what this phone reminds about isn't theirs.
  if (under('/reminders/settings')) return Permission.manageStock;
  // Backups hold everything, and a restore replaces everything.
  if (under('/account') || under('/backup') || under('/businesses')) {
    return Permission.manageAccount;
  }
  if (under('/staff')) {
    // Only the owner, except a forgotten-PIN reset of their own record.
    return Permission.manageStaff;
  }
  return null;
}

enum StaffRole {
  owner(
      'Owner',
      'Everything, including staff, shop details and the '
          'online account',
      Icons.workspace_premium_outlined),
  manager(
      'Manager',
      'Selling, plus refunds, products, stock, expenses, attendance '
          'and reports',
      Icons.manage_accounts_outlined),
  cashier('Cashier', 'Selling, payments, credit customers and receipts',
      Icons.badge_outlined);

  final String _label;
  final String _description;
  final IconData icon;

  const StaffRole(this._label, this._description, this.icon);

  String get label => tr(_label);
  String get description => tr(_description);

  static const _manager = {
    Permission.manageProducts,
    Permission.manageStock,
    Permission.manageExpenses,
    Permission.viewReports,
    Permission.giveRefunds,
    Permission.manageAttendance,
  };

  bool can(Permission p) => switch (this) {
        StaffRole.owner => true,
        StaffRole.manager => _manager.contains(p),
        StaffRole.cashier => false,
      };

  static StaffRole byName(String? name) => StaffRole.values
      .firstWhere((r) => r.name == name, orElse: () => StaffRole.cashier);
}

/// A person who uses the till, with their own PIN.
@immutable
class StaffMember {
  final String id;
  final String name;
  final StaffRole role;

  /// Salted, stretched hash of the PIN; the PIN itself is never stored.
  final String pinHash;
  final String salt;
  final int pinLength;
  final bool active;
  final DateTime createdAt;

  const StaffMember({
    required this.id,
    required this.name,
    required this.role,
    required this.pinHash,
    required this.salt,
    required this.pinLength,
    this.active = true,
    required this.createdAt,
  });

  static const minPin = 4;
  static const maxPin = 6;

  static bool validPin(String pin) =>
      RegExp('^[0-9]{$minPin,$maxPin}\$').hasMatch(pin);

  factory StaffMember.create({
    required String name,
    required StaffRole role,
    required String pin,
    DateTime? now,
  }) {
    final salt = _newSalt();
    return StaffMember(
      id: const Uuid().v4(),
      name: name.trim(),
      role: role,
      pinHash: hashPin(pin, salt),
      salt: salt,
      pinLength: pin.length,
      createdAt: now ?? DateTime.now(),
    );
  }

  StaffMember copyWith({
    String? name,
    StaffRole? role,
    String? pin,
    bool? active,
  }) {
    final salt = pin == null ? this.salt : _newSalt();
    return StaffMember(
      id: id,
      name: name?.trim() ?? this.name,
      role: role ?? this.role,
      pinHash: pin == null ? pinHash : hashPin(pin, salt),
      salt: salt,
      pinLength: pin?.length ?? pinLength,
      active: active ?? this.active,
      createdAt: createdAt,
    );
  }

  static String _newSalt() {
    final r = Random.secure();
    return base64Url.encode(List.generate(16, (_) => r.nextInt(256)));
  }

  /// Many rounds of SHA-256, so a copied phone database doesn't give the
  /// PINs away instantly.
  static String hashPin(String pin, String salt) {
    final saltBytes = utf8.encode(salt);
    var bytes = utf8.encode('$salt:$pin');
    for (var i = 0; i < 2000; i++) {
      bytes =
          Uint8List.fromList(sha256.convert([...bytes, ...saltBytes]).bytes);
    }
    return base64Url.encode(bytes);
  }

  bool checkPin(String pin) {
    final hash = hashPin(pin, salt);
    if (hash.length != pinHash.length) return false;
    var diff = 0;
    for (var i = 0; i < hash.length; i++) {
      diff |= hash.codeUnitAt(i) ^ pinHash.codeUnitAt(i);
    }
    return diff == 0;
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'role': role.name,
        'pin_hash': pinHash,
        'salt': salt,
        'pin_length': pinLength,
        'active': active,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory StaffMember.fromMap(Map map) => StaffMember(
        id: '${map['id']}',
        name: '${map['name'] ?? ''}',
        role: StaffRole.byName(map['role'] as String?),
        pinHash: '${map['pin_hash'] ?? ''}',
        salt: '${map['salt'] ?? ''}',
        pinLength: (map['pin_length'] as num?)?.toInt() ?? minPin,
        active: map['active'] != false,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
            (map['created_at'] as num?)?.toInt() ?? 0),
      );
}

/// Staff as maps in the `staff` Hive box (keys `u:<id>`), synced to the
/// account. Keeps working in memory when the box isn't open (tests).
class StaffStore {
  static final Map<String, Map> _memory = {};

  Box? get _box => HiveDatabase.isOpen(HiveDatabase.staffBoxName)
      ? HiveDatabase.box(HiveDatabase.staffBoxName)
      : null;

  @visibleForTesting
  static void clearMemory() => _memory.clear();

  /// Owner first, then by name.
  List<StaffMember> all() {
    final box = _box;
    final maps = <Map>[
      if (box == null)
        ..._memory.values
      else
        for (final key in box.keys)
          if (key is String && key.startsWith('u:') && box.get(key) is Map)
            box.get(key) as Map,
    ];
    return maps.map(StaffMember.fromMap).toList()
      ..sort((a, b) {
        if (a.role == StaffRole.owner) return -1;
        if (b.role == StaffRole.owner) return 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
  }

  StaffMember? byId(String id) {
    for (final m in all()) {
      if (m.id == id) return m;
    }
    return null;
  }

  Future<void> save(StaffMember m) async {
    final box = _box;
    if (box == null) {
      _memory['u:${m.id}'] = m.toMap();
    } else {
      final before = byId(m.id);
      await box.put('u:${m.id}', m.toMap());
      await SyncService.record('staff', m.id, m.toMap());
      await ActivityLog.add(
        before == null ? ActivityKind.staffAdded : ActivityKind.staffChanged,
        subject: m.name,
        changes: [
          if (before != null && before.name != m.name)
            (field: 'Name', from: before.name, to: m.name),
          if (before?.role != m.role)
            (field: 'Role', from: before?.role._label ?? '', to: m.role._label),
          if (before != null && before.active != m.active)
            (
              field: 'Can sign in',
              from: before.active ? 'Yes' : 'No',
              to: m.active ? 'Yes' : 'No'
            ),
          if (before != null && before.pinHash != m.pinHash)
            (field: 'PIN', from: '', to: 'Changed'),
        ],
      );
    }
  }

  Future<void> delete(String id) async {
    final box = _box;
    if (box == null) {
      _memory.remove('u:$id');
    } else {
      final before = byId(id);
      await box.delete('u:$id');
      await SyncService.remove('staff', id);
      if (before != null) {
        await ActivityLog.add(ActivityKind.staffRemoved, subject: before.name);
      }
    }
  }

  /// Listens for changes, including ones synced from other phones.
  Listenable? get changes => _box?.listenable();
}

/// Result of a PIN attempt.
class UnlockResult {
  final bool ok;
  final int triesLeft;
  final DateTime? waitUntil;

  const UnlockResult({required this.ok, this.triesLeft = 0, this.waitUntil});
}

/// Who is using the till right now.
///
/// PIN login is on once an owner with a PIN exists. While it's on, the app
/// starts locked, locks again after [lockAfter] in the background, and
/// screens check [can]. With no staff set up everyone can do everything,
/// as before.
class StaffSession extends ChangeNotifier {
  StaffSession._();

  static final StaffSession instance = StaffSession._();

  static const maxTries = 5;
  static const lockAfter = Duration(minutes: 5);

  final store = StaffStore();

  /// Clock (replaced in tests).
  DateTime Function() now = DateTime.now;

  String? _currentId;
  DateTime? _backgroundSince;
  final Map<String, int> _fails = {};
  final Map<String, DateTime> _waitUntil = {};

  List<StaffMember> get members => store.all();

  /// People who may sign in.
  List<StaffMember> get activeMembers =>
      members.where((m) => m.active).toList();

  bool get enabled => members.any((m) => m.role == StaffRole.owner && m.active);

  StaffMember? get current {
    final id = _currentId;
    if (id == null) return null;
    final m = store.byId(id);
    return m != null && m.active ? m : null;
  }

  bool get locked => enabled && current == null;

  bool can(Permission p) => !enabled || (current?.role.can(p) ?? false);

  DateTime? waitUntil(StaffMember m) {
    final until = _waitUntil[m.id];
    return until != null && until.isAfter(now()) ? until : null;
  }

  UnlockResult unlock(StaffMember m, String pin) {
    final wait = waitUntil(m);
    if (wait != null) return UnlockResult(ok: false, waitUntil: wait);
    if (m.active && m.checkPin(pin)) {
      _fails.remove(m.id);
      _waitUntil.remove(m.id);
      signInAs(m);
      return const UnlockResult(ok: true);
    }
    final fails = (_fails[m.id] ?? 0) + 1;
    _fails[m.id] = fails;
    if (fails % maxTries == 0) {
      // 30 s, then 60 s, 90 s… after each round of wrong PINs.
      final until = now().add(Duration(seconds: 30 * (fails ~/ maxTries)));
      _waitUntil[m.id] = until;
      ActivityLog.add(ActivityKind.wrongPins, subject: m.name);
      return UnlockResult(ok: false, waitUntil: until);
    }
    return UnlockResult(ok: false, triesLeft: maxTries - fails % maxTries);
  }

  void signInAs(StaffMember m) {
    _currentId = m.id;
    notifyListeners();
  }

  void lock() {
    if (_currentId == null) return;
    _currentId = null;
    notifyListeners();
  }

  /// Turns PIN login off: removes every staff record.
  Future<void> turnOff() async {
    for (final m in members) {
      await store.delete(m.id);
    }
    _currentId = null;
    notifyListeners();
  }

  void wentToBackground() => _backgroundSince = now();

  void cameBack() {
    final since = _backgroundSince;
    _backgroundSince = null;
    if (since != null && now().difference(since) >= lockAfter) lock();
  }

  /// Staff records changed (here or from another phone).
  void refresh() => notifyListeners();

  @visibleForTesting
  void reset() {
    _currentId = null;
    _backgroundSince = null;
    _fails.clear();
    _waitUntil.clear();
    now = DateTime.now;
    notifyListeners();
  }
}

/// Locks the till after time in the background and refreshes when staff
/// records change.
class StaffLockWatcher extends StatefulWidget {
  final Widget child;

  const StaffLockWatcher({super.key, required this.child});

  @override
  State<StaffLockWatcher> createState() => _StaffLockWatcherState();
}

class _StaffLockWatcherState extends State<StaffLockWatcher> {
  late final AppLifecycleListener _lifecycle;
  Listenable? _changes;

  @override
  void initState() {
    super.initState();
    final session = StaffSession.instance;
    _lifecycle = AppLifecycleListener(
      onHide: session.wentToBackground,
      onShow: session.cameBack,
    );
    _changes = session.store.changes?..addListener(session.refresh);
  }

  @override
  void dispose() {
    _changes?.removeListener(StaffSession.instance.refresh);
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
