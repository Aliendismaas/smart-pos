import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens a WhatsApp chat with a message ready to send.
abstract final class WhatsApp {
  /// Opens links. Tests replace it.
  @visibleForTesting
  static Future<bool> Function(Uri uri) openLink = _launch;

  @visibleForTesting
  static void resetOpenLink() => openLink = _launch;

  static Future<bool> _launch(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  /// [phone] the way WhatsApp wants it: country code and digits only.
  /// Numbers without a country code are taken as Tanzanian. Null when it
  /// can't be a phone number.
  static String? number(String phone) {
    final plus = phone.trim().startsWith('+');
    var d = phone.replaceAll(RegExp(r'\D'), '');
    if (!plus) {
      if (d.startsWith('00')) {
        d = d.substring(2);
      } else if (d.startsWith('0')) {
        // 0712 345 678
        if (d.length != 10) return null;
        d = '255${d.substring(1)}';
      } else if (d.length == 9) {
        // 712 345 678
        d = '255$d';
      }
    }
    if (d.startsWith('255') && d.length != 12) return null;
    return d.length >= 10 && d.length <= 15 ? d : null;
  }

  /// The chat link; without a [phone] WhatsApp asks who to send it to.
  static Uri link({String? phone, required String text}) =>
      // Uri.https writes spaces as '+', which WhatsApp would show.
      Uri.parse('https://wa.me/${phone ?? ''}'
          '?text=${Uri.encodeComponent(text)}');

  /// Returns false when WhatsApp (or a browser) couldn't be opened.
  static Future<bool> send({String? phone, required String text}) async {
    try {
      return await openLink(link(phone: phone, text: text));
    } catch (_) {
      return false;
    }
  }
}
