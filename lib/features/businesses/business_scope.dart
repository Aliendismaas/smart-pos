import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../core/data/businesses.dart';
import '../../core/data/hive_database.dart';
import '../../core/l10n/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../inventory/presentation/widgets/stock_ui.dart';

/// Holds the whole app for the business that is open. Switching takes
/// every screen down, shows "Opening …" while the data is changed over, and
/// builds the app again from nothing, so one business's numbers can never
/// show up in another.
class BusinessScope extends StatefulWidget {
  final GoRouter Function(String location) makeRouter;
  final Widget Function(BuildContext context, GoRouter router) builder;

  /// Where the app starts.
  final String location;

  /// Daily work for the open business, once it has settled.
  final Future<void> Function()? chores;

  const BusinessScope({
    super.key,
    required this.makeRouter,
    required this.builder,
    this.location = '/splash',
    this.chores,
  });

  @override
  State<BusinessScope> createState() => _BusinessScopeState();
}

class _BusinessScopeState extends State<BusinessScope> {
  static const _settle = Duration(seconds: 20);

  late GoRouter _router = widget.makeRouter(widget.location);

  /// Goes up with each switch: a new key means a new app.
  int _round = 0;
  String? _opening;
  bool _dark = false;
  Timer? _chores;
  Timer? _greeting;

  @override
  void initState() {
    super.initState();
    Businesses.hideApp = _hide;
    Businesses.showApp = _show;
    _planChores();
  }

  @override
  void dispose() {
    Businesses.hideApp = null;
    Businesses.showApp = null;
    _chores?.cancel();
    _greeting?.cancel();
    _router.dispose();
    super.dispose();
  }

  void _planChores() {
    final work = widget.chores;
    if (work == null) return;
    _chores?.cancel();
    _chores = Timer(_settle, () => Businesses.chores = work());
  }

  Future<void> _hide(String name) async {
    _chores?.cancel();
    _greeting?.cancel();
    setState(() {
      _dark = Hive.isBoxOpen(HiveDatabase.settingsBoxName) &&
          HiveDatabase.settingsBox.get('dark_mode') == true;
      _opening = name;
    });
    await WidgetsBinding.instance.endOfFrame;
  }

  void _show({required bool ok, String? message}) {
    if (!mounted) return;
    final name = _opening ?? '';
    final old = _router;
    setState(() {
      _opening = null;
      _round++;
      _router = widget.makeRouter('/home');
    });
    old.dispose();
    Businesses.chores = null;
    _planChores();
    _greeting = Timer(const Duration(milliseconds: 400), () {
      final navigator = _router.routerDelegate.navigatorKey.currentState;
      if (navigator == null) return;
      if (ok) {
        showSuccessBurst(navigator.context,
            overlay: navigator.overlay,
            title: name,
            subtitle: message ?? tr('is open now'));
      } else {
        showStockMessage(navigator.context, message ?? '', error: true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final opening = _opening;
    if (opening != null) {
      return MaterialApp(
        key: const ValueKey('opening'),
        debugShowCheckedModeBanner: false,
        locale: L10n.current.locale,
        supportedLocales: [for (final l in AppLanguage.values) l.locale],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: _dark ? ThemeMode.dark : ThemeMode.light,
        home: OpeningBusiness(name: opening),
      );
    }
    return KeyedSubtree(
      key: ValueKey(_round),
      child: widget.builder(context, _router),
    );
  }
}

/// Shown while another business is being opened.
class OpeningBusiness extends StatelessWidget {
  final String name;

  const OpeningBusiness({super.key, required this.name});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LetterAvatar(text: name, size: 84),
                const SizedBox(height: 24),
                Text(
                  tr('Opening {name}…', {'name': name}),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  tr('Getting its products, sales and staff.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 15, height: 1.4, color: colors.textSecondary),
                ),
                const SizedBox(height: 28),
                const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
