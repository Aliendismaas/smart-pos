import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../utils/whatsapp.dart';

/// One phone number from the phone's contacts. A person with two numbers
/// is listed twice, with the same [contactId].
class PhoneContact {
  final String contactId;
  final String name;
  final String phone;

  const PhoneContact({
    required this.contactId,
    required this.name,
    required this.phone,
  });

  String get numberKey => keyOf(phone);

  /// The same for '0712 345 678' and '+255712345678'.
  static String keyOf(String phone) =>
      WhatsApp.number(phone) ?? phone.replaceAll(RegExp(r'\D'), '');

  /// [query] is in the name, or is part of the number however it's typed.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty || name.toLowerCase().contains(q)) return true;
    if (RegExp(r'[^0-9+\s()-]').hasMatch(q)) return false;
    final digits =
        q.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp('^0+'), '');
    return digits.isNotEmpty && numberKey.contains(digits);
  }
}

enum ContactsAccess {
  allowed,
  denied,

  /// Android no longer asks; only the phone's settings can change it.
  blocked,
}

/// The phone's own contacts. They are only read to show the list: what
/// isn't chosen is never saved or sent anywhere.
abstract final class PhoneContacts {
  /// The native side is written for Android only.
  static bool get available =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Whether contacts may be read. With `ask`, Android's question is shown
  /// when it's still undecided. Tests replace it.
  static Future<ContactsAccess> Function({required bool ask}) access = _access;

  /// The rows as the phone has them. Tests replace it.
  static Future<List<Map>> Function() readRows = _readRows;

  @visibleForTesting
  static void reset() {
    access = _access;
    readRows = _readRows;
  }

  static Future<ContactsAccess> _access({required bool ask}) async {
    final status = ask
        ? await Permission.contacts.request()
        : await Permission.contacts.status;
    if (status.isGranted) return ContactsAccess.allowed;
    return status.isPermanentlyDenied
        ? ContactsAccess.blocked
        : ContactsAccess.denied;
  }

  static Future<List<Map>> _readRows() async =>
      await const MethodChannel('smart_pos/contacts')
          .invokeListMethod<Map>('list') ??
      const [];

  /// Everyone with a phone number, by name.
  static Future<List<PhoneContact>> list() async => fromRows(await readRows());

  @visibleForTesting
  static List<PhoneContact> fromRows(List<Map> rows) {
    final seen = <String>{};
    final found = <PhoneContact>[];
    for (final row in rows) {
      final raw = '${row['phone'] ?? ''}';
      // *150*00# and the like are codes to dial, not people.
      if (raw.contains('*') || raw.contains('#')) continue;
      final phone = raw.replaceAll(RegExp(r'[^0-9+]+'), ' ').trim();
      if (phone.replaceAll(RegExp(r'\D'), '').length < 7) continue;
      final id = '${row['id'] ?? ''}';
      // The same number is often there twice, once per app or account.
      if (!seen.add('$id|${PhoneContact.keyOf(phone)}')) continue;
      final name = '${row['name'] ?? ''}'.trim();
      found.add(PhoneContact(
          contactId: id, name: name.isEmpty ? phone : name, phone: phone));
    }
    final lower = {for (final c in found) c: c.name.toLowerCase()};
    return found..sort((a, b) => lower[a]!.compareTo(lower[b]!));
  }
}
