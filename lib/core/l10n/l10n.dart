import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import '../data/hive_database.dart';
import 'sw.dart';

/// The languages the app speaks.
enum AppLanguage {
  en('English', 'en'),
  sw('Kiswahili', 'sw');

  /// The language's own name, the same in every language.
  final String name_;
  final String code;

  const AppLanguage(this.name_, this.code);

  Locale get locale => Locale(code);

  static AppLanguage parse(String? code) =>
      AppLanguage.values.where((l) => l.code == code).firstOrNull ??
      AppLanguage.en;
}

/// The app's language. Text is written in English in the code and looked
/// up in the Swahili dictionary ([swahili]) when Swahili is on; anything
/// missing falls back to English.
abstract final class L10n {
  static const settingsKey = 'language';

  static final ValueNotifier<AppLanguage> language =
      ValueNotifier(AppLanguage.en);

  static AppLanguage get current => language.value;
  static bool get isSwahili => language.value == AppLanguage.sw;

  /// English texts asked for in Swahili that have no translation yet
  /// (tests check this stays empty).
  static final Set<String> missing = {};

  static Box? get _box => HiveDatabase.isOpen(HiveDatabase.settingsBoxName)
      ? HiveDatabase.box(HiveDatabase.settingsBoxName)
      : null;

  /// Reads the saved language; on first run, Swahili phones get Swahili.
  static Future<void> load() async {
    final saved = _box?.get(settingsKey) as String?;
    final phone = ui.PlatformDispatcher.instance.locale.languageCode;
    await use(AppLanguage.parse(saved ?? phone));
  }

  /// Switches language without saving (tests, previews).
  static Future<void> use(AppLanguage lang) async {
    await initializeDateFormatting(lang.code);
    Intl.defaultLocale = lang.code;
    language.value = lang;
  }

  /// Switches language and remembers it on this phone.
  static Future<void> set(AppLanguage lang) async {
    await _box?.put(settingsKey, lang.code);
    await use(lang);
  }

  /// Rebuilds every widget below [context] so text already on screen
  /// changes language too (text is looked up when widgets build).
  static void rebuildAll(BuildContext context) {
    void rebuild(Element e) {
      e.markNeedsBuild();
      e.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }
}

/// [en] in the app's language. `{name}` placeholders are filled from
/// [args], after translating, so each language can put them in its own
/// order: `tr('{name} owes {amount}', {'name': n, 'amount': a})`.
String tr(String en, [Map<String, Object?> args = const {}]) {
  var text = en;
  if (L10n.isSwahili) {
    final sw = swahili[en];
    if (sw != null) {
      text = sw;
    } else if (kDebugMode) {
      L10n.missing.add(en);
    }
  }
  if (args.isEmpty) return text;
  for (final e in args.entries) {
    text = text.replaceAll('{${e.key}}', '${e.value}');
  }
  return text;
}

/// [one] or [many] by [n], translated, with `{n}` filled in:
/// `trn(count, '{n} customer', '{n} customers')`.
String trn(int n, String one, String many,
        [Map<String, Object?> args = const {}]) =>
    tr(n == 1 ? one : many, {'n': n, ...args});

/// A stored value (an expense type, unit, payment method or category)
/// in the app's language when it is one of the app's built-in names;
/// the shop's own names are shown as typed.
String trData(String value) =>
    L10n.isSwahili ? (swahili[value] ?? value) : value;

/// A payment method as stored on a sale ('Cash', 'Mobile Money', 'Pay
/// later', …) as it reads on screen. Stored values stay in English.
String paymentLabel(String method) =>
    trData(method == 'Mobile Money' ? 'Mobile money' : method);

/// A product unit as stored ('Piece', 'Kg', …) as it reads on screen.
String unitLabel(String unit) => trData(unit);

/// Redraws everything below it when the language changes.
class LanguageRebuilder extends StatefulWidget {
  final Widget child;

  const LanguageRebuilder({super.key, required this.child});

  @override
  State<LanguageRebuilder> createState() => _LanguageRebuilderState();
}

class _LanguageRebuilderState extends State<LanguageRebuilder> {
  @override
  void initState() {
    super.initState();
    L10n.language.addListener(_changed);
  }

  @override
  void dispose() {
    L10n.language.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) L10n.rebuildAll(context);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
